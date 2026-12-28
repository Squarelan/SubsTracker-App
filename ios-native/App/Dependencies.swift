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
            if let data = try? JSONDecoder().decode(BootstrapEnvelope.self, from: Data(FixtureBackendStore.bootstrapAJSON.utf8)),
               let payload = data.data {
                snapshotStore.saveBootstrap(serverID: serverA.id, data: payload, now: fixedNow.addingTimeInterval(-3600))
            }
        }

        FixtureBackendStore.shared.reset()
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

/// Thread-safe in-memory stateful mock backend supporting full P3 CRUD per isolated server (A / B).
final class FixtureBackendStore: @unchecked Sendable {
    static let shared = FixtureBackendStore()

    private let lock = NSLock()
    private var dataA: BootstrapData!
    private var dataB: BootstrapData!
    private var createSeq = 0
    private var paymentSeq = 0

    private init() {
        reset()
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        let dec = JSONDecoder()
        dataA = try! dec.decode(BootstrapEnvelope.self, from: Data(Self.bootstrapAJSON.utf8)).data!
        dataB = try! dec.decode(BootstrapEnvelope.self, from: Data(Self.bootstrapBJSON.utf8)).data!
        createSeq = 0
        paymentSeq = 0
    }

    private func get(_ isB: Bool) -> BootstrapData { isB ? dataB : dataA }
    private func set(_ isB: Bool, _ value: BootstrapData) {
        if isB { dataB = value } else { dataA = value }
    }

    func bootstrapData(isB: Bool) -> Data {
        lock.lock()
        defer { lock.unlock() }
        struct Env: Encodable {
            let success: Bool
            let data: BootstrapData
        }
        return (try? JSONEncoder().encode(Env(success: true, data: get(isB)))) ?? Data()
    }

    func getSubscription(isB: Bool, id: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard let sub = get(isB).subscriptions.first(where: { $0.id == id }) else { return nil }
        return try? JSONEncoder().encode(sub)
    }

    func getReminders(isB: Bool, id: String) -> Data {
        lock.lock()
        defer { lock.unlock() }
        let rules = get(isB).subscriptions.first(where: { $0.id == id })?.reminderRules ?? []
        struct Env: Encodable { let rules: [ReminderRule] }
        return (try? JSONEncoder().encode(Env(rules: rules))) ?? Data(#"{"rules":[]}"#.utf8)
    }

    func createSubscription(isB: Bool, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return (400, Data(#"{"success":false,"message":"无效请求体"}"#.utf8))
        }
        createSeq += 1
        let newID = "sub-created-\(createSeq)"
        let sub = decodeSubscription(id: newID, obj: obj, existingPayments: [])
        var current = get(isB)
        var list = current.subscriptions
        list.append(sub)
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return wrapSubscriptionResponse(sub)
    }

    func updateSubscription(isB: Bool, id: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let idx = current.subscriptions.firstIndex(where: { $0.id == id }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return (400, Data(#"{"success":false,"message":"无效请求体"}"#.utf8))
        }
        let existing = current.subscriptions[idx]
        let updated = decodeSubscription(id: id, obj: obj, existingPayments: existing.paymentHistory)
        var list = current.subscriptions
        list[idx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return wrapSubscriptionResponse(updated)
    }

    func deleteSubscription(isB: Bool, id: String) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let idx = current.subscriptions.firstIndex(where: { $0.id == id }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        var list = current.subscriptions
        list.remove(at: idx)
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    func renewSubscription(isB: Bool, id: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let idx = current.subscriptions.firstIndex(where: { $0.id == id }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let old = current.subscriptions[idx]
        let mult = max(1, (obj["periodMultiplier"] as? Int) ?? 1)
        let payDate = (obj["paymentDate"] as? String) ?? "2026-12-28"
        let payAmount = (obj["amount"] as? Double) ?? old.amount ?? 0
        let payNote = (obj["note"] as? String) ?? "手动续订"

        paymentSeq += 1
        let newPayment = PaymentRecord(
            id: "pay-renew-\(paymentSeq)",
            date: payDate,
            amount: payAmount,
            currency: old.currency,
            type: "renew",
            note: payNote
        )

        var nextExpiry = old.expiryDate
        if let expDate = old.parsedExpiryDate {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(secondsFromGMT: 0)!
            let comp: Calendar.Component = old.periodUnit == "day" ? .day : (old.periodUnit == "year" ? .year : .month)
            if let shifted = cal.date(byAdding: comp, value: old.periodValue * mult, to: expDate) {
                nextExpiry = ISO8601DateFormatter().string(from: shifted)
            }
        }

        var payments = old.paymentHistory
        payments.insert(newPayment, at: 0)
        let updated = Subscription(
            id: old.id,
            name: old.name,
            subscriptionMode: old.subscriptionMode,
            customType: old.customType,
            category: old.category,
            startDate: old.startDate,
            expiryDate: nextExpiry,
            periodValue: old.periodValue,
            periodUnit: old.periodUnit,
            endOfMonth: old.endOfMonth,
            notes: old.notes,
            amount: old.amount,
            currency: old.currency,
            lastPaymentDate: payDate,
            paymentHistory: payments,
            isActive: old.isActive,
            autoRenew: old.autoRenew,
            useLunar: old.useLunar,
            reminderRules: old.reminderRules
        )
        var list = current.subscriptions
        list[idx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return wrapSubscriptionResponse(updated)
    }

    func toggleStatus(isB: Bool, id: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let idx = current.subscriptions.firstIndex(where: { $0.id == id }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let old = current.subscriptions[idx]
        let nextActive = (obj["isActive"] as? Bool) ?? !old.isActive
        let updated = Subscription(
            id: old.id, name: old.name, subscriptionMode: old.subscriptionMode, customType: old.customType,
            category: old.category, startDate: old.startDate, expiryDate: old.expiryDate,
            periodValue: old.periodValue, periodUnit: old.periodUnit, endOfMonth: old.endOfMonth,
            notes: old.notes, amount: old.amount, currency: old.currency, lastPaymentDate: old.lastPaymentDate,
            paymentHistory: old.paymentHistory, isActive: nextActive, autoRenew: old.autoRenew,
            useLunar: old.useLunar, reminderRules: old.reminderRules
        )
        var list = current.subscriptions
        list[idx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    func createCategory(isB: Bool, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        guard let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let name = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else {
            return (400, Data(#"{"success":false,"message":"分类名称不能为空"}"#.utf8))
        }
        var current = get(isB)
        var cats = current.categories
        if !cats.contains(name) { cats.append(name) }
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: cats, subscriptions: current.subscriptions))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    func updatePayment(isB: Bool, subID: String, paymentID: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let sIdx = current.subscriptions.firstIndex(where: { $0.id == subID }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let oldSub = current.subscriptions[sIdx]
        guard let pIdx = oldSub.paymentHistory.firstIndex(where: { $0.id == paymentID }) else {
            return (404, Data(#"{"success":false,"message":"付款记录不存在"}"#.utf8))
        }
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let oldPay = oldSub.paymentHistory[pIdx]
        var payments = oldSub.paymentHistory
        payments[pIdx] = PaymentRecord(
            id: oldPay.id,
            date: (obj["date"] as? String) ?? oldPay.date,
            amount: (obj["amount"] as? Double) ?? oldPay.amount,
            currency: (obj["currency"] as? String) ?? oldPay.currency,
            type: oldPay.type,
            note: (obj["note"] as? String) ?? oldPay.note
        )
        let updated = Subscription(
            id: oldSub.id, name: oldSub.name, subscriptionMode: oldSub.subscriptionMode, customType: oldSub.customType,
            category: oldSub.category, startDate: oldSub.startDate, expiryDate: oldSub.expiryDate,
            periodValue: oldSub.periodValue, periodUnit: oldSub.periodUnit, endOfMonth: oldSub.endOfMonth,
            notes: oldSub.notes, amount: oldSub.amount, currency: oldSub.currency, lastPaymentDate: oldSub.lastPaymentDate,
            paymentHistory: payments, isActive: oldSub.isActive, autoRenew: oldSub.autoRenew,
            useLunar: oldSub.useLunar, reminderRules: oldSub.reminderRules
        )
        var list = current.subscriptions
        list[sIdx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    func deletePayment(isB: Bool, subID: String, paymentID: String) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let sIdx = current.subscriptions.firstIndex(where: { $0.id == subID }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let oldSub = current.subscriptions[sIdx]
        guard let pIdx = oldSub.paymentHistory.firstIndex(where: { $0.id == paymentID }) else {
            return (404, Data(#"{"success":false,"message":"付款记录不存在"}"#.utf8))
        }
        var payments = oldSub.paymentHistory
        payments.remove(at: pIdx)
        let updated = Subscription(
            id: oldSub.id, name: oldSub.name, subscriptionMode: oldSub.subscriptionMode, customType: oldSub.customType,
            category: oldSub.category, startDate: oldSub.startDate, expiryDate: oldSub.expiryDate,
            periodValue: oldSub.periodValue, periodUnit: oldSub.periodUnit, endOfMonth: oldSub.endOfMonth,
            notes: oldSub.notes, amount: oldSub.amount, currency: oldSub.currency, lastPaymentDate: oldSub.lastPaymentDate,
            paymentHistory: payments, isActive: oldSub.isActive, autoRenew: oldSub.autoRenew,
            useLunar: oldSub.useLunar, reminderRules: oldSub.reminderRules
        )
        var list = current.subscriptions
        list[sIdx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    private func decodeSubscription(id: String, obj: [String: Any], existingPayments: [PaymentRecord]) -> Subscription {
        let expRaw = (obj["expiryDate"] as? String) ?? "2027-01-27"
        let expISO = expRaw.contains("T") ? expRaw : "\(expRaw)T00:00:00Z"
        let amount = obj["amount"] as? Double
        var rules: [ReminderRule] = []
        if let rawRules = obj["reminderRules"],
           let rData = try? JSONSerialization.data(withJSONObject: rawRules),
           let decodedRules = try? JSONDecoder().decode([ReminderRule].self, from: rData) {
            rules = decodedRules
        }
        return Subscription(
            id: id,
            name: (obj["name"] as? String) ?? "",
            subscriptionMode: (obj["subscriptionMode"] as? String) ?? "cycle",
            customType: (obj["customType"] as? String) ?? "",
            category: (obj["category"] as? String) ?? "",
            startDate: obj["startDate"] as? String,
            expiryDate: expISO,
            periodValue: (obj["periodValue"] as? Int) ?? 1,
            periodUnit: (obj["periodUnit"] as? String) ?? "month",
            endOfMonth: (obj["endOfMonth"] as? Bool) ?? false,
            notes: (obj["notes"] as? String) ?? "",
            amount: amount,
            currency: (obj["currency"] as? String) ?? "CNY",
            paymentHistory: existingPayments,
            isActive: (obj["isActive"] as? Bool) ?? true,
            autoRenew: (obj["autoRenew"] as? Bool) ?? true,
            useLunar: (obj["useLunar"] as? Bool) ?? false,
            reminderRules: rules
        )
    }

    private func wrapSubscriptionResponse(_ sub: Subscription) -> (Int, Data) {
        struct Env: Encodable { let success: Bool; let subscription: Subscription }
        let data = (try? JSONEncoder().encode(Env(success: true, subscription: sub))) ?? Data()
        return (200, data)
    }

    static let bootstrapAJSON = """
    {"success":true,"data":{"version":"3.2.0","serverTime":"2026-12-28T05:00:00Z","timezone":"Asia/Shanghai","config":{"ADMIN_USERNAME":"demo","TIMEZONE":"Asia/Shanghai","SHOW_LUNAR":true},"categories":["云服务","流媒体","AI 工具","域名"],"subscriptions":[\
    {"id":"sub-shared-1","name":"A-iCloud+ 家庭","subscriptionMode":"cycle","customType":"云存储","category":"云服务","startDate":"2025-01-01","expiryDate":"2026-12-30T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"家庭共享 200GB","amount":21.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","matchMode":"range","repeatInWindow":"once","repeatUntil":"renewed","isEnabled":true}],"paymentHistory":[{"id":"p1","date":"2026-11-30","amount":21.0,"currency":"CNY","type":"renew","note":"自动扣费"}]},\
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

    static let bootstrapBJSON = """
    {"success":true,"data":{"version":"3.2.0","serverTime":"2026-12-28T05:00:00Z","timezone":"UTC","config":{"ADMIN_USERNAME":"work","TIMEZONE":"UTC","SHOW_LUNAR":false},"categories":["办公","主机"],"subscriptions":[\
    {"id":"sub-shared-1","name":"B-隔离主机节点","subscriptionMode":"cycle","customType":"VPS","category":"主机","expiryDate":"2027-01-10T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"实例 B 同 ID 隔离验证","amount":9.9,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-b2","name":"B-团队协作席位","subscriptionMode":"cycle","customType":"SaaS","category":"办公","expiryDate":"2027-02-01T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"仅实例 B 可见","amount":16.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}]}}
    """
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
        guard host.hasSuffix(".fixture.invalid") else {
            sendData(url: url, status: 403, data: Data(#"{"success":false,"message":"生产请求在测试夹具中已禁用"}"#.utf8))
            return
        }

        let method = (request.httpMethod ?? "GET").uppercased()
        let path = url.path
        let isB = host.hasPrefix("b.")
        let bodyData = readBody(from: request)

        Self.lock.lock()
        let isOffline = Self.offlineMode
        let isSlow = Self.slowSwitchMode
        Self.lock.unlock()

        if isOffline && path == "/api/mobile/bootstrap" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }

        if path == "/api/login" {
            handleLogin(url: url, bodyData: bodyData)
            return
        }

        if path == "/api/mobile/bootstrap" {
            if isB && isSlow { Thread.sleep(forTimeInterval: 0.25) }
            sendData(url: url, status: 200, data: FixtureBackendStore.shared.bootstrapData(isB: isB))
            return
        }

        if path == "/api/categories" && method == "POST" {
            let (st, data) = FixtureBackendStore.shared.createCategory(isB: isB, body: bodyData)
            sendData(url: url, status: st, data: data)
            return
        }

        if path == "/api/subscriptions" && method == "POST" {
            let (st, data) = FixtureBackendStore.shared.createSubscription(isB: isB, body: bodyData)
            sendData(url: url, status: st, data: data)
            return
        }

        if path.hasPrefix("/api/subscriptions/") {
            let rest = String(path.dropFirst("/api/subscriptions/".count))
            let parts = rest.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
            if parts.count == 1 {
                let id = parts[0]
                if method == "GET" {
                    if let d = FixtureBackendStore.shared.getSubscription(isB: isB, id: id) {
                        sendData(url: url, status: 200, data: d)
                    } else {
                        sendData(url: url, status: 404, data: Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
                    }
                    return
                }
                if method == "PUT" {
                    let (st, data) = FixtureBackendStore.shared.updateSubscription(isB: isB, id: id, body: bodyData)
                    sendData(url: url, status: st, data: data)
                    return
                }
                if method == "DELETE" {
                    let (st, data) = FixtureBackendStore.shared.deleteSubscription(isB: isB, id: id)
                    sendData(url: url, status: st, data: data)
                    return
                }
            } else if parts.count == 2 {
                let id = parts[0]
                switch parts[1] {
                case "reminders":
                    sendData(url: url, status: 200, data: FixtureBackendStore.shared.getReminders(isB: isB, id: id))
                    return
                case "renew":
                    let (st, data) = FixtureBackendStore.shared.renewSubscription(isB: isB, id: id, body: bodyData)
                    sendData(url: url, status: st, data: data)
                    return
                case "toggle-status":
                    let (st, data) = FixtureBackendStore.shared.toggleStatus(isB: isB, id: id, body: bodyData)
                    sendData(url: url, status: st, data: data)
                    return
                case "test-notify":
                    sendData(url: url, status: 200, data: Data(#"{"success":true,"message":"测试通知已发送"}"#.utf8))
                    return
                default:
                    break
                }
            } else if parts.count == 3 && parts[1] == "payments" {
                let subID = parts[0]
                let payID = parts[2]
                if method == "PUT" {
                    let (st, data) = FixtureBackendStore.shared.updatePayment(isB: isB, subID: subID, paymentID: payID, body: bodyData)
                    sendData(url: url, status: st, data: data)
                    return
                }
                if method == "DELETE" {
                    let (st, data) = FixtureBackendStore.shared.deletePayment(isB: isB, subID: subID, paymentID: payID)
                    sendData(url: url, status: st, data: data)
                    return
                }
            }
        }

        if path == "/api/logout" {
            sendData(url: url, status: 200, data: Data(#"{"success":true}"#.utf8))
            return
        }

        sendData(url: url, status: 200, data: Data(#"{"success":true}"#.utf8))
    }

    private func handleLogin(url: URL, bodyData: Data) {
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
            sendData(url: url, status: 401, data: Data(#"{"success":false,"message":"用户名或密码错误"}"#.utf8))
            return
        }

        sendData(url: url, status: 200, data: Data(#"{"success":true,"token":"uitest-login-token","expiresInSeconds":2592000,"expiresAt":"2027-01-27T05:00:00Z"}"#.utf8))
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
            if read > 0 { data.append(buffer, count: read) } else { break }
        }
        return data
    }

    private func sendData(url: URL, status: Int, data: Data) {
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
