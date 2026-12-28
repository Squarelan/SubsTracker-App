import Foundation
import SwiftUI
import SubsTrackerCore

final class AppDependencies: ObservableObject {
    let coordinator: SessionCoordinator
    let profileStore: ProfileStore
    let credentialStore: CredentialStore
    let snapshotStore: SnapshotStore
    let biometricAdapter: BiometricAuthAdapter
    let widgetWriter: WidgetWriter
    let urlSession: URLSession
    let nowProvider: @Sendable () -> Date
    let isUITestFixture: Bool
    let forcedDarkMode: Bool

    @Published var biometricLockEnabled: Bool {
        didSet {
            UserDefaults.standard.set(biometricLockEnabled, forKey: lockKey)
        }
    }

    private let lockKey = "subs_native_biometric_lock_enabled"

    init(
        profileStore: ProfileStore,
        credentialStore: CredentialStore,
        snapshotStore: SnapshotStore,
        biometricAdapter: BiometricAuthAdapter,
        widgetWriter: WidgetWriter,
        urlSession: URLSession,
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        isUITestFixture: Bool = false,
        forcedDarkMode: Bool = false
    ) {
        self.profileStore = profileStore
        self.credentialStore = credentialStore
        self.snapshotStore = snapshotStore
        self.biometricAdapter = biometricAdapter
        self.widgetWriter = widgetWriter
        self.urlSession = urlSession
        self.nowProvider = nowProvider
        self.isUITestFixture = isUITestFixture
        self.forcedDarkMode = forcedDarkMode
        self.biometricLockEnabled = UserDefaults.standard.bool(forKey: lockKey)
        let authRepo = AuthRepository(session: urlSession)
        self.coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credentialStore,
            snapshotStore: snapshotStore,
            authRepository: authRepo,
            urlSession: urlSession,
            widgetCleaner: widgetWriter,
            nowProvider: nowProvider
        )
    }

    static func makeLive(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppDependencies {
        if arguments.contains("--ui-test-fixture") {
            return makeFixtureHarness(forcedDarkMode: arguments.contains("--ui-test-dark"))
        }
        let namespace = Bundle.main.bundleIdentifier ?? "dev.sqdevs.substracker.native.preview"
        let profileStore = ProfileStore(defaults: .standard, namespace: namespace)
        let credentialStore = KeychainCredentialStore(service: namespace)
        let snapshotStore = SnapshotStore(defaults: .standard, namespace: namespace)
        return AppDependencies(
            profileStore: profileStore,
            credentialStore: credentialStore,
            snapshotStore: snapshotStore,
            biometricAdapter: SystemBiometricAdapter(),
            widgetWriter: WidgetWriter(),
            urlSession: .shared
        )
    }

    /// Deterministic in-process fixture harness for XCUITest using real URLSession + real SwiftUI/UIKit.
    /// Zero fake static views; requests actually flow through SessionCoordinator -> APIClient -> BootstrapRepository.
    static func makeFixtureHarness(forcedDarkMode: Bool = false) -> AppDependencies {
        let suiteName = "dev.sqdevs.substracker.native.uitest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        let profileStore = ProfileStore(defaults: defaults, namespace: "uitest")
        let credentialStore = InMemoryCredentialStore()
        let snapshotStore = SnapshotStore(defaults: defaults, namespace: "uitest")

        let serverA = ServerProfile(
            id: "srv-a",
            name: "实例 A（家庭）",
            baseUrl: "https://a.fixture.invalid",
            username: "demo"
        )
        let serverB = ServerProfile(
            id: "srv-b",
            name: "实例 B（工作）",
            baseUrl: "https://b.fixture.invalid",
            username: "work"
        )
        profileStore.saveProfiles([serverA, serverB])
        profileStore.setActiveServerID(serverA.id)

        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z") ?? Date()
        let validSession = AuthSession(token: "uitest-token", expiresAt: fixedNow.addingTimeInterval(30 * 86400), expiresInSeconds: 30 * 86400)
        try? credentialStore.saveSession(serverID: serverA.id, session: validSession)
        try? credentialStore.saveSession(serverID: serverB.id, session: validSession)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureURLProtocol.self]
        let session = URLSession(configuration: config)

        return AppDependencies(
            profileStore: profileStore,
            credentialStore: credentialStore,
            snapshotStore: snapshotStore,
            biometricAdapter: FakeBiometricAdapter(available: true, result: .success),
            widgetWriter: WidgetWriter(appGroupID: "group.invalid.uitest", userDefaultsProvider: { defaults }),
            urlSession: session,
            nowProvider: { fixedNow },
            isUITestFixture: true,
            forcedDarkMode: forcedDarkMode
        )
    }
}

private final class FixtureURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        let path = request.url?.path ?? ""
        let isB = host.hasPrefix("b.")
        let payload: Data
        let status: Int

        if path == "/api/mobile/bootstrap" {
            status = 200
            payload = Data((isB ? Self.bootstrapB : Self.bootstrapA).utf8)
        } else if path.hasPrefix("/api/subscriptions/") && path.hasSuffix("/reminders") {
            status = 200
            payload = Data(#"{"rules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","matchMode":"range","repeatInWindow":"once","repeatUntil":"renewed","isEnabled":true}]}"#.utf8)
        } else if path.hasPrefix("/api/subscriptions/") {
            let id = String(path.dropFirst("/api/subscriptions/".count))
            if id == "sub-shared-1" {
                status = 200
                payload = Data((isB ? Self.detailB : Self.detailA).utf8)
            } else if id == "sub-2" && !isB {
                status = 200
                payload = Data(Self.detail2A.utf8)
            } else {
                status = 404
                payload = Data(#"{"success":false,"message":"订阅不存在"}"#.utf8)
            }
        } else if path == "/api/logout" {
            status = 200
            payload = Data(#"{"success":true}"#.utf8)
        } else {
            status = 200
            payload = Data(#"{"success":true}"#.utf8)
        }

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: payload)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static let detailA = #"{"id":"sub-shared-1","name":"A-iCloud+ 家庭","subscriptionMode":"cycle","customType":"云存储","category":"云服务","startDate":"2025-01-01","expiryDate":"2026-12-30T00:00:00Z","periodValue":1,"periodUnit":"month","endOfMonth":false,"notes":"家庭共享 200GB","amount":21.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","matchMode":"range","repeatInWindow":"once","repeatUntil":"renewed","isEnabled":true}],"paymentHistory":[{"id":"p1","date":"2026-11-30","amount":21.0,"currency":"CNY","type":"renew","note":"自动扣费"}]}"#
    private static let detail2A = #"{"id":"sub-2","name":"A-GitHub Pro","subscriptionMode":"cycle","customType":"开发","category":"AI 工具","expiryDate":"2027-01-02T00:00:00Z","periodValue":1,"periodUnit":"month","endOfMonth":false,"notes":"代码托管","amount":4.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}"#
    private static let detailB = #"{"id":"sub-shared-1","name":"B-隔离主机节点","subscriptionMode":"cycle","customType":"VPS","category":"主机","expiryDate":"2027-01-10T00:00:00Z","periodValue":1,"periodUnit":"month","endOfMonth":false,"notes":"实例 B 同 ID 隔离验证","amount":9.9,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}"#

    private static let bootstrapA = """
    {"success":true,"data":{"version":"3.2.0","serverTime":"2026-12-28T05:00:00Z","timezone":"Asia/Shanghai","config":{"ADMIN_USERNAME":"demo","TIMEZONE":"Asia/Shanghai","SHOW_LUNAR":true},"categories":["云服务","流媒体","AI 工具","域名"],"subscriptions":[\
    {"id":"sub-shared-1","name":"A-iCloud+ 家庭","subscriptionMode":"cycle","customType":"云存储","category":"云服务","startDate":"2025-01-01","expiryDate":"2026-12-30T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"家庭共享 200GB","amount":21.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","repeatInWindow":"once","repeatUntil":"renewed","isEnabled":true}],"paymentHistory":[{"id":"p1","date":"2026-11-30","amount":21.0,"currency":"CNY","type":"renew","note":"自动扣费"}]},\
    {"id":"sub-2","name":"A-GitHub Pro","subscriptionMode":"cycle","customType":"开发","category":"AI 工具","expiryDate":"2027-01-02T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"代码托管","amount":4.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-3","name":"A-宽带年费","subscriptionMode":"cycle","customType":"家庭","category":"云服务","expiryDate":"2026-12-25T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"已逾期演示项","amount":599.0,"currency":"CNY","isActive":true,"autoRenew":false,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-4","name":"A-农历会员","subscriptionMode":"reset","customType":"传统","category":"流媒体","expiryDate":"2027-02-06T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"农历续费","amount":98.0,"currency":"CNY","isActive":true,"autoRenew":false,"useLunar":true,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-5","name":"A-example.dev","subscriptionMode":"cycle","customType":"域名","category":"域名","expiryDate":"2027-06-15T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"域名续费","amount":12.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-6","name":"A-流媒体家庭","subscriptionMode":"cycle","customType":"影音","category":"流媒体","expiryDate":"2027-01-20T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"4K 会员","amount":28.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-7","name":"A-云盘空间","subscriptionMode":"cycle","customType":"备份","category":"云服务","expiryDate":"2027-03-10T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"2TB 归档","amount":198.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-8","name":"A-阅读会员","subscriptionMode":"cycle","customType":"工具","category":"流媒体","expiryDate":"2027-04-12T00:00:00Z","periodValue":3,"periodUnit":"month","notes":"季度订阅","amount":45.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-9","name":"A-密码管理器","subscriptionMode":"cycle","customType":"安全","category":"AI 工具","expiryDate":"2027-09-01T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"家庭版","amount":36.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-10","name":"A-DNS 托管","subscriptionMode":"cycle","customType":"网络","category":"域名","expiryDate":"2027-11-18T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"主域名解析","amount":68.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-11","name":"A-笔记同步","subscriptionMode":"cycle","customType":"效率","category":"AI 工具","expiryDate":"2027-05-05T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"多端同步","amount":18.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-12","name":"A-已停用音乐","subscriptionMode":"cycle","customType":"娱乐","category":"流媒体","expiryDate":"2026-10-01T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"停用归档","amount":15.0,"currency":"CNY","isActive":false,"autoRenew":false,"useLunar":false,"reminderRules":[],"paymentHistory":[]}]}}
    """

    private static let bootstrapB = """
    {"success":true,"data":{"version":"3.2.0","serverTime":"2026-12-28T05:00:00Z","timezone":"UTC","config":{"ADMIN_USERNAME":"work","TIMEZONE":"UTC","SHOW_LUNAR":false},"categories":["办公","主机"],"subscriptions":[\
    {"id":"sub-shared-1","name":"B-隔离主机节点","subscriptionMode":"cycle","customType":"VPS","category":"主机","expiryDate":"2027-01-10T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"实例 B 同 ID 隔离验证","amount":9.9,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-b2","name":"B-团队协作席位","subscriptionMode":"cycle","customType":"SaaS","category":"办公","expiryDate":"2027-02-01T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"仅实例 B 可见","amount":16.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}]}}
    """
}
