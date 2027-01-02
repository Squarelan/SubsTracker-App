import Foundation
import SwiftUI
import SubsTrackerCore
import SubsTrackerShared

final class AppDependencies: ObservableObject {
    static let sharedLive = AppDependencies.makeLive()

    let identity: AppIdentity
    let defaults: UserDefaults
    let coordinator: SessionCoordinator
    let profileStore: ProfileStore
    let credentialStore: CredentialStore
    let snapshotStore: SnapshotStore
    @MainActor private var _iconStore: SubscriptionIconStore?
    @MainActor var iconStore: SubscriptionIconStore {
        if let existing = _iconStore { return existing }
        let created = SubscriptionIconStore(defaults: defaults)
        _iconStore = created
        return created
    }
    let biometricAdapter: BiometricAuthAdapter
    let widgetWriter: WidgetWriter
    let notificationReconciler: LocalNotificationReconciler
    let backgroundRefreshManager: BackgroundRefreshManager
    let networkRecoveryMonitor = NetworkRecoveryMonitor()
    let migrationCoordinator: LegacyMigrationCoordinator?
    let legacyRevoker: LegacyCredentialRevoking?
    let unknownWriteTracker = PendingUnknownWriteTracker()
    @MainActor private var _lockController: AppLockController?
    @MainActor var lockController: AppLockController {
        if let existing = _lockController { return existing }
        let created = AppLockController()
        _lockController = created
        return created
    }
    @MainActor private var _pendingIntents: PendingIntentQueue?
    @MainActor var pendingIntents: PendingIntentQueue {
        if let existing = _pendingIntents { return existing }
        let created = PendingIntentQueue()
        _pendingIntents = created
        return created
    }
    let urlSession: URLSession
    let updateEndpointURL: URL
    let nowProvider: @Sendable () -> Date
    let isUITestFixture: Bool
    let forcedDarkMode: Bool
    let startUnlockedForLockTest: Bool
    let showWidthControlsForUITest: Bool

    @Published var pendingMigrationRetry = false
    @Published private(set) var mutationVersion: Int = 0
    @Published var debugWindowWidthOverride: CGFloat? = nil
    private var startupExecuted = false
    private var lastStartupOutcome: LegacyMigrationOutcome?

    @Published var biometricLockEnabled: Bool {
        didSet {
            if !isUITestFixture {
                defaults.set(biometricLockEnabled, forKey: lockKey)
            }
        }
    }

    @Published var navPrefs: NavigationPreferences {
        didSet {
            if !isUITestFixture {
                navPrefs.save(defaults: defaults, key: LegacyMigrationCoordinator.targetNavPrefsKey)
            }
        }
    }

    private let lockKey = LegacyMigrationCoordinator.targetBiometricLockKey
    private let bgLock = NSLock()
    private var bgRefreshRegistered = false

    init(
        identity: AppIdentity = .current,
        defaults: UserDefaults = .standard,
        profileStore: ProfileStore,
        credentialStore: CredentialStore,
        snapshotStore: SnapshotStore,
        biometricAdapter: BiometricAuthAdapter,
        widgetWriter: WidgetWriter,
        notificationReconciler: LocalNotificationReconciler,
        backgroundRefreshManager: BackgroundRefreshManager = BackgroundRefreshManager(),
        migrationCoordinator: LegacyMigrationCoordinator? = nil,
        legacyRevoker: LegacyCredentialRevoking? = nil,
        urlSession: URLSession,
        updateEndpointURL: URL = AppUpdateChecker.defaultEndpointURL,
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        isUITestFixture: Bool = false,
        forcedDarkMode: Bool = false,
        initialBiometricLockEnabled: Bool? = nil,
        initialNavPrefs: NavigationPreferences? = nil,
        startUnlockedForLockTest: Bool = false,
        showWidthControlsForUITest: Bool = false,
        initialDebugWindowWidth: CGFloat? = nil
    ) {
        self.identity = identity
        self.defaults = defaults
        self.profileStore = profileStore
        self.credentialStore = credentialStore
        self.snapshotStore = snapshotStore
        self.biometricAdapter = biometricAdapter
        self.widgetWriter = widgetWriter
        self.notificationReconciler = notificationReconciler
        self.backgroundRefreshManager = backgroundRefreshManager
        self.migrationCoordinator = migrationCoordinator
        self.legacyRevoker = legacyRevoker ?? migrationCoordinator
        self.urlSession = urlSession
        self.updateEndpointURL = updateEndpointURL
        self.nowProvider = nowProvider
        self.isUITestFixture = isUITestFixture
        self.forcedDarkMode = forcedDarkMode
        self.startUnlockedForLockTest = startUnlockedForLockTest
        self.showWidthControlsForUITest = showWidthControlsForUITest
        self.debugWindowWidthOverride = initialDebugWindowWidth
        self.biometricLockEnabled = initialBiometricLockEnabled ?? defaults.bool(forKey: lockKey)
        self.navPrefs = initialNavPrefs ?? (isUITestFixture ? .default : NavigationPreferences.load(defaults: defaults, key: LegacyMigrationCoordinator.targetNavPrefsKey))
        let authRepo = AuthRepository(session: urlSession)
        self.coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credentialStore,
            snapshotStore: snapshotStore,
            authRepository: authRepo,
            urlSession: urlSession,
            widgetCleaner: widgetWriter,
            notificationCleaner: notificationReconciler,
            legacyRevoker: legacyRevoker ?? migrationCoordinator,
            nowProvider: nowProvider
        )
    }

    /// Ensures multi-Scene launches (Window B on iPadOS) NEVER re-run legacy migration
    /// or reset the active session stamp established by Window A.
    @MainActor
    @discardableResult
    func performStartupSequenceOnce() async -> LegacyMigrationOutcome? {
        if startupExecuted {
            return lastStartupOutcome
        }
        startupExecuted = true
        let outcome = await performStartupSequence(lockController: lockController)
        lastStartupOutcome = outcome
        return outcome
    }

    @MainActor
    func notifyDataMutated() {
        mutationVersion += 1
    }

    @MainActor
    func enqueueExternalDeepLink(_ url: URL, acceptedSchemes: Set<String>) {
        guard let parsed = DeepLinkParser.parse(url, acceptedSchemes: acceptedSchemes) else { return }
        pendingIntents.enqueue(parsed, now: nowProvider())
    }

    @MainActor
    func consumePendingDeepLinkIfReady(isAuthenticated: Bool, activeServerID: String?) -> ParsedDeepLink? {
        pendingIntents.consumeIfReady(
            isAuthenticated: isAuthenticated,
            isLocked: lockController.isLocked,
            activeServerID: activeServerID
        )
    }

    @MainActor
    @discardableResult
    func performStartupSequence(lockController: AppLockController) async -> LegacyMigrationOutcome? {
        await coordinator.setIconCleaner(iconStore)
        var migrationOutcome: LegacyMigrationOutcome?
        if let migrationCoordinator {
            let outcome = migrationCoordinator.runIfNeeded()
            migrationOutcome = outcome
            // Re-read migrated live preferences BEFORE restoring session or rendering sensitive views.
            biometricLockEnabled = defaults.bool(forKey: lockKey)
            navPrefs = NavigationPreferences.load(defaults: defaults, key: LegacyMigrationCoordinator.targetNavPrefsKey)

            switch outcome {
            case .deferredKeychainLocked:
                pendingMigrationRetry = true
                if biometricLockEnabled && !startUnlockedForLockTest {
                    lockController.onColdLaunch(lockEnabled: true)
                }
                await coordinator.reportStartupDeferred(message: "设备钥匙串暂时锁定，旧版数据已安全保留，解锁后将自动继续迁移。")
                return outcome
            case .migratedRequiresRelogin(_, _, let reason):
                pendingMigrationRetry = false
                if biometricLockEnabled && !startUnlockedForLockTest {
                    lockController.onColdLaunch(lockEnabled: true)
                }
                await coordinator.requireReloginAfterMigration(message: reason)
                return outcome
            default:
                pendingMigrationRetry = false
            }
        }

        if biometricLockEnabled && !startUnlockedForLockTest {
            lockController.onColdLaunch(lockEnabled: true)
        }
        await coordinator.restoreSession()
        return migrationOutcome
    }

    @MainActor
    @discardableResult
    func retryDeferredMigrationIfNeeded(lockController: AppLockController) async -> LegacyMigrationOutcome? {
        guard pendingMigrationRetry else { return nil }
        return await performStartupSequence(lockController: lockController)
    }

    @discardableResult
    func registerBackgroundRefreshOnLaunch() -> Bool {
        bgLock.lock()
        if bgRefreshRegistered {
            bgLock.unlock()
            return true
        }
        bgRefreshRegistered = true
        bgLock.unlock()
        return backgroundRefreshManager.register { [weak self] in
            guard let self else { return false }
            return await self.performBackgroundRefreshCycle()
        }
    }

    @discardableResult
    func scheduleBackgroundRefreshIfEligible() async -> Bool {
        guard await notificationReconciler.isEnabled else {
            cancelBackgroundRefresh()
            return false
        }
        guard case .authenticated = await coordinator.currentStatus() else {
            cancelBackgroundRefresh()
            return false
        }
        return backgroundRefreshManager.scheduleNextRefresh(now: nowProvider())
    }

    func cancelBackgroundRefresh() {
        backgroundRefreshManager.cancelPendingRefresh()
    }

    /// Headless background refresh cycle (callable with zero UI open).
    /// Checks opt-in state, active session, fetches fresh bootstrap or acceptable snapshot,
    /// reconciles notifications/Widget, and schedules next refresh.
    func performBackgroundRefreshCycle() async -> Bool {
        guard !Task.isCancelled else { return false }
        guard await notificationReconciler.isEnabled else {
            cancelBackgroundRefresh()
            return false
        }
        if case .loading = await coordinator.currentStatus() {
            await coordinator.restoreSession()
        }
        guard case .authenticated(let profile, let stamp) = await coordinator.currentStatus(),
              let client = await coordinator.currentClient(),
              client.currentStamp == stamp else {
            cancelBackgroundRefresh()
            return false
        }

        let bootstrap: BootstrapData
        var expectedSeq: Int? = nil
        do {
            guard let ticket = await coordinator.issueBootstrapTicket(for: stamp) else {
                return false
            }
            let fresh = try await BootstrapRepository(client: client).fetch()
            guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else {
                return false
            }
            let committed = await coordinator.commitBootstrap(
                fresh,
                for: stamp,
                requestSeq: ticket,
                now: nowProvider()
            )
            if committed {
                bootstrap = fresh
                expectedSeq = ticket
            } else {
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp),
                      let latest = snapshotStore.loadBootstrap(serverID: profile.id)?.data else {
                    return false
                }
                bootstrap = latest
                expectedSeq = await coordinator.currentCommittedBootstrapSeq(for: stamp)
            }
        } catch {
            guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp),
                  let cached = snapshotStore.loadBootstrap(serverID: profile.id)?.data else {
                return false
            }
            bootstrap = cached
            expectedSeq = await coordinator.currentCommittedBootstrapSeq(for: stamp)
        }

        guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else {
            return false
        }
        if let expectedSeq, await coordinator.currentCommittedBootstrapSeq(for: stamp) > expectedSeq {
            // A newer foreground/background bootstrap has already committed; do not overwrite its Widget or reminders.
            return true
        }
        let summary = await syncDeviceRemindersAndWidget(
            bootstrap: bootstrap,
            serverID: profile.id,
            serverName: profile.name,
            stamp: stamp,
            expectedBootstrapSeq: expectedSeq
        )
        guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else {
            return false
        }
        _ = backgroundRefreshManager.scheduleNextRefresh(now: nowProvider())
        return (summary?.failedCount ?? 0) == 0
    }

    func syncDeviceRemindersAndWidget(
        bootstrap: BootstrapData,
        serverID: String,
        serverName: String?,
        stamp: SessionStamp,
        expectedBootstrapSeq: Int? = nil
    ) async -> ReconcileSummary? {
        guard await coordinator.isCurrent(stamp: stamp) else { return nil }
        if let expectedBootstrapSeq, await coordinator.currentCommittedBootstrapSeq(for: stamp) > expectedBootstrapSeq {
            return nil
        }
        _ = widgetWriter.sync(
            bootstrap: bootstrap,
            now: nowProvider(),
            serverID: serverID,
            serverName: serverName,
            isLocked: biometricLockEnabled,
            urlScheme: identity.urlScheme
        )
        let summary = await notificationReconciler.reconcile(
            bootstrap: bootstrap,
            serverID: serverID,
            now: nowProvider(),
            urlScheme: identity.urlScheme,
            epoch: stamp.epoch
        )
        return summary
    }

    /// Testable factory supporting synthetic legacy containers, injected Keychain/BGTask/Notification doubles.
    /// Production legacy migration runs ONLY when `allowLegacyMigration` is true AND `!identity.isPreviewOrDevelopment`.
    static func makeConfigured(
        identity: AppIdentity,
        defaults: UserDefaults,
        legacyDefaults: UserDefaults? = nil,
        credentialStore: CredentialStore,
        legacyKeychain: LegacyKeychainAdapter? = nil,
        notificationClient: UserNotificationClient = SystemUserNotificationClient(),
        biometricAdapter: BiometricAuthAdapter = SystemBiometricAdapter(),
        backgroundScheduler: BackgroundTaskScheduling = SystemBackgroundTaskScheduler(),
        widgetWriter: WidgetWriter? = nil,
        urlSession: URLSession = .shared,
        updateEndpointURL: URL = AppUpdateChecker.defaultEndpointURL,
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        allowLegacyMigration: Bool = false
    ) -> AppDependencies {
        let namespace = identity.bundleIdentifier
        let profileStore = ProfileStore(defaults: defaults, namespace: namespace)
        let snapshotStore = SnapshotStore(defaults: defaults, namespace: namespace)
        let reconciler = LocalNotificationReconciler(client: notificationClient, defaults: defaults, namespace: namespace)
        let bgManager = BackgroundRefreshManager(taskIdentifier: identity.bgTaskIdentifier, scheduler: backgroundScheduler)
        let writer = widgetWriter ?? WidgetWriter(appGroupID: identity.appGroupID)

        let migration: LegacyMigrationCoordinator?
        if allowLegacyMigration && !identity.isPreviewOrDevelopment,
           let legacyDefaults,
           let legacyKeychain {
            migration = LegacyMigrationCoordinator(
                legacyDefaults: legacyDefaults,
                targetDefaults: defaults,
                targetNamespace: namespace,
                profileStore: profileStore,
                credentialStore: credentialStore,
                legacyKeychain: legacyKeychain,
                nowProvider: nowProvider
            )
        } else {
            migration = nil
        }

        return AppDependencies(
            identity: identity,
            defaults: defaults,
            profileStore: profileStore,
            credentialStore: credentialStore,
            snapshotStore: snapshotStore,
            biometricAdapter: biometricAdapter,
            widgetWriter: writer,
            notificationReconciler: reconciler,
            backgroundRefreshManager: bgManager,
            migrationCoordinator: migration,
            legacyRevoker: migration,
            urlSession: urlSession,
            updateEndpointURL: updateEndpointURL,
            nowProvider: nowProvider
        )
    }

    static func makeLive(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppDependencies {
        if arguments.contains("--ui-test-fixture") {
            return makeFixtureHarness(arguments: arguments)
        }
        let identity = AppIdentity.current
        let namespace = identity.bundleIdentifier
        // Strict isolation: Preview/Development builds NEVER read production legacy Keychain or credentials.
        let allowProdMigration = !identity.isPreviewOrDevelopment
        return makeConfigured(
            identity: identity,
            defaults: .standard,
            legacyDefaults: allowProdMigration ? .standard : nil,
            credentialStore: KeychainCredentialStore(service: namespace),
            legacyKeychain: allowProdMigration ? SystemLegacyKeychainAdapter() : nil,
            allowLegacyMigration: allowProdMigration
        )
    }

    static func makeFixtureHarness(arguments: [String] = []) -> AppDependencies {
        let forcedDarkMode = arguments.contains("--ui-test-dark")
        let isUnauth = arguments.contains("--ui-test-unauth")
        let isRestoreFailed = arguments.contains("--ui-test-restore-failed")
        let isOfflineSnapshot = arguments.contains("--ui-test-offline-snapshot")
        let coldLock = arguments.contains("--ui-test-cold-lock")
        let coldLockAutoSuccess = arguments.contains("--ui-test-cold-lock-auto-success")
        let isLockTest = coldLock || coldLockAutoSuccess || arguments.contains("--ui-test-lock")
        let isBUnauth = arguments.contains("--ui-test-b-unauth")
        let isSlowSwitch = arguments.contains("--ui-test-slow-switch")
        let modesScenario = arguments.contains("--ui-test-modes-scenario")
        let showWidthControls = arguments.contains("--ui-test-window-width-controls")
        let initialWidth: CGFloat? = arguments.first(where: { $0.hasPrefix("--ui-test-window-width=") })
            .flatMap { Double($0.replacingOccurrences(of: "--ui-test-window-width=", with: "")) }
            .map { CGFloat($0) }

        let suiteName = "dev.sqdevs.substracker.native.uitest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)
        if coldLock || coldLockAutoSuccess {
            defaults.set(true, forKey: LegacyMigrationCoordinator.targetBiometricLockKey)
        }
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

        FixtureBackendStore.shared.reset(modesScenario: modesScenario)
        FixtureURLProtocol.resetState(offline: isOfflineSnapshot, slowSwitch: isSlowSwitch)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureURLProtocol.self]
        let session = URLSession(configuration: config)

        let bioAdapter: BiometricAuthAdapter
        if coldLockAutoSuccess {
            bioAdapter = FakeBiometricAdapter(available: true, result: .success)
        } else if isLockTest {
            bioAdapter = ScriptedBiometricAdapter(results: [.cancelled("身份验证已取消，请重试"), .success])
        } else {
            bioAdapter = FakeBiometricAdapter(available: true, result: .success)
        }

        let reconciler = LocalNotificationReconciler(
            client: FixtureUserNotificationClient(),
            defaults: defaults,
            namespace: "uitest"
        )
        return AppDependencies(
            defaults: defaults,
            profileStore: profileStore,
            credentialStore: credentialStore,
            snapshotStore: snapshotStore,
            biometricAdapter: bioAdapter,
            widgetWriter: WidgetWriter(appGroupID: "group.invalid.uitest", userDefaultsProvider: { defaults }),
            notificationReconciler: reconciler,
            urlSession: session,
            updateEndpointURL: URL(string: "https://api.fixture.invalid/releases/latest")!,
            nowProvider: { fixedNow },
            isUITestFixture: true,
            forcedDarkMode: forcedDarkMode,
            initialBiometricLockEnabled: (coldLock || coldLockAutoSuccess) ? nil : isLockTest,
            initialNavPrefs: .default,
            startUnlockedForLockTest: isLockTest && !coldLock && !coldLockAutoSuccess,
            showWidthControlsForUITest: showWidthControls,
            initialDebugWindowWidth: initialWidth
        )
    }
}

private final class FixtureUserNotificationClient: UserNotificationClient, @unchecked Sendable {
    private let lock = NSLock()
    private var status: NotificationAuthStatus = .notDetermined
    private var pending: [String: LocalNotificationRequest] = [:]

    func authorizationStatus() async -> NotificationAuthStatus {
        lock.lock()
        defer { lock.unlock() }
        return status
    }

    func requestAuthorization() async -> Bool {
        lock.lock()
        defer { lock.unlock() }
        status = .authorized
        return true
    }

    func pendingIdentifiers(prefix: String) async -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return pending.keys.filter { $0.hasPrefix(prefix) }
    }

    func add(_ request: LocalNotificationRequest) async throws {
        lock.lock()
        defer { lock.unlock() }
        pending[request.identifier] = request
    }

    func removePending(identifiers: [String]) async {
        lock.lock()
        defer { lock.unlock() }
        for id in identifiers { pending.removeValue(forKey: id) }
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
    private var trashedA: [SubscriptionHistoryItem] = []
    private var archivedA: [SubscriptionHistoryItem] = []
    private var serverIconRevisions: [String: (rev: Int, pref: SubscriptionIconPreference)] = [:]
    private var createSeq = 0
    private var paymentSeq = 0

    private init() {
        reset()
    }

    func reset(modesScenario: Bool = false) {
        lock.lock()
        defer { lock.unlock() }
        let dec = JSONDecoder()
        dataA = try! dec.decode(BootstrapEnvelope.self, from: Data(Self.bootstrapAJSON.utf8)).data!
        dataB = try! dec.decode(BootstrapEnvelope.self, from: Data(Self.bootstrapBJSON.utf8)).data!
        trashedA = []
        archivedA = []
        serverIconRevisions = [:]
        createSeq = 0
        paymentSeq = 0
        if modesScenario {
            let caps = BootstrapCapabilities(
                subscriptionIcons: true,
                subscriptionModes: SubscriptionModesCapability(
                    version: 1,
                    modes: ["cycle", "reset", "once", "lifetime"],
                    actions: ["delete", "archive", "keep"],
                    retentionDays: 7,
                    automationReady: true,
                    serverNow: "2026-12-28T05:00:00Z",
                    timezone: "Asia/Shanghai"
                )
            )
            var subs = dataA.subscriptions.map { sub -> Subscription in
                if sub.id == "sub-shared-1" {
                    return Subscription(
                        id: sub.id, name: sub.name, subscriptionMode: sub.subscriptionMode, customType: sub.customType,
                        category: sub.category, startDate: sub.startDate, expiryDate: sub.expiryDate, expiryDay: sub.expiryDay,
                        periodValue: sub.periodValue, periodUnit: sub.periodUnit, endOfMonth: sub.endOfMonth,
                        notes: sub.notes, amount: sub.amount, currency: sub.currency, lastPaymentDate: sub.lastPaymentDate,
                        paymentHistory: sub.paymentHistory, isActive: sub.isActive, autoRenew: sub.autoRenew,
                        useLunar: sub.useLunar, expiryAction: sub.expiryAction, retentionDays: sub.retentionDays,
                        lifecycleState: sub.lifecycleState, revision: sub.revision, processedAt: sub.processedAt,
                        purgeAt: sub.purgeAt, reminderRules: sub.reminderRules,
                        reminderRulesSummary: sub.reminderRulesSummary, reminderUnit: sub.reminderUnit,
                        reminderValue: sub.reminderValue,
                        iconState: SubscriptionIconState(revision: 1, icon: .symbol("cloud", color: "blue"))
                    )
                }
                return sub
            }
            // Server already advanced sub-shared-1 icon to rev 2 so first UI edit triggers real 409 conflict
            serverIconRevisions["sub-shared-1"] = (rev: 2, pref: .symbol("music", color: "green"))
            subs.append(
                Subscription(
                    id: "sub-once-expired-1",
                    name: "A-已过期一次性券",
                    subscriptionMode: "once",
                    customType: "券",
                    category: "流媒体",
                    startDate: "2026-12-01",
                    expiryDate: "2026-12-20T00:00:00Z",
                    expiryDay: "2026-12-20",
                    notes: "已停用且已过期的一次性订阅",
                    amount: 19.9,
                    currency: "CNY",
                    isActive: false,
                    autoRenew: false,
                    useLunar: false,
                    expiryAction: "delete",
                    retentionDays: 7,
                    lifecycleState: "normal",
                    revision: 2
                )
            )
            dataA = BootstrapData(
                version: dataA.version,
                serverTime: dataA.serverTime,
                timezone: dataA.timezone,
                config: dataA.config,
                categories: dataA.categories,
                subscriptions: subs,
                capabilities: caps
            )
            trashedA = [
                SubscriptionHistoryItem(
                    subscription: Subscription(
                        id: "sub-trashed-once-1",
                        name: "A-过期流量券",
                        subscriptionMode: "once",
                        customType: "流量",
                        category: "云服务",
                        startDate: "2026-12-01",
                        expiryDate: "2026-12-26T00:00:00Z",
                        expiryDay: "2026-12-26",
                        amount: 12.0,
                        currency: "CNY",
                        isActive: true,
                        autoRenew: false,
                        expiryAction: "delete",
                        retentionDays: 7,
                        lifecycleState: "trashed",
                        revision: 3,
                        processedAt: "2026-12-27T00:00:00Z",
                        purgeAt: "2027-01-03T00:00:00Z"
                    ),
                    lifecycleState: "trashed",
                    revision: 3,
                    processedAt: "2026-12-27T00:00:00Z",
                    purgeAt: "2027-01-03T00:00:00Z",
                    retentionDays: 7,
                    canRestore: true
                )
            ]
            archivedA = [
                SubscriptionHistoryItem(
                    subscription: Subscription(
                        id: "sub-archived-once-1",
                        name: "A-已归档季卡",
                        subscriptionMode: "once",
                        customType: "会员",
                        category: "流媒体",
                        startDate: "2026-09-01",
                        expiryDate: "2026-12-01T00:00:00Z",
                        expiryDay: "2026-12-01",
                        amount: 45.0,
                        currency: "CNY",
                        isActive: true,
                        autoRenew: false,
                        expiryAction: "archive",
                        lifecycleState: "archived",
                        revision: 2,
                        processedAt: "2026-12-02T00:00:00Z"
                    ),
                    lifecycleState: "archived",
                    revision: 2,
                    processedAt: "2026-12-02T00:00:00Z",
                    purgeAt: nil,
                    retentionDays: nil,
                    canRestore: true
                )
            ]
        }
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
        // 与单条 GET 一致，提醒规则只由独立接口返回。
        guard let data = try? JSONEncoder().encode(sub),
              var fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        fields.removeValue(forKey: "reminderRules")
        return try? JSONSerialization.data(withJSONObject: fields)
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
        let reqMode = (obj["subscriptionMode"] as? String) ?? "cycle"
        let reqAction = obj["expiryAction"] as? String
        if reqMode == "once" && reqAction == "delete" && (obj["deleteConfirmed"] as? Bool) != true {
            return (422, Data(#"{"success":false,"code":"DELETE_CONFIRM_REQUIRED","message":"启用自动删除或提前清理日期前必须显式确认"}"#.utf8))
        }
        createSeq += 1
        let newID = "sub-created-\(createSeq)"
        let sub = decodeSubscription(id: newID, obj: obj, existingPayments: [])
        var current = get(isB)
        var list = current.subscriptions
        list.append(sub)
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list, capabilities: current.capabilities))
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
        let reqMode = (obj["subscriptionMode"] as? String) ?? existing.subscriptionMode
        let reqAction = (obj["expiryAction"] as? String) ?? existing.expiryAction
        if reqMode == "once" && reqAction == "delete" && (existing.subscriptionMode != "once" || existing.expiryAction != "delete") && (obj["deleteConfirmed"] as? Bool) != true {
            return (422, Data(#"{"success":false,"code":"DELETE_CONFIRM_REQUIRED","message":"启用自动删除或提前清理日期前必须显式确认"}"#.utf8))
        }
        let updated = decodeSubscription(id: id, obj: obj, existingPayments: existing.paymentHistory, existingIconState: existing.iconState)
        var list = current.subscriptions
        list[idx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list, capabilities: current.capabilities))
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
        let expDay = old.expiryDay ?? String(old.expiryDate.prefix(10))
        if !old.isActive && nextActive && old.isOnce && old.expiryAction == "delete" && expDay < "2026-12-28" && (obj["deleteConfirmed"] as? Bool) != true {
            return (422, Data(#"{"success":false,"code":"DELETE_CONFIRM_REQUIRED","message":"该一次性订阅已过期，确认后启用可能立即移入回收站"}"#.utf8))
        }
        let updated = Subscription(
            id: old.id, name: old.name, subscriptionMode: old.subscriptionMode, customType: old.customType,
            category: old.category, startDate: old.startDate, expiryDate: old.expiryDate, expiryDay: old.expiryDay,
            periodValue: old.periodValue, periodUnit: old.periodUnit, endOfMonth: old.endOfMonth,
            notes: old.notes, amount: old.amount, currency: old.currency, lastPaymentDate: old.lastPaymentDate,
            paymentHistory: old.paymentHistory, isActive: nextActive, autoRenew: old.autoRenew,
            useLunar: old.useLunar, expiryAction: old.expiryAction, retentionDays: old.retentionDays,
            lifecycleState: old.lifecycleState, revision: old.revision + 1, reminderRules: old.reminderRules,
            iconState: old.iconState
        )
        var list = current.subscriptions
        list[idx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list, capabilities: current.capabilities))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    func listHistory(isB: Bool, state: String, query: String?) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        let source: [SubscriptionHistoryItem]
        if isB {
            source = []
        } else {
            source = state == "trashed" ? trashedA : archivedA
        }
        let q = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let filtered = q.isEmpty ? source : source.filter {
            $0.name.lowercased().contains(q) || $0.subscription.category.lowercased().contains(q)
        }
        let page = SubscriptionHistoryPage(
            state: state == "trashed" ? "trashed" : "archived",
            items: filtered,
            nextCursor: nil,
            serverNow: "2026-12-28T05:00:00Z",
            retentionDays: 7,
            timezone: get(isB).timezone
        )
        return (200, (try? JSONEncoder().encode(page)) ?? Data(#"{"state":"trashed","items":[]}"#.utf8))
    }

    func restoreHistory(isB: Bool, id: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        guard !isB else {
            return (404, Data(#"{"success":false,"message":"记录不存在"}"#.utf8))
        }
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let expectedRev = obj["expectedRevision"] as? Int
        let found: SubscriptionHistoryItem?
        if let idx = trashedA.firstIndex(where: { $0.id == id }) {
            let item = trashedA[idx]
            if let expectedRev, expectedRev != item.revision {
                return (409, Data(#"{"success":false,"code":"REVISION_CONFLICT","message":"记录状态已变更"}"#.utf8))
            }
            found = trashedA.remove(at: idx)
        } else if let idx = archivedA.firstIndex(where: { $0.id == id }) {
            let item = archivedA[idx]
            if let expectedRev, expectedRev != item.revision {
                return (409, Data(#"{"success":false,"code":"REVISION_CONFLICT","message":"记录状态已变更"}"#.utf8))
            }
            found = archivedA.remove(at: idx)
        } else {
            found = nil
        }
        guard let item = found else {
            return (404, Data(#"{"success":false,"message":"记录不存在"}"#.utf8))
        }
        let s = item.subscription
        let restored = Subscription(
            id: s.id, name: s.name, subscriptionMode: s.subscriptionMode, customType: s.customType,
            category: s.category, startDate: s.startDate, expiryDate: s.expiryDate, expiryDay: s.expiryDay,
            periodValue: s.periodValue, periodUnit: s.periodUnit, endOfMonth: s.endOfMonth,
            notes: s.notes, amount: s.amount, currency: s.currency, lastPaymentDate: s.lastPaymentDate,
            paymentHistory: s.paymentHistory, isActive: true, autoRenew: false,
            useLunar: false, expiryAction: "keep", retentionDays: nil,
            lifecycleState: "normal", revision: item.revision + 1, reminderRules: s.reminderRules,
            iconState: s.iconState
        )
        let current = get(false)
        var list = current.subscriptions
        list.append(restored)
        set(false, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list, capabilities: current.capabilities))
        return wrapSubscriptionResponse(restored)
    }

    func putIcon(isB: Bool, id: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let idx = current.subscriptions.firstIndex(where: { $0.id == id }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let expectedRev = (obj["expectedRevision"] as? Int) ?? 0
        guard let iconObj = obj["icon"],
              let iconData = try? JSONSerialization.data(withJSONObject: iconObj),
              let pref = try? JSONDecoder().decode(SubscriptionIconPreference.self, from: iconData) else {
            return (422, Data(#"{"success":false,"message":"图标参数无效"}"#.utf8))
        }
        let old = current.subscriptions[idx]
        let serverInfo = serverIconRevisions[id] ?? (rev: old.iconState?.revision ?? 0, pref: old.iconState?.icon ?? .auto())
        if expectedRev != serverInfo.rev {
            let state = SubscriptionIconState(revision: serverInfo.rev, icon: serverInfo.pref)
            struct ConflictEnv: Encodable {
                let success: Bool
                let code: String
                let message: String
                let iconState: SubscriptionIconState
            }
            let payload = ConflictEnv(
                success: false,
                code: "revision_conflict",
                message: "图标已被其他设备更新",
                iconState: state
            )
            return (409, (try? JSONEncoder().encode(payload)) ?? Data())
        }
        let nextState = SubscriptionIconState(revision: serverInfo.rev + 1, icon: pref)
        serverIconRevisions[id] = (rev: nextState.revision, pref: pref)
        let updated = Subscription(
            id: old.id, name: old.name, subscriptionMode: old.subscriptionMode, customType: old.customType,
            category: old.category, startDate: old.startDate, expiryDate: old.expiryDate, expiryDay: old.expiryDay,
            periodValue: old.periodValue, periodUnit: old.periodUnit, endOfMonth: old.endOfMonth,
            notes: old.notes, amount: old.amount, currency: old.currency, lastPaymentDate: old.lastPaymentDate,
            paymentHistory: old.paymentHistory, isActive: old.isActive, autoRenew: old.autoRenew,
            useLunar: old.useLunar, expiryAction: old.expiryAction, retentionDays: old.retentionDays,
            lifecycleState: old.lifecycleState, revision: old.revision, reminderRules: old.reminderRules,
            iconState: nextState
        )
        var list = current.subscriptions
        list[idx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list, capabilities: current.capabilities))
        struct OkEnv: Encodable { let success: Bool; let iconState: SubscriptionIconState }
        return (200, (try? JSONEncoder().encode(OkEnv(success: true, iconState: nextState))) ?? Data())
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

    private func decodeSubscription(id: String, obj: [String: Any], existingPayments: [PaymentRecord], existingIconState: SubscriptionIconState? = nil) -> Subscription {
        let expRaw = (obj["expiryDate"] as? String) ?? "2027-01-27"
        let expISO = expRaw.contains("T") ? expRaw : "\(expRaw)T00:00:00Z"
        let expDay = String(expRaw.prefix(10))
        let amount = obj["amount"] as? Double
        var rules: [ReminderRule] = []
        if let rawRules = obj["reminderRules"],
           let rData = try? JSONSerialization.data(withJSONObject: rawRules),
           let decodedRules = try? JSONDecoder().decode([ReminderRule].self, from: rData) {
            rules = decodedRules
        }
        let mode = (obj["subscriptionMode"] as? String) ?? "cycle"
        let expiryAction = mode == "once" ? ((obj["expiryAction"] as? String) ?? "keep") : nil
        let retentionDays = (mode == "once" && expiryAction == "delete") ? ((obj["retentionDays"] as? Int) ?? 7) : nil
        return Subscription(
            id: id,
            name: (obj["name"] as? String) ?? "",
            subscriptionMode: mode,
            customType: (obj["customType"] as? String) ?? "",
            category: (obj["category"] as? String) ?? "",
            startDate: obj["startDate"] as? String,
            expiryDate: mode == "lifetime" ? "" : expISO,
            expiryDay: mode == "lifetime" ? nil : expDay,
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
            expiryAction: expiryAction,
            retentionDays: retentionDays,
            lifecycleState: "normal",
            revision: ((obj["expectedRevision"] as? Int) ?? 0) + 1,
            reminderRules: rules,
            iconState: existingIconState
        )
    }

    func getConfig(isB: Bool) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        struct Env: Encodable {
            let success: Bool
            let config: SafeConfig
        }
        var fields = get(isB).config.dictionary
        if !isB && fields["REMINDER_RULE_TEMPLATES"] == nil {
            let rule: [String: Any] = ["type": "before_expiry", "value": 6, "unit": "hours"]
            fields["REMINDER_RULE_TEMPLATES"] = [["id": "tpl-six", "name": "提前六小时", "rules": [rule]] as [String: Any]]
        }
        let config = SafeConfig(dictionary: fields)
        return (200, (try? JSONEncoder().encode(Env(success: true, config: config))) ?? Data(#"{"success":true,"config":{}}"#.utf8))
    }

    func saveConfig(isB: Bool, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        let patch = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        var current = get(isB)
        var dict = current.config.dictionary
        let secretSet = Set(ChannelCatalog.allSecretKeys)
        var rotated = false
        for (k, v) in patch {
            if k == "CLEAR_SECRET_FIELDS", let fields = v as? [String] {
                for f in fields {
                    dict.removeValue(forKey: f)
                    dict["\(f)_CONFIGURED"] = false
                }
            } else if k == "ADMIN_PASSWORD" {
                dict["IS_DEFAULT_PASSWORD"] = false
                rotated = true
            } else if secretSet.contains(k) {
                if let s = v as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    dict["\(k)_CONFIGURED"] = true
                }
            } else {
                dict[k] = v
            }
        }
        let nextConfig = SafeConfig(dictionary: dict)
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: nextConfig, categories: current.categories, subscriptions: current.subscriptions))
        var resp: [String: Any] = ["success": true]
        if let cfgObj = try? JSONSerialization.jsonObject(with: nextConfig.rawJSONData) {
            resp["config"] = cfgObj
        }
        if rotated {
            resp["token"] = "uitest-rotated-token"
            resp["expiresInSeconds"] = 2592000
            resp["expiresAt"] = "2027-01-27T05:00:00Z"
        }
        return (200, (try? JSONSerialization.data(withJSONObject: resp)) ?? Data(#"{"success":true}"#.utf8))
    }

    func exportBackupJSON(isB: Bool, includeSecrets: Bool) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        let current = get(isB)
        var cfg = current.config.dictionary
        if includeSecrets {
            cfg["BARK_DEVICE_KEY"] = "FIXTURE_SECRET_EXPORT_ONLY"
        }
        let subsData = (try? JSONEncoder().encode(current.subscriptions)) ?? Data("[]".utf8)
        let subsObj = (try? JSONSerialization.jsonObject(with: subsData)) ?? []
        let payload: [String: Any] = [
            "version": current.version,
            "includeSecrets": includeSecrets,
            "categories": current.categories,
            "config": cfg,
            "subscriptions": subsObj
        ]
        return (200, (try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])) ?? Data("{}".utf8))
    }

    func restoreBackup(isB: Bool, body: Data) -> (Int, Data) {
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let backup = (obj["backup"] as? [String: Any]) ?? [:]
        let includeSecrets = (obj["includeSecrets"] as? Bool) ?? false
        let subCount = (backup["subscriptions"] as? [Any])?.count ?? 0
        var ruleCount = 0
        if let subs = backup["subscriptions"] as? [[String: Any]] {
            for s in subs {
                ruleCount += (s["reminderRules"] as? [Any])?.count ?? 0
            }
        }
        let catCount = (backup["categories"] as? [Any])?.count ?? 0
        let hasCfg = backup["config"] is [String: Any]
        let resp: [String: Any] = [
            "success": true,
            "message": "恢复完成",
            "stats": [
                "subscriptions": subCount,
                "reminderRules": ruleCount,
                "categories": catCount,
                "configRestored": hasCfg,
                "secretsApplied": includeSecrets
            ]
        ]
        return (200, (try? JSONSerialization.data(withJSONObject: resp)) ?? Data(#"{"success":true}"#.utf8))
    }

    func acknowledgeRule(isB: Bool, subID: String, ruleID: String) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let sIdx = current.subscriptions.firstIndex(where: { $0.id == subID }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let oldSub = current.subscriptions[sIdx]
        var rules = oldSub.reminderRules
        guard let rIdx = rules.firstIndex(where: { $0.id == ruleID }) else {
            return (404, Data(#"{"success":false,"message":"规则不存在"}"#.utf8))
        }
        let old = rules[rIdx]
        rules[rIdx] = ReminderRule(
            id: old.id, type: old.type, value: old.value, unit: old.unit,
            matchMode: old.matchMode, repeatInWindow: old.repeatInWindow,
            repeatInterval: old.repeatInterval, repeatUntil: old.repeatUntil,
            isEnabled: old.isEnabled, createdAt: old.createdAt,
            acknowledgedAt: "2026-12-28T05:00:00Z"
        )
        let updated = rebuildSub(oldSub, rules: rules)
        var list = current.subscriptions
        list[sIdx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    func replaceReminders(isB: Bool, subID: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let sIdx = current.subscriptions.firstIndex(where: { $0.id == subID }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        var rules: [ReminderRule] = []
        if let rawRules = obj["rules"],
           let rData = try? JSONSerialization.data(withJSONObject: rawRules),
           let decoded = try? JSONDecoder().decode([ReminderRule].self, from: rData) {
            rules = decoded
        }
        let updated = rebuildSub(current.subscriptions[sIdx], rules: rules)
        var list = current.subscriptions
        list[sIdx] = updated
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        struct Env: Encodable { let success: Bool; let rules: [ReminderRule] }
        return (200, (try? JSONEncoder().encode(Env(success: true, rules: rules))) ?? Data(#"{"success":true,"rules":[]}"#.utf8))
    }

    func applyPresetReminders(isB: Bool, subID: String) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let sIdx = current.subscriptions.firstIndex(where: { $0.id == subID }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let preset: [ReminderRule] = [
            ReminderRule(id: "preset-7d", type: "before_expiry", value: 7, unit: "days", matchMode: "exact", repeatInWindow: "once", isEnabled: true),
            ReminderRule(id: "preset-1d", type: "before_expiry", value: 1, unit: "days", matchMode: "exact", repeatInWindow: "once", isEnabled: true),
            ReminderRule(id: "preset-0d", type: "on_expiry", value: 0, unit: "days", repeatInWindow: "once", isEnabled: true)
        ]
        var list = current.subscriptions
        list[sIdx] = rebuildSub(current.subscriptions[sIdx], rules: preset)
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    func updateReminderRule(isB: Bool, subID: String, ruleID: String, body: Data) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let sIdx = current.subscriptions.firstIndex(where: { $0.id == subID }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let oldSub = current.subscriptions[sIdx]
        var rules = oldSub.reminderRules
        guard let rIdx = rules.firstIndex(where: { $0.id == ruleID }) else {
            return (404, Data(#"{"success":false,"message":"规则不存在"}"#.utf8))
        }
        let obj = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        let old = rules[rIdx]
        let updatedRule = ReminderRule(
            id: old.id,
            type: (obj["type"] as? String) ?? old.type,
            value: (obj["value"] as? Int) ?? old.value,
            unit: (obj["unit"] as? String) ?? old.unit,
            matchMode: (obj["matchMode"] as? String) ?? old.matchMode,
            repeatInWindow: (obj["repeatInWindow"] as? String) ?? old.repeatInWindow,
            repeatInterval: (obj["repeatInterval"] as? Int) ?? old.repeatInterval,
            repeatUntil: (obj["repeatUntil"] as? String) ?? old.repeatUntil,
            isEnabled: (obj["isEnabled"] as? Bool) ?? old.isEnabled,
            createdAt: old.createdAt,
            acknowledgedAt: old.acknowledgedAt
        )
        rules[rIdx] = updatedRule
        var list = current.subscriptions
        list[sIdx] = rebuildSub(oldSub, rules: rules)
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        struct Env: Encodable { let success: Bool; let rule: ReminderRule }
        return (200, (try? JSONEncoder().encode(Env(success: true, rule: updatedRule))) ?? Data(#"{"success":true}"#.utf8))
    }

    func deleteReminderRule(isB: Bool, subID: String, ruleID: String) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        var current = get(isB)
        guard let sIdx = current.subscriptions.firstIndex(where: { $0.id == subID }) else {
            return (404, Data(#"{"success":false,"message":"订阅不存在"}"#.utf8))
        }
        let oldSub = current.subscriptions[sIdx]
        let rules = oldSub.reminderRules.filter { $0.id != ruleID }
        var list = current.subscriptions
        list[sIdx] = rebuildSub(oldSub, rules: rules)
        set(isB, BootstrapData(version: current.version, serverTime: current.serverTime, timezone: current.timezone, config: current.config, categories: current.categories, subscriptions: list))
        return (200, Data(#"{"success":true}"#.utf8))
    }

    private func rebuildSub(_ old: Subscription, rules: [ReminderRule]) -> Subscription {
        Subscription(
            id: old.id, name: old.name, subscriptionMode: old.subscriptionMode, customType: old.customType,
            category: old.category, startDate: old.startDate, expiryDate: old.expiryDate,
            periodValue: old.periodValue, periodUnit: old.periodUnit, endOfMonth: old.endOfMonth,
            notes: old.notes, amount: old.amount, currency: old.currency, lastPaymentDate: old.lastPaymentDate,
            paymentHistory: old.paymentHistory, isActive: old.isActive, autoRenew: old.autoRenew,
            useLunar: old.useLunar, reminderRules: rules
        )
    }

    func dashboardStats(isB: Bool) -> (Int, Data) {
        lock.lock()
        defer { lock.unlock() }
        if isB {
            return (200, Data(Self.dashboardBJSON.utf8))
        }
        let current = get(false)
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z") ?? Date()
        let tz = current.timezone
        let activeSubs = current.subscriptions.filter(\.isActive)
        let due7 = activeSubs.compactMap { sub -> [String: Any]? in
            guard let exp = sub.parsedExpiryDate else { return nil }
            let days = CalendarDay.daysBetween(from: fixedNow, to: exp, timezone: tz)
            guard (0...7).contains(days) else { return nil }
            return [
                "subscriptionId": sub.id,
                "name": sub.name,
                "renewalDate": sub.expiryDate,
                "daysUntilRenewal": days,
                "amount": sub.amount ?? 0,
                "priceState": sub.amount == nil ? "unpriced" : (sub.amount == 0 ? "zero" : "priced"),
                "currency": sub.currency,
                "customType": sub.customType
            ]
        }
        let allRecentPayments: [[String: Any]] = current.subscriptions.flatMap { sub in
            sub.paymentHistory.map { p in
                [
                    "paymentId": p.id,
                    "subscriptionId": sub.id,
                    "name": sub.name,
                    "paymentDate": p.date,
                    "amount": p.amount,
                    "currency": p.currency,
                    "note": p.note
                ]
            }
        }
        let extraRenewAmount = current.subscriptions
            .flatMap(\.paymentHistory)
            .filter { $0.id.hasPrefix("pay-renew-") }
            .reduce(0.0) { $0 + $1.amount }
        let monthly = 627.0 + extraRenewAmount + 21.0
        let monthlyExpense: [String: Any] = ["amount": monthly, "trend": 12.5, "trendDirection": "up"]
        let yearlyExpense: [String: Any] = ["amount": 2480.0 + extraRenewAmount, "monthlyAverage": (2480.0 + extraRenewAmount) / 12.0]
        let recurringExpense: [String: Any] = ["monthly": 268.5, "yearly": 3222.0, "pricedCount": activeSubs.count]
        let exchangeRatesMeta: [String: Any] = ["source": "remote", "provider": "ECB", "date": "2026-12-28"]
        let activeSubscriptions: [String: Any] = ["active": activeSubs.count, "total": current.subscriptions.count, "expiringSoon": due7.count]
        let expenseByCategory: [[String: Any]] = [
            ["category": "云服务", "amount": 112.0, "percentage": 42],
            ["category": "流媒体", "amount": 78.0, "percentage": 29],
            ["category": "AI 工具", "amount": 52.5, "percentage": 20],
            ["category": "域名", "amount": 26.0, "percentage": 9]
        ]
        let expenseByType: [[String: Any]] = [
            ["type": "云存储", "amount": 98.0, "percentage": 37],
            ["type": "影音", "amount": 78.0, "percentage": 29],
            ["type": "开发", "amount": 52.5, "percentage": 20],
            ["type": "其他", "amount": 40.0, "percentage": 14]
        ]
        let schedulerStatus: [String: Any] = [
            "status": "ok",
            "lastRunAt": "2026-12-28T05:00:03Z",
            "checkedCount": activeSubs.count,
            "sentCount": 2
        ]
        var data: [String: Any] = [:]
        data["asOf"] = "2026-12-28T05:00:00Z"
        data["monthlyExpense"] = monthlyExpense
        data["yearlyExpense"] = yearlyExpense
        data["recurringExpense"] = recurringExpense
        data["exchangeRatesMeta"] = exchangeRatesMeta
        data["activeSubscriptions"] = activeSubscriptions
        data["recentPayments"] = Array(allRecentPayments.prefix(6))
        data["upcomingRenewals"] = due7
        data["expenseByCategory"] = expenseByCategory
        data["expenseByType"] = expenseByType
        data["schedulerStatus"] = schedulerStatus
        data["timezone"] = tz
        let obj: [String: Any] = ["success": true, "data": data]
        return (200, (try? JSONSerialization.data(withJSONObject: obj)) ?? Data(Self.dashboardAJSON.utf8))
    }

    func notificationLogs(isB: Bool, queryItems: [URLQueryItem]) -> (Int, Data) {
        let statusFilter = queryItems.first(where: { $0.name == "status" })?.value ?? ""
        let cursor = queryItems.first(where: { $0.name == "cursor" })?.value ?? ""
        let prefix = isB ? "B" : "A"

        if statusFilter == "failed" {
            let body = """
            {"logs":[{"key":"\(prefix)-log-fail-1","timestamp":"2026-12-28T03:00:00Z","subId":"sub-3","channel":"webhook","status":"failed","title":"\(prefix) 逾期提醒失败","content":"投递目标 https://api.example.com/hook?token=SUPER_SECRET_123&key=XYZ","error":"HTTP 502 Bad Gateway","raw":"{\\"token\\":\\"SUPER_SECRET_123\\",\\"status\\":502}"}],"cursor":null,"hasMore":false,"truncated":false}
            """
            return (200, Data(body.utf8))
        }

        if cursor == "page2" {
            let body = """
            {"logs":[{"key":"\(prefix)-log-p2-1","timestamp":"2026-12-26T09:00:00Z","subId":"sub-2","channel":"telegram","status":"success","title":"\(prefix) 历史通知（第2页）","content":"Telegram 投递成功 bot123456:ABCDEFGH_SECRET_TOKEN","raw":"OK"}],"cursor":null,"hasMore":false,"truncated":false}
            """
            return (200, Data(body.utf8))
        }

        let body = """
        {"logs":[{"key":"\(prefix)-log-fail-1","timestamp":"2026-12-28T03:00:00Z","subId":"sub-3","channel":"webhook","status":"failed","title":"\(prefix) 逾期提醒失败","content":"投递目标 https://api.example.com/hook?token=SUPER_SECRET_123&key=XYZ","error":"HTTP 502 Bad Gateway","raw":"{\\"token\\":\\"SUPER_SECRET_123\\",\\"status\\":502}"},{"key":"\(prefix)-log-ok-1","timestamp":"2026-12-27T09:00:00Z","subId":"sub-shared-1","channel":"bark","status":"success","title":"\(prefix) 到期提醒已发送","content":"iCloud+ 家庭 将在 3 天后到期","raw":"200 OK"}],"cursor":"page2","hasMore":true,"truncated":false}
        """
        return (200, Data(body.utf8))
    }

    func schedulerLogs(isB: Bool) -> (Int, Data) {
        let tz = isB ? "UTC" : "Asia/Shanghai"
        let body = """
        {"logs":[{"key":"sch-1","startedAt":"2026-12-28T05:00:00Z","finishedAt":"2026-12-28T05:00:03Z","timezone":"\(tz)","currentHour":"13:00","configuredHours":["09:00","13:00"],"inWindow":true,"status":"ok","checkedCount":16,"matchedCount":2,"dedupedCount":0,"sentCount":2,"autoRenewedCount":0},{"key":"sch-2","startedAt":"2026-12-28T04:00:00Z","finishedAt":"2026-12-28T04:00:01Z","timezone":"\(tz)","currentHour":"12:00","configuredHours":["09:00","13:00"],"inWindow":false,"status":"skipped","checkedCount":16,"matchedCount":0,"dedupedCount":0,"sentCount":0,"autoRenewedCount":0,"reason":"不在允许通知时段内"},{"key":"sch-3","startedAt":"2026-12-28T01:00:00Z","finishedAt":"2026-12-28T01:00:04Z","timezone":"\(tz)","currentHour":"09:00","configuredHours":["09:00"],"inWindow":true,"status":"partial","checkedCount":16,"matchedCount":2,"dedupedCount":0,"sentCount":1,"autoRenewedCount":0,"sendResult":{"attempted":2,"successCount":1,"failedCount":1},"reason":"webhook 渠道 502 超时"}]}
        """
        return (200, Data(body.utf8))
    }

    static let dashboardAJSON = """
    {"success":true,"data":{"asOf":"2026-12-31T04:00:00.000Z","monthlyExpense":{"amount":648.0,"trend":12.5,"trendDirection":"up"},"yearlyExpense":{"amount":2480.0,"monthlyAverage":206.67},"recurringExpense":{"monthly":268.5,"yearly":3222.0,"pricedCount":16},"exchangeRatesMeta":{"source":"remote","provider":"ECB","date":"2026-12-31"},"activeSubscriptions":{"active":16,"total":17,"expiringSoon":4},"recentPayments":[{"paymentId":"rp-1","subscriptionId":"sub-shared-1","name":"A-iCloud+ 家庭","paymentDate":"2026-12-31T04:00:00.000Z","amount":21.0,"currency":"CNY","note":"手动续订"}],"upcomingRenewals":[{"subscriptionId":"sub-1","name":"Demo-1","renewalDate":"2026-12-30T16:00:00.000Z","daysUntilRenewal":0,"amount":12.0,"priceState":"priced","currency":"CNY","customType":"demo"},{"subscriptionId":"sub-shared-1","name":"A-iCloud+ 家庭","renewalDate":"2026-12-31T16:00:00.000Z","daysUntilRenewal":1,"amount":21.0,"priceState":"priced","currency":"CNY","customType":"云服务"},{"subscriptionId":"sub-2","name":"A-GitHub Pro","renewalDate":"2027-01-04T16:00:00.000Z","daysUntilRenewal":5,"amount":0.0,"priceState":"unpriced","currency":"USD","customType":"AI 工具"},{"subscriptionId":"sub-4","name":"Demo-4","renewalDate":"2027-01-06T16:00:00.000Z","daysUntilRenewal":7,"amount":0.0,"priceState":"zero","currency":"CNY","customType":"demo"}],"expenseByCategory":[{"category":"云服务","amount":112.0,"percentage":42},{"category":"流媒体","amount":78.0,"percentage":29},{"category":"AI 工具","amount":52.5,"percentage":20},{"category":"域名","amount":26.0,"percentage":9}],"expenseByType":[{"type":"云存储","amount":98.0,"percentage":37},{"type":"影音","amount":78.0,"percentage":29},{"type":"开发","amount":52.5,"percentage":20},{"type":"其他","amount":40.0,"percentage":14}],"schedulerStatus":{"status":"ok","lastRunAt":"2026-12-31T04:00:03Z","checkedCount":16,"sentCount":2},"timezone":"Asia/Shanghai"}}
    """

    static let dashboardBJSON = """
    {"success":true,"data":{"monthlyExpense":{"amount":25.9,"trend":0,"trendDirection":"flat"},"yearlyExpense":{"amount":310.8,"monthlyAverage":25.9},"recurringExpense":{"monthly":25.9,"yearly":310.8,"pricedCount":2},"exchangeRatesMeta":{"source":"cache","provider":"ECB","date":"2026-12-28"},"activeSubscriptions":{"active":2,"total":2,"expiringSoon":0},"recentPayments":[],"upcomingRenewals":[],"expenseByCategory":[{"category":"主机","amount":9.9,"percentage":38},{"category":"办公","amount":16.0,"percentage":62}],"expenseByType":[{"type":"VPS","amount":9.9,"percentage":38},{"type":"SaaS","amount":16.0,"percentage":62}],"schedulerStatus":{"status":"ok","lastRunAt":"2026-12-28T05:00:01Z","checkedCount":2,"sentCount":0},"timezone":"UTC"}}
    """

    private func wrapSubscriptionResponse(_ sub: Subscription) -> (Int, Data) {
        struct Env: Encodable { let success: Bool; let subscription: Subscription }
        let data = (try? JSONEncoder().encode(Env(success: true, subscription: sub))) ?? Data()
        return (200, data)
    }

    static let bootstrapAJSON = """
    {"success":true,"data":{"version":"3.2.0","serverTime":"2026-12-28T05:00:00Z","timezone":"Asia/Shanghai","config":{"ADMIN_USERNAME":"demo","TIMEZONE":"Asia/Shanghai","SHOW_LUNAR":true,"IS_DEFAULT_PASSWORD":true,"ENABLED_NOTIFIERS":["bark"],"BARK_SERVER":"https://api.day.app","BARK_DEVICE_KEY_CONFIGURED":true,"BARK_DEEPLINK_ENABLED":true,"MCP_ENABLED":true,"MCP_API_TOKEN_CONFIGURED":true,"NOTIFICATION_HOURS":["09:00","18:00"],"PAYMENT_HISTORY_LIMIT":100},"categories":["云服务","流媒体","AI 工具","域名"],"subscriptions":[\
    {"id":"sub-shared-1","name":"A-iCloud+ 家庭","subscriptionMode":"cycle","customType":"云存储","category":"云服务","startDate":"2025-01-01","expiryDate":"2026-12-30T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"家庭共享 200GB","amount":21.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","matchMode":"range","repeatInWindow":"once","repeatUntil":"renewed","isEnabled":true}],"paymentHistory":[{"id":"p1","date":"2026-11-30","amount":21.0,"currency":"CNY","type":"renew","note":"自动扣费"}]},\
    {"id":"sub-2","name":"A-GitHub Pro","subscriptionMode":"cycle","customType":"开发","category":"AI 工具","expiryDate":"2027-01-02T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"代码托管","amount":4.0,"currency":"USD","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]},\
    {"id":"sub-3","name":"A-宽带年费","subscriptionMode":"cycle","customType":"家庭","category":"云服务","expiryDate":"2026-12-25T00:00:00Z","periodValue":1,"periodUnit":"year","notes":"已逾期演示项","amount":599.0,"currency":"CNY","isActive":true,"autoRenew":false,"useLunar":false,"reminderRules":[{"id":"r-overdue-1","type":"after_expiry","value":1,"unit":"days","repeatInterval":24,"repeatUntil":"acknowledged","isEnabled":true}],"paymentHistory":[]},\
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

        if path == "/api/dashboard/stats" {
            let (st, data) = FixtureBackendStore.shared.dashboardStats(isB: isB)
            sendData(url: url, status: st, data: data)
            return
        }

        if path == "/api/notification-logs" {
            let qItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let (st, data) = FixtureBackendStore.shared.notificationLogs(isB: isB, queryItems: qItems)
            sendData(url: url, status: st, data: data)
            return
        }

        if path == "/api/scheduler-logs" {
            let (st, data) = FixtureBackendStore.shared.schedulerLogs(isB: isB)
            sendData(url: url, status: st, data: data)
            return
        }

        if path == "/api/config" {
            if method == "GET" {
                let (st, data) = FixtureBackendStore.shared.getConfig(isB: isB)
                sendData(url: url, status: st, data: data)
                return
            }
            if method == "POST" {
                let (st, data) = FixtureBackendStore.shared.saveConfig(isB: isB, body: bodyData)
                sendData(url: url, status: st, data: data)
                return
            }
        }

        if path == "/api/version" {
            sendData(url: url, status: 200, data: Data(#"{"success":true,"version":"3.2.0"}"#.utf8))
            return
        }

        if path == "/api/test-notification" && method == "POST" {
            let obj = (try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]) ?? [:]
            if obj["CLEAR_SECRET_FIELDS"] != nil {
                sendData(url: url, status: 400, data: Data(#"{"success":false,"message":"测试接口不允许携带 CLEAR_SECRET_FIELDS"}"#.utf8))
                return
            }
            let type = (obj["type"] as? String)?.lowercased() ?? ""
            if type == "webhook" {
                let draftURL = (obj["WEBHOOK_URL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if draftURL.isEmpty || draftURL.contains("fail") {
                    sendData(url: url, status: 400, data: Data(#"{"success":false,"message":"Webhook 地址未配置或不可达，未写入配置"}"#.utf8))
                    return
                }
            }
            sendData(url: url, status: 200, data: Data(#"{"success":true,"message":"测试通知发送成功（模拟）"}"#.utf8))
            return
        }

        if path == "/api/backup" && method == "GET" {
            let qItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let includeSecrets = qItems.first(where: { $0.name == "includeSecrets" })?.value == "1"
            let (st, data) = FixtureBackendStore.shared.exportBackupJSON(isB: isB, includeSecrets: includeSecrets)
            sendData(url: url, status: st, data: data)
            return
        }

        if path == "/api/restore" && method == "POST" {
            let (st, data) = FixtureBackendStore.shared.restoreBackup(isB: isB, body: bodyData)
            sendData(url: url, status: st, data: data)
            return
        }

        if host == "api.fixture.invalid" && path == "/releases/latest" {
            let json = """
            {"tag_name":"v1.2.0","name":"SubsTracker v1.2.0","body":"iOS 原生体验优化与缺陷修复","html_url":"https://github.com/Squarelan/SubsTracker-App/releases/tag/v1.2.0","published_at":"2026-12-28T00:00:00Z","assets":[{"name":"SubsTracker-arm64-v8a.apk","browser_download_url":"https://github.com/Squarelan/SubsTracker-App/releases/download/v1.2.0/SubsTracker-arm64-v8a.apk","size":22000000},{"name":"SubsTracker-iOS-unsigned.ipa","browser_download_url":"https://github.com/Squarelan/SubsTracker-App/releases/download/v1.2.0/SubsTracker-iOS-unsigned.ipa","size":14500000},{"name":"SHA256SUMS.txt","browser_download_url":"https://github.com/Squarelan/SubsTracker-App/releases/download/v1.2.0/SHA256SUMS.txt","size":512}]}
            """
            sendData(url: url, status: 200, data: Data(json.utf8))
            return
        }

        if path == "/api/categories" && method == "POST" {
            let (st, data) = FixtureBackendStore.shared.createCategory(isB: isB, body: bodyData)
            sendData(url: url, status: st, data: data)
            return
        }

        if path == "/api/subscription-history" && method == "GET" {
            let qItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let state = qItems.first(where: { $0.name == "state" })?.value ?? "archived"
            let q = qItems.first(where: { $0.name == "q" })?.value
            let (st, data) = FixtureBackendStore.shared.listHistory(isB: isB, state: state, query: q)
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
                    if method == "GET" {
                        sendData(url: url, status: 200, data: FixtureBackendStore.shared.getReminders(isB: isB, id: id))
                        return
                    }
                    if method == "POST" {
                        let (st, data) = FixtureBackendStore.shared.applyPresetReminders(isB: isB, subID: id)
                        sendData(url: url, status: st, data: data)
                        return
                    }
                    if method == "PUT" {
                        let (st, data) = FixtureBackendStore.shared.replaceReminders(isB: isB, subID: id, body: bodyData)
                        sendData(url: url, status: st, data: data)
                        return
                    }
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
                case "restore":
                    let (st, data) = FixtureBackendStore.shared.restoreHistory(isB: isB, id: id, body: bodyData)
                    sendData(url: url, status: st, data: data)
                    return
                case "icon":
                    if method == "PUT" {
                        let (st, data) = FixtureBackendStore.shared.putIcon(isB: isB, id: id, body: bodyData)
                        sendData(url: url, status: st, data: data)
                        return
                    }
                    sendData(url: url, status: 404, data: Data(#"{"success":false,"message":"not found"}"#.utf8))
                    return
                case "test-notify":
                    sendData(url: url, status: 200, data: Data(#"{"success":true,"message":"测试通知已发送"}"#.utf8))
                    return
                default:
                    break
                }
            } else if parts.count == 3 && parts[1] == "acknowledge" {
                let subID = parts[0]
                let ruleID = parts[2]
                let (st, data) = FixtureBackendStore.shared.acknowledgeRule(isB: isB, subID: subID, ruleID: ruleID)
                sendData(url: url, status: st, data: data)
                return
            } else if parts.count == 3 && parts[1] == "reminders" {
                let subID = parts[0]
                let ruleID = parts[2]
                if method == "PUT" {
                    let (st, data) = FixtureBackendStore.shared.updateReminderRule(isB: isB, subID: subID, ruleID: ruleID, body: bodyData)
                    sendData(url: url, status: st, data: data)
                    return
                }
                if method == "DELETE" {
                    let (st, data) = FixtureBackendStore.shared.deleteReminderRule(isB: isB, subID: subID, ruleID: ruleID)
                    sendData(url: url, status: st, data: data)
                    return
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
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self, let client = self.client else { return }
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: data)
            client.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
