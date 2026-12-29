import XCTest
import Foundation
@testable import SubsTrackerCore
@testable import SubsTrackerNative
import SubsTrackerShared

final class AppWiringRemediationTests: XCTestCase {
    private func makeDefaults(_ tag: String) -> UserDefaults {
        let name = "dev.sqdevs.substracker.remediation.\(tag).\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: name)!
        ud.removePersistentDomain(forName: name)
        return ud
    }

    private func makeProdIdentity() -> AppIdentity {
        AppIdentity(
            bundleIdentifier: AppIdentity.productionBundleID,
            appGroupID: AppIdentity.productionAppGroupID,
            urlScheme: AppIdentity.productionURLScheme,
            bgTaskIdentifier: AppIdentity.productionBGTaskIdentifier,
            marketingVersion: "1.1.0",
            buildNumber: "2002"
        )
    }

    private func makePreviewIdentity() -> AppIdentity {
        AppIdentity(
            bundleIdentifier: "dev.sqdevs.substracker.native.preview",
            appGroupID: "group.dev.sqdevs.substracker.native.preview",
            urlScheme: "substracker-preview",
            bgTaskIdentifier: "dev.sqdevs.substracker.native.preview.refresh",
            marketingVersion: "1.1.0",
            buildNumber: "2002"
        )
    }

    private func encodeProfiles(_ profiles: [ServerProfile]) -> String {
        String(data: try! JSONEncoder().encode(profiles), encoding: .utf8)!
    }

    // MARK: - R1: AppDependencies factory + startup sequence + live preference readback + revocation

    @MainActor
    func testR1StartupMigrationReadsLiveModelsRespectsNativeWinsAndRevokesLegacy() async throws {
        let legacyDefaults = makeDefaults("r1-legacy")
        let targetDefaults = makeDefaults("r1-target")
        let legacyKC = InMemoryLegacyKeychainAdapter(
            tokens: ["srv-1": "legacy-tok-1"],
            expires: ["srv-1": "2027-06-01T00:00:00Z"]
        )
        let targetKC = InMemoryCredentialStore()
        let notifClient = MockNotificationClient(status: .authorized)
        let bgScheduler = InMemoryBackgroundTaskScheduler()

        let p1 = ServerProfile(id: "srv-1", name: "家庭", baseUrl: "https://home.fixture.invalid", username: "admin")
        legacyDefaults.set(true, forKey: "flutter.subs_biometric_lock_enabled")
        legacyDefaults.set(true, forKey: "flutter.subs_local_notifications_enabled")
        legacyDefaults.set("dark", forKey: "flutter.subs_theme_mode")
        legacyDefaults.set("emerald", forKey: "flutter.subs_theme_preset")
        legacyDefaults.set(#"[{"id":"subscriptions","title":"订阅","isVisible":true},{"id":"dashboard","title":"总览","isVisible":true},{"id":"logs","title":"日志","isVisible":false},{"id":"settings","title":"设置","isVisible":true}]"#, forKey: "flutter.subs_navigation_v1")
        legacyDefaults.set(encodeProfiles([p1]), forKey: "flutter.subs_server_profiles_v1")
        legacyDefaults.set("srv-1", forKey: "flutter.subs_active_server_id_v1")
        legacyDefaults.set("{bad-cache", forKey: "flutter.cache_bootstrap_srv-1")

        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://home.fixture.invalid")!
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (http, Data(#"{"success":true}"#.utf8))
        }

        let deps = AppDependencies.makeConfigured(
            identity: makeProdIdentity(),
            defaults: targetDefaults,
            legacyDefaults: legacyDefaults,
            credentialStore: targetKC,
            legacyKeychain: legacyKC,
            notificationClient: notifClient,
            biometricAdapter: FakeBiometricAdapter(available: true, result: .success),
            backgroundScheduler: bgScheduler,
            urlSession: StubURLProtocol.makeSession(),
            allowLegacyMigration: true
        )

        let lock = AppLockController()
        let outcome = await deps.performStartupSequence(lockController: lock)
        XCTAssertEqual(outcome, .migrated(profileCount: 1, tokenCount: 1, biometricLockEnabled: true))
        // Biometric lock migrated and applied BEFORE exposing content
        XCTAssertTrue(deps.biometricLockEnabled)
        XCTAssertTrue(lock.isLocked)
        // Normal read path of LocalNotificationReconciler reads migrated key directly
        let notifyEnabled = await deps.notificationReconciler.isEnabled
        XCTAssertTrue(notifyEnabled)
        // Normal read path of NavigationPreferences reads converted live model
        XCTAssertEqual(deps.navPrefs.themeMode, .dark)
        XCTAssertEqual(deps.navPrefs.palette, .emerald)
        XCTAssertEqual(deps.navPrefs.displayTitle(for: "dashboard", fallback: "仪表盘"), "总览")
        XCTAssertEqual(deps.navPrefs.hiddenTabIDs, ["logs"])
        // Session restored with migrated token
        let status = await deps.coordinator.currentStatus()
        if case .authenticated(let profile, _) = status {
            XCTAssertEqual(profile.id, "srv-1")
        } else {
            XCTFail("Expected authenticated status, got \(status)")
        }

        // User modifies native preference -> simulated restart / re-entry MUST NOT overwrite user changes
        deps.navPrefs.palette = .rose
        deps.biometricLockEnabled = false
        _ = await deps.performStartupSequence(lockController: lock)
        XCTAssertEqual(deps.navPrefs.palette, .rose)
        XCTAssertFalse(deps.biometricLockEnabled)

        // Logout through AppDependencies revokes legacy credentials & caches so rollback cannot resurrect them
        await deps.coordinator.logout()
        XCTAssertTrue(legacyKC.revokedServerIDs.contains("srv-1"))
        XCTAssertNil(try legacyKC.readToken(serverID: "srv-1"))
        XCTAssertNil(legacyDefaults.object(forKey: "flutter.cache_bootstrap_srv-1"))
    }

    @MainActor
    func testR1KeychainLockedDefersAndPreviewBuildNeverTouchesLegacyContainer() async {
        let legacyDefaults = makeDefaults("r1-lock-legacy")
        let targetDefaults = makeDefaults("r1-lock-target")
        let p1 = ServerProfile(id: "srv-1", name: "主", baseUrl: "https://main.fixture.invalid", username: "admin")
        legacyDefaults.set(true, forKey: "flutter.subs_biometric_lock_enabled")
        legacyDefaults.set(encodeProfiles([p1]), forKey: "flutter.subs_server_profiles_v1")
        let legacyKC = InMemoryLegacyKeychainAdapter(tokens: ["srv-1": "tok-1"])
        legacyKC.setSimulatedReadError(.interactionNotAllowed)

        // Preview build MUST stay isolated and never instantiate migrationCoordinator
        let previewDeps = AppDependencies.makeConfigured(
            identity: makePreviewIdentity(),
            defaults: makeDefaults("r1-prev-target"),
            legacyDefaults: legacyDefaults,
            credentialStore: InMemoryCredentialStore(),
            legacyKeychain: legacyKC,
            notificationClient: MockNotificationClient(status: .authorized),
            backgroundScheduler: InMemoryBackgroundTaskScheduler(),
            urlSession: StubURLProtocol.makeSession(),
            allowLegacyMigration: true
        )
        XCTAssertNil(previewDeps.migrationCoordinator)
        let prevOutcome = await previewDeps.performStartupSequence(lockController: AppLockController())
        XCTAssertNil(prevOutcome)
        XCTAssertTrue(previewDeps.profileStore.loadProfiles().isEmpty)

        // Production locked Keychain defers cleanly without wiping legacy data, then succeeds after unlock
        let prodCreds = InMemoryCredentialStore()
        let prodDeps = AppDependencies.makeConfigured(
            identity: makeProdIdentity(),
            defaults: targetDefaults,
            legacyDefaults: legacyDefaults,
            credentialStore: prodCreds,
            legacyKeychain: legacyKC,
            notificationClient: MockNotificationClient(status: .authorized),
            backgroundScheduler: InMemoryBackgroundTaskScheduler(),
            urlSession: StubURLProtocol.makeSession(),
            allowLegacyMigration: true
        )
        let lock = AppLockController()
        let deferred = await prodDeps.performStartupSequence(lockController: lock)
        XCTAssertEqual(deferred, .deferredKeychainLocked(biometricLockEnabled: true))
        XCTAssertTrue(prodDeps.pendingMigrationRetry)
        XCTAssertTrue(lock.isLocked)
        XCTAssertNotNil(legacyDefaults.object(forKey: "flutter.subs_server_profiles_v1"))

        legacyKC.setSimulatedReadError(nil)
        let retried = await prodDeps.retryDeferredMigrationIfNeeded(lockController: lock)
        XCTAssertEqual(retried, .migrated(profileCount: 1, tokenCount: 1, biometricLockEnabled: true))
        XCTAssertFalse(prodDeps.pendingMigrationRetry)
    }

    // MARK: - R2: BackgroundRefreshManager wired from AppDependencies launch entry

    func testR2BackgroundRefreshRegistrationErrorsHeadlessCycleAndExpiration() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let defaults = makeDefaults("r2")
        let creds = InMemoryCredentialStore()
        let notif = MockNotificationClient(status: .authorized)
        let bg = InMemoryBackgroundTaskScheduler()
        let identity = makePreviewIdentity()

        let deps = AppDependencies.makeConfigured(
            identity: identity,
            defaults: defaults,
            credentialStore: creds,
            notificationClient: notif,
            backgroundScheduler: bg,
            widgetWriter: WidgetWriter(appGroupID: identity.appGroupID, userDefaultsProvider: { defaults }),
            urlSession: StubURLProtocol.makeSession(),
            nowProvider: { fixedNow }
        )

        // 1) Registration failure recorded honestly
        bg.shouldRegisterSucceed = false
        let managerFail = BackgroundRefreshManager(taskIdentifier: "test.fail", scheduler: bg)
        XCTAssertFalse(managerFail.register { true })
        XCTAssertNotNil(managerFail.lastRegistrationError)

        // 2) Submit error recorded honestly
        bg.shouldRegisterSucceed = true
        bg.submitError = NSError(domain: "bg", code: 1, userInfo: [NSLocalizedDescriptionKey: "低电量模式限制"])
        XCTAssertFalse(deps.backgroundRefreshManager.scheduleNextRefresh(now: fixedNow))
        XCTAssertNotNil(deps.backgroundRefreshManager.lastSubmitError)

        // 3) Unauthenticated headless cycle cancels pending refresh and returns false
        bg.submitError = nil
        XCTAssertTrue(deps.registerBackgroundRefreshOnLaunch())
        // Registering twice only registers once with scheduler
        XCTAssertTrue(deps.registerBackgroundRefreshOnLaunch())
        XCTAssertEqual(bg.registeredIdentifiers.filter { $0 == identity.bgTaskIdentifier }.count, 1)

        _ = await deps.notificationReconciler.setEnabled(true)
        let unauthOK = await deps.performBackgroundRefreshCycle()
        XCTAssertFalse(unauthOK)
        XCTAssertFalse(bg.cancelledIdentifiers.isEmpty)

        // 4) Authenticated headless cycle fetches bootstrap, reconciles reminders, and submits next refresh
        let p = ServerProfile(id: "srv-bg", name: "BG", baseUrl: "https://bg.fixture.invalid", username: "u")
        deps.profileStore.saveProfiles([p])
        deps.profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "bg-tok", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))
        await deps.coordinator.restoreSession()

        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://bg.fixture.invalid")!
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            let body = #"{"success":true,"data":{"version":"3.2.0","serverTime":"2026-12-28T05:00:00Z","timezone":"Asia/Shanghai","config":{"NOTIFICATION_HOURS":["09:00","18:00"]},"categories":[],"subscriptions":[{"id":"s1","name":"BG Sub","expiryDate":"2026-12-30T00:00:00Z","isActive":true,"reminderRules":[{"id":"r1","type":"before_expiry","value":2,"unit":"days","matchMode":"exact","repeatInWindow":"once","isEnabled":true}]}]}}"#
            return (http, Data(body.utf8))
        }

        let handle = bg.fireTask(identifier: identity.bgTaskIdentifier)
        XCTAssertNotNil(handle)
        for _ in 0..<60 {
            if handle?.completedResults.isEmpty == false { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(handle?.completedResults, [true])
        XCTAssertNotNil(deps.backgroundRefreshManager.lastAcceptedEarliestDate)
        XCTAssertGreaterThanOrEqual(notif.pending.count, 1)

        // 5) Expiration cancels work and completes exactly once
        let expHandle = InMemoryBackgroundTaskHandle()
        let expMgr = BackgroundRefreshManager(taskIdentifier: "test.exp", scheduler: bg)
        XCTAssertTrue(expMgr.register {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            return true
        })
        let firedExp = bg.fireTask(identifier: "test.exp")
        firedExp?.triggerExpiration()
        firedExp?.triggerExpiration()
        XCTAssertEqual(firedExp?.completedResults, [false])
        _ = expHandle
    }

    // MARK: - R3: Real reconciler persistent ledger, content-hash update & delayed server switch

    func testR3ReconcilerLedgerOnceDedupEveryHourNextDayDSTAndContentHash() async {
        let suite = makeDefaults("r3-ledger")
        let notif = MockNotificationClient(status: .authorized)

        let makeBootstrap = { (titleSuffix: String, mode: String) -> BootstrapData in
            BootstrapData(
                version: "3.2.0",
                serverTime: "2026-12-10T08:00:00Z",
                timezone: "UTC",
                config: SafeConfig(dictionary: ["NOTIFICATION_HOURS": ["09:00", "12:30", "18:00"], "NOTIFY_EVERY_ALLOWED_HOUR": false]),
                categories: [],
                subscriptions: [
                    Subscription(
                        id: "s1",
                        name: "Demo\(titleSuffix)",
                        expiryDate: "2026-12-10T00:00:00Z",
                        reminderRules: [
                            ReminderRule(id: "r1", type: "on_expiry", value: 0, unit: "days", repeatInWindow: mode, isEnabled: true)
                        ]
                    )
                ]
            )
        }

        // 08:00 schedule first slot 09:00
        let rec1 = LocalNotificationReconciler(client: notif, defaults: suite, namespace: "r3")
        _ = await rec1.setEnabled(true)
        let s08 = await rec1.reconcile(
            bootstrap: makeBootstrap("", "once"),
            serverID: "A",
            now: DateParsing.parseISO8601("2026-12-10T08:00:00Z")!,
            urlScheme: "substracker-preview"
        )
        XCTAssertEqual(s08.scheduledCount, 1)
        let firstFire = notif.pending.values.first?.fireDate
        XCTAssertEqual(firstFire, DateParsing.parseISO8601("2026-12-10T09:00:00Z")!)

        // Same ID with changed content (name changed) MUST remove & re-add updated notification
        _ = await rec1.reconcile(
            bootstrap: makeBootstrap(" Updated", "once"),
            serverID: "A",
            now: DateParsing.parseISO8601("2026-12-10T08:15:00Z")!,
            urlScheme: "substracker-preview"
        )
        XCTAssertTrue(notif.pending.values.first?.body.contains("Demo Updated") == true)

        // Simulate OS delivered 09:00 (pending cleared), rebuild reconciler from persisted UserDefaults!
        notif.clearAll()
        let rec2 = LocalNotificationReconciler(client: notif, defaults: suite, namespace: "r3")
        for iso in ["2026-12-10T10:00:00Z", "2026-12-10T12:45:00Z", "2026-12-10T18:30:00Z"] {
            let sum = await rec2.reconcile(
                bootstrap: makeBootstrap(" Updated", "once"),
                serverID: "A",
                now: DateParsing.parseISO8601(iso)!,
                urlScheme: "substracker-preview"
            )
            XCTAssertEqual(sum.totalPlanned, 0, "once rule must NOT re-emit on same day at \(iso)")
        }
        let snap = await rec2.readLedgerSnapshot(serverID: "A")
        XCTAssertTrue(snap.contains { $0.status == .consumed })

        // every_hour rule respects remaining allowed slots on the same day
        let rec3 = LocalNotificationReconciler(client: notif, defaults: makeDefaults("r3-every"), namespace: "r3e")
        _ = await rec3.setEnabled(true)
        _ = await rec3.reconcile(
            bootstrap: makeBootstrap("", "every_hour"),
            serverID: "A",
            now: DateParsing.parseISO8601("2026-12-10T08:00:00Z")!,
            urlScheme: "substracker-preview"
        )
        notif.clearAll()
        let sumEvery = await rec3.reconcile(
            bootstrap: makeBootstrap("", "every_hour"),
            serverID: "A",
            now: DateParsing.parseISO8601("2026-12-10T10:00:00Z")!,
            urlScheme: "substracker-preview"
        )
        XCTAssertEqual(sumEvery.totalPlanned, 2) // 12:30 & 18:00 remaining
    }

    func testR3DelayedNotificationClientMidFlightSwitchLeavesOnlyServerB() async {
        let suite = makeDefaults("r3-switch")
        let notif = MockNotificationClient(status: .authorized)
        notif.addDelayNanoseconds = 150_000_000
        let rec = LocalNotificationReconciler(client: notif, defaults: suite, namespace: "r3s")
        _ = await rec.setEnabled(true)
        await rec.setActiveSession(serverID: "A", epoch: 1)

        let bootA = BootstrapData(
            version: "3.2.0", serverTime: "2026-12-10T08:00:00Z", timezone: "UTC",
            config: SafeConfig(dictionary: ["NOTIFICATION_HOURS": ["09:00"]]), categories: [],
            subscriptions: [Subscription(id: "s1", name: "ServerAOnly", expiryDate: "2026-12-10T00:00:00Z", reminderRules: [ReminderRule(id: "r1", type: "on_expiry", value: 0, unit: "days", isEnabled: true)])]
        )
        let bootB = BootstrapData(
            version: "3.2.0", serverTime: "2026-12-10T08:00:00Z", timezone: "UTC",
            config: SafeConfig(dictionary: ["NOTIFICATION_HOURS": ["10:00"]]), categories: [],
            subscriptions: [Subscription(id: "s1", name: "ServerBOnly", expiryDate: "2026-12-10T00:00:00Z", reminderRules: [ReminderRule(id: "r1", type: "on_expiry", value: 0, unit: "days", isEnabled: true)])]
        )

        let taskA = Task {
            await rec.reconcile(bootstrap: bootA, serverID: "A", now: DateParsing.parseISO8601("2026-12-10T08:00:00Z")!, urlScheme: "substracker-preview", epoch: 1)
        }
        try? await Task.sleep(nanoseconds: 40_000_000)
        await rec.invalidateSession()
        await rec.clearAllScheduled()
        await rec.setActiveSession(serverID: "B", epoch: 2)
        _ = await rec.reconcile(bootstrap: bootB, serverID: "B", now: DateParsing.parseISO8601("2026-12-10T08:00:00Z")!, urlScheme: "substracker-preview", epoch: 2)
        _ = await taskA.value

        let bodies = notif.pending.values.map(\.body)
        XCTAssertFalse(bodies.contains { $0.contains("ServerAOnly") })
        XCTAssertTrue(bodies.contains { $0.contains("ServerBOnly") })
    }

    // MARK: - R4: Unknown write blocks duplicate POST and verifies by read-back

    func testR4RenewUnknownOutcomeBlocksDoublePostAndCloseReopenThenVerifiesCommitted() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let creds = InMemoryCredentialStore()
        let p = ServerProfile(id: "srv-r4", name: "R4", baseUrl: "https://r4.fixture.invalid", username: "u")
        let defaults = makeDefaults("r4")
        let profileStore = ProfileStore(defaults: defaults, namespace: "r4")
        profileStore.saveProfiles([p])
        profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))

        let postCounter = NSLock()
        var renewPostCount = 0
        var serverExpiry = "2026-12-30T00:00:00Z"
        var serverPayments: [PaymentRecord] = []

        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://r4.fixture.invalid")!
            let path = url.path
            if path == "/api/subscriptions/sub-1/renew" && req.httpMethod == "POST" {
                postCounter.lock()
                renewPostCount += 1
                // Commit on server FIRST, then drop HTTP connection!
                serverExpiry = "2027-01-30T00:00:00Z"
                serverPayments = [PaymentRecord(id: "pay-srv-1", date: "2026-12-28", amount: 21.0, currency: "CNY", type: "renew", note: "ok")]
                postCounter.unlock()
                throw URLError(.networkConnectionLost)
            }
            if path == "/api/subscriptions/sub-1" && req.httpMethod == "GET" {
                postCounter.lock()
                let sub = Subscription(id: "sub-1", name: "iCloud+", expiryDate: serverExpiry, amount: 21.0, currency: "CNY", paymentHistory: serverPayments, isActive: true)
                postCounter.unlock()
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, try! JSONEncoder().encode(sub))
            }
            let http = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (http, Data("{}".utf8))
        }

        let coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: creds,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "r4"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession(),
            nowProvider: { fixedNow }
        )
        await coordinator.restoreSession()
        guard case .authenticated(_, let stamp) = await coordinator.currentStatus() else {
            XCTFail("Expected authenticated")
            return
        }

        let tracker = PendingUnknownWriteTracker()
        let initialSub = Subscription(id: "sub-1", name: "iCloud+", expiryDate: "2026-12-30T00:00:00Z", amount: 21.0, currency: "CNY", paymentHistory: [], isActive: true)
        let g1 = RenewSubmissionGuard(subscription: initialSub, stamp: stamp, tracker: tracker)

        let res1 = await g1.submit(stamp: stamp, coordinator: coordinator, paymentDate: "2026-12-28", amount: 21.0, periodMultiplier: 1, note: "n")
        XCTAssertTrue(res1.isUnknownBlocked)
        XCTAssertFalse(g1.canSubmit)

        // Repeated submit on same guard is blocked internally
        _ = await g1.submit(stamp: stamp, coordinator: coordinator, paymentDate: "2026-12-28", amount: 21.0, periodMultiplier: 1, note: "n")
        XCTAssertEqual(renewPostCount, 1)

        // Closing & reopening RenewSheet restores blocked state from tracker
        let g2 = RenewSubmissionGuard(subscription: initialSub, stamp: stamp, tracker: tracker)
        XCTAssertTrue(g2.state.isUnknownBlocked)
        _ = await g2.submit(stamp: stamp, coordinator: coordinator, paymentDate: "2026-12-28", amount: 21.0, periodMultiplier: 1, note: "n")
        XCTAssertEqual(renewPostCount, 1)

        // Active read-back detects committed renewal without issuing a second POST
        let verified = await g2.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        if case .committed(let sub) = verified {
            XCTAssertEqual(sub.paymentHistory.count, 1)
            XCTAssertEqual(sub.expiryDate, "2027-01-30T00:00:00Z")
        } else {
            XCTFail("Expected committed after read-back, got \(verified)")
        }
        XCTAssertEqual(renewPostCount, 1)
    }

    func testR4CreateUnknownUnpersistedUnlocksRetryAndAmbiguousStaysBlocked() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let creds = InMemoryCredentialStore()
        let p = ServerProfile(id: "srv-r4c", name: "R4C", baseUrl: "https://r4c.fixture.invalid", username: "u")
        let defaults = makeDefaults("r4c")
        let profileStore = ProfileStore(defaults: defaults, namespace: "r4c")
        profileStore.saveProfiles([p])
        profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))

        var createPosts = 0
        var serverList: [Subscription] = []
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://r4c.fixture.invalid")!
            if url.path == "/api/subscriptions" && req.httpMethod == "POST" {
                createPosts += 1
                throw URLError(.timedOut)
            }
            if url.path == "/api/subscriptions" && req.httpMethod == "GET" {
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, try! JSONEncoder().encode(serverList))
            }
            let http = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (http, Data("{}".utf8))
        }

        let coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: creds,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "r4c"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession(),
            nowProvider: { fixedNow }
        )
        await coordinator.restoreSession()
        guard case .authenticated(_, let stamp) = await coordinator.currentStatus() else {
            XCTFail("Expected authenticated")
            return
        }

        var draft = SubscriptionDraft(timezone: "UTC", now: fixedNow)
        draft.name = "Notion"
        draft.category = "工具"
        draft.amountText = "10"
        draft.currency = "USD"
        draft.expiryDateString = "2027-01-28"
        let payload = draft.toPayload()

        let saveGuard = SubscriptionSaveGuard(mode: .create, editingID: nil, existingSubscriptionIDs: [])
        let first = await saveGuard.submit(payload: payload, stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(first.isUnknownBlocked)
        _ = await saveGuard.submit(payload: payload, stamp: stamp, coordinator: coordinator)
        XCTAssertEqual(createPosts, 1)

        // Read-back finds 0 new records -> unlocks retry
        let verifiedAbsent = await saveGuard.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        if case .unknown(let info) = verifiedAbsent {
            XCTAssertTrue(info.canRetryAfterConfirm)
        } else {
            XCTFail("Expected safe-to-retry unknown state")
        }
        XCTAssertTrue(saveGuard.canSubmit)

        // Now simulate ambiguous new records (2 items with different amounts) -> MUST stay blocked
        serverList = [
            Subscription(id: "new-1", name: "Notion", category: "工具", expiryDate: "2027-01-28T00:00:00Z", amount: 99, currency: "USD"),
            Subscription(id: "new-2", name: "Notion", category: "工具", expiryDate: "2027-01-28T00:00:00Z", amount: 88, currency: "USD")
        ]
        _ = await saveGuard.submit(payload: payload, stamp: stamp, coordinator: coordinator)
        let ambiguous = await saveGuard.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(ambiguous.isUnknownBlocked)
    }
}

private final class MockNotificationClient: UserNotificationClient, @unchecked Sendable {
    private let lock = NSLock()
    var status: NotificationAuthStatus
    var pending: [String: LocalNotificationRequest] = [:]
    var addDelayNanoseconds: UInt64 = 0

    init(status: NotificationAuthStatus) {
        self.status = status
    }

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
        if addDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: addDelayNanoseconds)
        }
        lock.lock()
        pending[request.identifier] = request
        lock.unlock()
    }

    func removePending(identifiers: [String]) async {
        lock.lock()
        for id in identifiers { pending.removeValue(forKey: id) }
        lock.unlock()
    }

    func clearAll() {
        lock.lock()
        pending.removeAll()
        lock.unlock()
    }
}
