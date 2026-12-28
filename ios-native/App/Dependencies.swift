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
    let startUnlockedForLockTest: Bool

    @Published var biometricLockEnabled: Bool {
        didSet {
            if !isUITestFixture {
                UserDefaults.standard.set(biometricLockEnabled, forKey: lockKey)
            }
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
        forcedDarkMode: Bool = false,
        initialBiometricLockEnabled: Bool? = nil,
        startUnlockedForLockTest: Bool = false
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
        self.startUnlockedForLockTest = startUnlockedForLockTest
        self.biometricLockEnabled = initialBiometricLockEnabled ?? UserDefaults.standard.bool(forKey: lockKey)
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
            return makeFixtureHarness(arguments: arguments)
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
    /// Production hosts are strictly blocked with HTTP 403 inside FixtureURLProtocol.
    static func makeFixtureHarness(arguments: [String] = []) -> AppDependencies {
        let forcedDarkMode = arguments.contains("--ui-test-dark")
        let isUnauth = arguments.contains("--ui-test-unauth")
        let isRestoreFailed = arguments.contains("--ui-test-restore-failed")
        let isOfflineSnapshot = arguments.contains("--ui-test-offline-snapshot")
        let isLockTest = arguments.contains("--ui-test-lock")
        let isBUnauth = arguments.contains("--ui-test-b-unauth")
        let isSlowSwitch = arguments.contains("--ui-test-slow-switch")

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

        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z") ?? Date()
        let validSession = AuthSession(token: "uitest-token", expiresAt: fixedNow.addingTimeInterval(30 * 86400), expiresInSeconds: 30 * 86400)

        if isUnauth {
            profileStore.saveProfiles([])
        } else if isRestoreFailed {
            profileStore.saveProfiles([serverA, serverB])
            profileStore.setActiveServerID(serverA.id)
            credentialStore.setSimulatedReadError(.interactionNotAllowed)
        } else if isBUnauth {
            profileStore.saveProfiles([serverA, serverB])
            profileStore.setActiveServerID(serverA.id)
            try? credentialStore.saveSession(serverID: serverA.id, session: validSession)
        } else {
            profileStore.saveProfiles([serverA, serverB])
            profileStore.setActiveServerID(serverA.id)
            try? credentialStore.saveSession(serverID: serverA.id, session: validSession)
            try? credentialStore.saveSession(serverID: serverB.id, session: validSession)
        }

        if isOfflineSnapshot {
            if let data = try? JSONDecoder().decode(BootstrapEnvelope.self, from: Data(FixtureURLProtocol.bootstrapA.utf8)),
               let payload = data.data {
                snapshotStore.saveBootstrap(serverID: serverA.id, data: payload, now: fixedNow.addingTimeInterval(-3600))
            }
        }

        FixtureURLProtocol.resetState(offline: isOfflineSnapshot, slowSwitch: isSlowSwitch)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureURLProtocol.self]
        let session = URLSession(configuration: config)

        let bioAdapter: BiometricAuthAdapter = isLockTest
            ? ScriptedBiometricAdapter(results: [.cancelled("身份验证已取消，请重试"), .success])
            : FakeBiometricAdapter(available: true, result: .success)

        return AppDependencies(
            profileStore: profileStore,
            credentialStore: credentialStore,
            snapshotStore: snapshotStore,
            biometricAdapter: bioAdapter,
            widgetWriter: WidgetWriter(appGroupID: "group.invalid.uitest", userDefaultsProvider: { defaults }),
            urlSession: session,
            nowProvider: { fixedNow },
            isUITestFixture: true,
            forcedDarkMode: forcedDarkMode,
            initialBiometricLockEnabled: isLockTest,
            startUnlockedForLockTest: isLockTest
        )
    }
}

private final class ScriptedBiometricAdapter: BiometricAuthAdapter, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [BiometricResult]
    private var index = 0

    init(results: [BiometricResult]) {
        self.results = results
    }

    func isAvailable() -> Bool { true }

    func authenticate(reason: String) async -> BiometricResult {
        lock.lock()
        defer { lock.unlock() }
        guard !results.isEmpty else { return .success }
        let res = results[min(index, results.count - 1)]
        index += 1
        return res
    }
}

private final class FixtureURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var offlineMode = false
    private static var slowSwitchMode = false
    private static var timeoutAttempted = false

    static func resetState(offline: Bool, slowSwitch: Bool) {
        lock.lock()
        offlineMode = offline
        slowSwitchMode = slowSwitch
        timeoutAttempted = false
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let host = (url.host ?? "").lowercased()
        // Hard guard: never hit real production servers from UI test fixture harness.
        guard host.hasSuffix(".fixture.invalid") else {
            sendJSON(url: url, status: 403, body: #"{"success":false,"message":"生产请求在测试夹具中已禁用"}"#)
            return
        }

        let path = url.path
        let isB = host.hasPrefix("b.")

        Self.lock.lock()
        let isOffline = Self.offlineMode
        let isSlow = Self.slowSwitchMode
        Self.lock.unlock()

        if isOffline && path == "/api/mobile/bootstrap" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }

        if path == "/api/login" {
            handleLogin(url: url)
            return
        }

        if path == "/api/mobile/bootstrap" {
            if isB && isSlow {
                Thread.sleep(forTimeInterval: 0.25)
            }
            sendJSON(url: url, status: 200, body: isB ? Self.bootstrapB : Self.bootstrapA)
            return
        }

        if path.hasPrefix("/api/subscriptions/") && path.hasSuffix("/reminders") {
            sendJSON(url: url, status: 200, body: #"{"rules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","matchMode":"range","repeatInWindow":"once","repeatUntil":"renewed","isEnabled":true}]}"#)
            return
        }

        if path.hasPrefix("/api/subscriptions/") {
            let id = String(path.dropFirst("/api/subscriptions/".count))
            if id == "sub-shared-1" {
                sendJSON(url: url, status: 200, body: isB ? Self.detailB : Self.detailA)
            } else if id == "sub-2" && !isB {
                sendJSON(url: url, status: 200, body: Self.detail2A)
            } else {
                sendJSON(url: url, status: 404, body: #"{"success":false,"message":"订阅不存在"}"#)
            }
            return
        }

        if path == "/api/logout" {
            sendJSON(url: url, status: 200, body: #"{"success":true}"#)
            return
        }

        sendJSON(url: url, status: 200, body: #"{"success":true}"#)
    }

    private func handleLogin(url: URL) {
        let bodyData = readBody(from: request)
        let json = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
        let username = (json["username"] as? String) ?? ""
        let password = (json["password"] as? String) ?? ""

        if username == "timeout-user" {
            Self.lock.lock()
            let alreadyTimedOut = Self.timeoutAttempted
            Self.timeoutAttempted = true
            Self.lock.unlock()
            if !alreadyTimedOut {
                client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
                return
            }
        }

        if password == "wrongpass" {
            sendJSON(url: url, status: 401, body: #"{"success":false,"message":"用户名或密码错误"}"#)
            return
        }

        sendJSON(url: url, status: 200, body: #"{"success":true,"token":"uitest-login-token","expiresInSeconds":2592000,"expiresAt":"2027-01-27T05:00:00Z"}"#)
    }

    private func readBody(from request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data
    }

    private func sendJSON(url: URL, status: Int, body: String) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static let detailA = #"{"id":"sub-shared-1","name":"A-iCloud+ 家庭","subscriptionMode":"cycle","customType":"云存储","category":"云服务","startDate":"2025-01-01","expiryDate":"2026-12-30T00:00:00Z","periodValue":1,"periodUnit":"month","endOfMonth":false,"notes":"家庭共享 200GB","amount":21.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","matchMode":"range","repeatInWindow":"once","repeatUntil":"renewed","isEnabled":true}],"paymentHistory":[{"id":"p1","date":"2026-11-30","amount":21.0,"currency":"CNY","type":"renew","note":"自动扣费"}]}"#
    private static let detail2A = #"{"id":"sub-2","name":"A-GitHub Pro","subscriptionMode":"cycle","customType":"开发","category":"AI 工具","expiryDate":"2027-01-02T00:00:00Z","periodValue":1,"periodUnit":"month","endOfMonth":false,"notes":"代码托管","amount":4.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}"#
    private static let detailB = #"{"id":"sub-shared-1","name":"B-隔离主机节点","subscriptionMode":"cycle","customType":"VPS","category":"主机","expiryDate":"2027-01-10T00:00:00Z","periodValue":1,"periodUnit":"month","endOfMonth":false,"notes":"实例 B 同 ID 隔离验证","amount":9.9,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}"#

    static let bootstrapA = """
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
    {"id":"sub-12","name":"A-对象存储","subscriptionMode":"cycle","customType":"备份","category":"云服务","expiryDate":"2027-07-01T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"冷备归档","amount":15.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-13","name":"A-邮件转发","subscriptionMode":"cycle","customType":"通信","category":"域名","expiryDate":"2027-08-12T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"自定义域名邮局","amount":24.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-14","name":"A-设计素材","subscriptionMode":"cycle","customType":"效率","category":"AI 工具","expiryDate":"2027-10-08T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"图标与字体","amount":39.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-15","name":"A-体育赛事","subscriptionMode":"cycle","customType":"影音","category":"流媒体","expiryDate":"2027-12-01T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"年度通票","amount":218.0,"currency":"CNY","isActive":true,"autoRenew":false,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-16","name":"A-末尾测试项","subscriptionMode":"cycle","customType":"归档","category":"域名","expiryDate":"2028-01-15T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"底部滚动验证","amount":88.0,"currency":"CNY","isActive":true,"autoRenew":false,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-inactive-1","name":"A-已停用音乐","subscriptionMode":"cycle","customType":"娱乐","category":"流媒体","expiryDate":"2026-10-01T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"停用归档","amount":15.0,"currency":"CNY","isActive":false,"autoRenew":false,"useLunar":false,"reminderRules":[],"paymentHistory":[]}]}}
    """

    private static let bootstrapB = """
    {"success":true,"data":{"version":"3.2.0","serverTime":"2026-12-28T05:00:00Z","timezone":"UTC","config":{"ADMIN_USERNAME":"work","TIMEZONE":"UTC","SHOW_LUNAR":false},"categories":["办公","主机"],"subscriptions":[\
    {"id":"sub-shared-1","name":"B-隔离主机节点","subscriptionMode":"cycle","customType":"VPS","category":"主机","expiryDate":"2027-01-10T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"实例 B 同 ID 隔离验证","amount":9.9,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-b2","name":"B-团队协作席位","subscriptionMode":"cycle","customType":"SaaS","category":"办公","expiryDate":"2027-02-01T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"仅实例 B 可见","amount":16.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}]}}
    """
}
