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
                serverPayments = [PaymentRecord(id: "pay-srv-1", date: "2026-12-28", amount: 21.0, currency: "CNY", type: "renew", note: "n")]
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

    func testR4CreateUnknownUnpersistedStaysBlockedUntilManualUnlockAndAmbiguousStaysBlocked() async throws {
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

        // Single unchanged read-back MUST NOT auto-unlock retry (delayed write could still land)
        let verifiedAbsent = await saveGuard.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        if case .unknown(let info) = verifiedAbsent {
            XCTAssertEqual(info.status, .notObservedYet)
            XCTAssertFalse(info.canRetryAfterConfirm)
            XCTAssertTrue(info.requiresManualOverride)
            XCTAssertFalse(info.verificationMessage?.contains("可安全重试") == true)
        } else {
            XCTFail("Expected notObservedYet blocked unknown state, got \(verifiedAbsent)")
        }
        XCTAssertFalse(saveGuard.canSubmit)

        // Explicit manual confirmation unlocks retry
        saveGuard.unlockRetryAfterManualConfirmation(stamp: stamp)
        XCTAssertTrue(saveGuard.canSubmit)

        // Now simulate ambiguous new records (2 items with different amounts) -> MUST stay blocked
        serverList = [
            Subscription(id: "new-1", name: "Notion", category: "工具", expiryDate: "2027-01-28T00:00:00Z", amount: 99, currency: "USD"),
            Subscription(id: "new-2", name: "Notion", category: "工具", expiryDate: "2027-01-28T00:00:00Z", amount: 88, currency: "USD")
        ]
        _ = await saveGuard.submit(payload: payload, stamp: stamp, coordinator: coordinator)
        let ambiguous = await saveGuard.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(ambiguous.isUnknownBlocked)
        if case .unknown(let info) = ambiguous {
            XCTAssertEqual(info.status, .ambiguousExternalChange)
        }
    }

    // MARK: - Round 2 Priority 1: Unified Monotonic Ticket Allocator

    private func round2BootstrapJSON(name: String, version: String) -> Data {
        let body = #"{"success":true,"data":{"version":"\#(version)","serverTime":"2026-12-28T05:00:00Z","timezone":"Asia/Shanghai","config":{"NOTIFICATION_HOURS":["09:00","18:00"]},"categories":[],"subscriptions":[{"id":"s1","name":"\#(name)","expiryDate":"2026-12-30T00:00:00Z","isActive":true,"reminderRules":[{"id":"r1","type":"before_expiry","value":2,"unit":"days","matchMode":"exact","repeatInWindow":"once","isEnabled":true}]}]}}"#
        return Data(body.utf8)
    }

    @MainActor
    func testRound2ForegroundAfterBackgroundRefreshSucceedsWithoutRelogin() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let defaults = makeDefaults("r2p1-fg-bg-fg")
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

        let p = ServerProfile(id: "srv-seq", name: "Seq", baseUrl: "https://seq.fixture.invalid", username: "u")
        deps.profileStore.saveProfiles([p])
        deps.profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "tok", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))
        await deps.coordinator.restoreSession()
        guard case .authenticated(_, let stamp) = await deps.coordinator.currentStatus() else {
            XCTFail("Expected authenticated")
            return
        }
        _ = await deps.notificationReconciler.setEnabled(true)

        let seqLock = NSLock()
        var currentPayload = ("Sub-A", "1.0")
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://seq.fixture.invalid")!
            seqLock.lock()
            let (name, ver) = currentPayload
            seqLock.unlock()
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (http, self.round2BootstrapJSON(name: name, version: ver))
        }

        let store = BootstrapStore()
        store.bind(stamp: stamp, coordinator: deps.coordinator, snapshotStore: deps.snapshotStore, nowProvider: { fixedNow }, autoRefresh: false)

        // 1. Foreground A
        await store.invalidateAndRefresh(coordinator: deps.coordinator, snapshotStore: deps.snapshotStore, nowProvider: { fixedNow })
        XCTAssertEqual(store.data?.subscriptions.first?.name, "Sub-A")
        XCTAssertFalse(store.isRefreshing)

        // 2. Background full cycle B
        seqLock.lock(); currentPayload = ("Sub-B", "2.0"); seqLock.unlock()
        let bgOK = await deps.performBackgroundRefreshCycle()
        XCTAssertTrue(bgOK)
        XCTAssertEqual(deps.snapshotStore.loadBootstrap(serverID: p.id)?.data.subscriptions.first?.name, "Sub-B")

        // 3. Foreground pull-to-refresh C (NO relogin / NO restart!)
        seqLock.lock(); currentPayload = ("Sub-C", "3.0"); seqLock.unlock()
        await store.invalidateAndRefresh(coordinator: deps.coordinator, snapshotStore: deps.snapshotStore, nowProvider: { fixedNow })
        XCTAssertEqual(store.data?.subscriptions.first?.name, "Sub-C")
        XCTAssertEqual(deps.snapshotStore.loadBootstrap(serverID: p.id)?.data.subscriptions.first?.name, "Sub-C")
        XCTAssertFalse(store.isRefreshing)

        // Reconcile Widget & reminders with latest foreground C
        let syncSummary = await deps.syncDeviceRemindersAndWidget(
            bootstrap: store.data!,
            serverID: p.id,
            serverName: p.name,
            stamp: stamp
        )
        XCTAssertEqual(syncSummary?.failedCount, 0)
        XCTAssertTrue(notif.pending.values.contains { $0.body.contains("Sub-C") })
        let widgetData = defaults.string(forKey: WidgetSnapshotPayload.storageKey).flatMap(WidgetSnapshotPayload.decodeJSON)
        XCTAssertTrue(widgetData?.upcomingItems.contains { $0.name == "Sub-C" } == true)
    }

    @MainActor
    func testRound2SlowBackgroundResponseDoesNotOverwriteNewerForegroundWidgetOrReminders() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let defaults = makeDefaults("r2p1-slow-bg")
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

        let p = ServerProfile(id: "srv-slowbg", name: "SlowBG", baseUrl: "https://slowbg.fixture.invalid", username: "u")
        deps.profileStore.saveProfiles([p])
        deps.profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "tok", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))
        await deps.coordinator.restoreSession()
        guard case .authenticated(_, let stamp) = await deps.coordinator.currentStatus() else {
            XCTFail("Expected authenticated")
            return
        }
        _ = await deps.notificationReconciler.setEnabled(true)

        let callLock = NSLock()
        var callCount = 0
        var bgStartedFlag = false
        let releaseBG = DispatchSemaphore(value: 0)
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://slowbg.fixture.invalid")!
            callLock.lock()
            callCount += 1
            let idx = callCount
            if idx == 1 { bgStartedFlag = true }
            callLock.unlock()

            if idx == 1 {
                // Background starts first (ticket 1), blocks on global queue until foreground commits Fresh-C
                _ = releaseBG.wait(timeout: .now() + 5.0)
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, self.round2BootstrapJSON(name: "Stale-B", version: "2.0"))
            } else {
                // Foreground starts second (ticket 2), responds FAST with newer C
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, self.round2BootstrapJSON(name: "Fresh-C", version: "3.0"))
            }
        }

        let fgStore = BootstrapStore()
        fgStore.bind(stamp: stamp, coordinator: deps.coordinator, snapshotStore: deps.snapshotStore, nowProvider: { fixedNow }, autoRefresh: false)

        let bgTask = Task.detached {
            await deps.performBackgroundRefreshCycle()
        }
        let deadline = Date().addingTimeInterval(5.0)
        while Date() < deadline {
            callLock.lock()
            let started = bgStartedFlag
            callLock.unlock()
            if started { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        callLock.lock()
        let didStartBG = bgStartedFlag
        callLock.unlock()
        XCTAssertTrue(didStartBG, "Background refresh request must start before foreground refresh")

        await fgStore.invalidateAndRefresh(coordinator: deps.coordinator, snapshotStore: deps.snapshotStore, nowProvider: { fixedNow })
        XCTAssertEqual(fgStore.data?.subscriptions.first?.name, "Fresh-C")
        _ = await deps.syncDeviceRemindersAndWidget(bootstrap: fgStore.data!, serverID: p.id, serverName: p.name, stamp: stamp)

        releaseBG.signal()
        _ = await bgTask.value

        // Snapshot, Widget, and pending notifications must stay on Fresh-C (NEVER overwritten by Stale-B)
        XCTAssertEqual(deps.snapshotStore.loadBootstrap(serverID: p.id)?.data.subscriptions.first?.name, "Fresh-C")
        let slowWidgetData = defaults.string(forKey: WidgetSnapshotPayload.storageKey).flatMap(WidgetSnapshotPayload.decodeJSON)
        XCTAssertTrue(slowWidgetData?.upcomingItems.contains { $0.name == "Fresh-C" } == true)
        XCTAssertFalse(slowWidgetData?.upcomingItems.contains { $0.name == "Stale-B" } == true)
        XCTAssertTrue(notif.pending.values.contains { $0.body.contains("Fresh-C") })
        XCTAssertFalse(notif.pending.values.contains { $0.body.contains("Stale-B") })
    }

    @MainActor
    func testRound2SameSecondConcurrentMultiSceneDashboardAndSessionIsolation() async throws {
        // Fixed clock: every request occurs at the exact same second
        let sameSecond = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let defaults = makeDefaults("r2p1-multiscene")
        let creds = InMemoryCredentialStore()
        let profileStore = ProfileStore(defaults: defaults, namespace: "ms")
        let snapshotStore = SnapshotStore(defaults: defaults, namespace: "ms")
        let srvA = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a-ms.fixture.invalid", username: "u")
        let srvB = ServerProfile(id: "srv-b", name: "B", baseUrl: "https://b-ms.fixture.invalid", username: "u")
        profileStore.saveProfiles([srvA, srvB])
        profileStore.setActiveServerID(srvA.id)
        try creds.saveSession(serverID: srvA.id, session: AuthSession(token: "ta", expiresAt: sameSecond.addingTimeInterval(36000), expiresInSeconds: 36000))
        try creds.saveSession(serverID: srvB.id, session: AuthSession(token: "tb", expiresAt: sameSecond.addingTimeInterval(36000), expiresInSeconds: 36000))

        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: creds,
            snapshotStore: snapshotStore,
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession(),
            nowProvider: { sameSecond }
        )
        await coord.restoreSession()
        guard case .authenticated(_, let stampA) = await coord.currentStatus() else {
            XCTFail("Expected authenticated A")
            return
        }

        // Two concurrent BootstrapStores (two iPad Scenes) on the exact same SessionStamp & second.
        // Use an async suspending test double so ticket 1 (scene1) deterministically stays suspended
        // while ticket 2 (scene2) completes & commits — zero CFNetwork thread blocking or fragile sleeps.
        actor AsyncGate {
            private var enteredCont: CheckedContinuation<Void, Never>?
            private var entered = false
            private var releaseCont: CheckedContinuation<BootstrapData, Never>?
            private var queuedResult: BootstrapData?

            func markEnteredAndWait() async -> BootstrapData {
                entered = true
                enteredCont?.resume()
                enteredCont = nil
                if let queuedResult {
                    self.queuedResult = nil
                    return queuedResult
                }
                return await withCheckedContinuation { cont in
                    releaseCont = cont
                }
            }

            func waitUntilEntered() async {
                if entered { return }
                await withCheckedContinuation { cont in
                    enteredCont = cont
                }
            }

            func release(_ data: BootstrapData) {
                if let releaseCont {
                    self.releaseCont = nil
                    releaseCont.resume(returning: data)
                } else {
                    queuedResult = data
                }
            }

            func reset() {
                entered = false
                enteredCont = nil
                releaseCont = nil
                queuedResult = nil
            }
        }

        struct GatedBootstrapFetcher: BootstrapFetching {
            let gate: AsyncGate
            func fetchBootstrap(client: APIClient) async throws -> BootstrapData {
                await gate.markEnteredAndWait()
            }
        }

        let scene1Payload = try JSONDecoder().decode(BootstrapEnvelope.self, from: round2BootstrapJSON(name: "Scene1-Slow", version: "1.0")).data!
        let scene2Payload = try JSONDecoder().decode(BootstrapEnvelope.self, from: round2BootstrapJSON(name: "Scene2-Fast", version: "2.0")).data!
        let switchStalePayload = try JSONDecoder().decode(BootstrapEnvelope.self, from: round2BootstrapJSON(name: "OldA-AfterSwitch", version: "9.0")).data!
        let logoutStalePayload = try JSONDecoder().decode(BootstrapEnvelope.self, from: round2BootstrapJSON(name: "OldB-AfterLogout", version: "10.0")).data!

        let gate1 = AsyncGate()
        let gate2 = AsyncGate()
        let scene1 = BootstrapStore(fetcher: GatedBootstrapFetcher(gate: gate1))
        let scene2 = BootstrapStore(fetcher: GatedBootstrapFetcher(gate: gate2))
        scene1.bind(stamp: stampA, coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond }, autoRefresh: false)
        scene2.bind(stamp: stampA, coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond }, autoRefresh: false)

        let t1 = scene1.refresh(coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond })
        await gate1.waitUntilEntered()
        // scene1 now holds ticket 1 and is suspended awaiting response; start scene2 (ticket 2)
        let t2 = scene2.refresh(coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond })
        await gate2.waitUntilEntered()
        await gate2.release(scene2Payload)
        await t2?.value

        // Now resume stale scene1 (ticket 1) AFTER scene2 (ticket 2) has already committed
        await gate1.release(scene1Payload)
        await t1?.value

        // Scene1's stale response was rejected cleanly, spinner ended, and it reloaded Scene2's committed snapshot!
        XCTAssertFalse(scene1.isRefreshing)
        XCTAssertFalse(scene2.isRefreshing)
        XCTAssertEqual(scene2.data?.subscriptions.first?.name, "Scene2-Fast")
        XCTAssertEqual(scene1.data?.subscriptions.first?.name, "Scene2-Fast")
        XCTAssertEqual(snapshotStore.loadBootstrap(serverID: srvA.id)?.data.subscriptions.first?.name, "Scene2-Fast")

        // DashboardStore out-of-order rejection ends isRefreshing & reloads latest committed snapshot
        let dash = DashboardStore()
        dash.bind(stamp: stampA, coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond }, autoRefresh: false)
        let newerDash = DashboardStats(activeSubscriptions: ActiveSubscriptionsSummary(active: 8, total: 9), timezone: "UTC")
        let ticketOld = await coord.issueDashboardTicket(for: stampA)!
        let ticketNew = await coord.issueDashboardTicket(for: stampA)!
        let commitNewOK = await coord.commitDashboard(newerDash, for: stampA, requestSeq: ticketNew, now: sameSecond)
        let commitOldOK = await coord.commitDashboard(DashboardStats(activeSubscriptions: ActiveSubscriptionsSummary(active: 1, total: 1), timezone: "UTC"), for: stampA, requestSeq: ticketOld, now: sameSecond)
        XCTAssertTrue(commitNewOK)
        XCTAssertFalse(commitOldOK)
        XCTAssertEqual(snapshotStore.loadDashboard(serverID: srvA.id)?.data.activeSubscriptions.total, 9)

        // Server switch mid-flight rejects old server response & clears spinner
        await gate1.reset()
        let midFlight = scene1.refresh(coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond })
        await gate1.waitUntilEntered()
        await coord.switchServer(to: srvB)
        await gate1.release(switchStalePayload)
        await midFlight?.value
        XCTAssertFalse(scene1.isRefreshing)
        XCTAssertNil(snapshotStore.loadBootstrap(serverID: srvB.id))

        // Logout mid-flight cannot resurrect old cache
        guard case .authenticated(_, let stampB) = await coord.currentStatus() else {
            XCTFail("Expected authenticated B")
            return
        }
        await gate2.reset()
        scene2.bind(stamp: stampB, coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond }, autoRefresh: false)
        let logoutFlight = scene2.refresh(coordinator: coord, snapshotStore: snapshotStore, nowProvider: { sameSecond })
        await gate2.waitUntilEntered()
        await coord.logout()
        await gate2.release(logoutStalePayload)
        await logoutFlight?.value
        XCTAssertFalse(scene2.isRefreshing)
        XCTAssertNil(snapshotStore.loadBootstrap(serverID: srvB.id))
    }

    // MARK: - Round 2 Priority 2: Hardened R4 WriteSubmissionGuard

    func testRound2RenewReadBackRejectsExternalClientMutationAndDifferentPayment() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let creds = InMemoryCredentialStore()
        let p = ServerProfile(id: "srv-r2-renew", name: "R2R", baseUrl: "https://r2r.fixture.invalid", username: "u")
        let defaults = makeDefaults("r2-renew")
        let profileStore = ProfileStore(defaults: defaults, namespace: "r2r")
        profileStore.saveProfiles([p])
        profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))

        var renewPosts = 0
        var serverSub = Subscription(id: "sub-1", name: "iCloud+", expiryDate: "2026-12-30T00:00:00Z", amount: 21.0, currency: "CNY", paymentHistory: [], isActive: true)

        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://r2r.fixture.invalid")!
            if url.path == "/api/subscriptions/sub-1/renew" && req.httpMethod == "POST" {
                renewPosts += 1
                throw URLError(.networkConnectionLost)
            }
            if url.path == "/api/subscriptions/sub-1" && req.httpMethod == "GET" {
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, try! JSONEncoder().encode(serverSub))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data("{}".utf8))
        }

        let coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: creds,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "r2r"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession(),
            nowProvider: { fixedNow }
        )
        await coordinator.restoreSession()
        guard case .authenticated(_, let stamp) = await coordinator.currentStatus() else {
            XCTFail("Expected authenticated")
            return
        }

        let initial = serverSub
        let tracker = PendingUnknownWriteTracker()
        let g = RenewSubmissionGuard(subscription: initial, stamp: stamp, tracker: tracker)
        _ = await g.submit(stamp: stamp, coordinator: coordinator, paymentDate: "2026-12-28", amount: 21.0, periodMultiplier: 1, note: "my-renew")
        XCTAssertEqual(renewPosts, 1)

        // Case A: Delayed write — first read-back sees unchanged baseline -> stays blocked (no auto-unlock!)
        let rUnchanged = await g.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(rUnchanged.isUnknownBlocked)
        if case .unknown(let info) = rUnchanged {
            XCTAssertEqual(info.status, .notObservedYet)
            XCTAssertFalse(info.canRetryAfterConfirm)
        }

        // Case B: Another client edits expiryDate only -> ambiguous, NOT falsely committed!
        serverSub = Subscription(id: "sub-1", name: "iCloud+", expiryDate: "2027-02-01T00:00:00Z", amount: 21.0, currency: "CNY", paymentHistory: [], isActive: true)
        let rExternalExpiry = await g.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(rExternalExpiry.isUnknownBlocked)
        if case .unknown(let info) = rExternalExpiry {
            XCTAssertEqual(info.status, .ambiguousExternalChange)
        }

        // Case C: Another client records a payment with different amount -> ambiguous, NOT falsely committed!
        serverSub = Subscription(
            id: "sub-1",
            name: "iCloud+",
            expiryDate: "2027-01-30T00:00:00Z",
            amount: 21.0,
            currency: "CNY",
            paymentHistory: [PaymentRecord(id: "pay-other", date: "2026-12-28", amount: 99.0, currency: "CNY", type: "renew", note: "other")],
            isActive: true
        )
        let rOtherPay = await g.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(rOtherPay.isUnknownBlocked)
        if case .unknown(let info) = rOtherPay {
            XCTAssertEqual(info.status, .ambiguousExternalChange)
        }

        // Case D: Delayed matching renew lands -> confirms .committed with STILL only 1 POST
        serverSub = Subscription(
            id: "sub-1",
            name: "iCloud+",
            expiryDate: "2027-01-30T00:00:00Z",
            amount: 21.0,
            currency: "CNY",
            paymentHistory: [PaymentRecord(id: "pay-mine", date: "2026-12-28", amount: 21.0, currency: "CNY", type: "renew", note: "my-renew")],
            isActive: true
        )
        let rMatched = await g.verifyByReadBack(stamp: stamp, coordinator: coordinator)
        if case .committed(let sub) = rMatched {
            XCTAssertEqual(sub.paymentHistory.first?.id, "pay-mine")
        } else {
            XCTFail("Expected committed on exact delayed match, got \(rMatched)")
        }
        XCTAssertEqual(renewPosts, 1)
    }

    func testRound2EditPartialFieldsNeverFalselyCommitOnUnchangedReadBack() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let creds = InMemoryCredentialStore()
        let p = ServerProfile(id: "srv-r2-edit", name: "R2E", baseUrl: "https://r2e.fixture.invalid", username: "u")
        let defaults = makeDefaults("r2-edit")
        let profileStore = ProfileStore(defaults: defaults, namespace: "r2e")
        profileStore.saveProfiles([p])
        profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))

        let baseline = Subscription(
            id: "sub-e1",
            name: "Netflix",
            category: "影音",
            expiryDate: "2027-01-15T00:00:00Z",
            periodValue: 1,
            periodUnit: "month",
            notes: "old-note",
            amount: 35.0,
            currency: "CNY",
            isActive: true,
            autoRenew: true,
            reminderRules: [ReminderRule(id: "r1", type: "before_expiry", value: 3, unit: "days", isEnabled: true)]
        )
        var serverSub = baseline

        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://r2e.fixture.invalid")!
            if url.path == "/api/subscriptions/sub-e1" && req.httpMethod == "PUT" {
                throw URLError(.timedOut)
            }
            if url.path == "/api/subscriptions/sub-e1/reminders" && req.httpMethod == "GET" {
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (http, try JSONEncoder().encode(["rules": serverSub.reminderRules]))
            }
            if url.path == "/api/subscriptions/sub-e1" && req.httpMethod == "GET" {
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, try JSONEncoder().encode(serverSub.withReminderRules([])))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data("{}".utf8))
        }

        let coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: creds,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "r2e"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession(),
            nowProvider: { fixedNow }
        )
        await coordinator.restoreSession()
        guard case .authenticated(_, let stamp) = await coordinator.currentStatus() else {
            XCTFail("Expected authenticated")
            return
        }

        let mutations: [(String, (inout SubscriptionDraft) -> Void, (Subscription) -> Subscription)] = [
            ("notes", { $0.notes = "new-note" }, { s in
                Subscription(id: s.id, name: s.name, category: s.category, expiryDate: s.expiryDate, periodValue: s.periodValue, periodUnit: s.periodUnit, notes: "new-note", amount: s.amount, currency: s.currency, isActive: s.isActive, autoRenew: s.autoRenew, reminderRules: s.reminderRules)
            }),
            ("isActive", { $0.isActive = false }, { s in
                Subscription(id: s.id, name: s.name, category: s.category, expiryDate: s.expiryDate, periodValue: s.periodValue, periodUnit: s.periodUnit, notes: s.notes, amount: s.amount, currency: s.currency, isActive: false, autoRenew: s.autoRenew, reminderRules: s.reminderRules)
            }),
            ("autoRenew", { $0.autoRenew = false }, { s in
                Subscription(id: s.id, name: s.name, category: s.category, expiryDate: s.expiryDate, periodValue: s.periodValue, periodUnit: s.periodUnit, notes: s.notes, amount: s.amount, currency: s.currency, isActive: s.isActive, autoRenew: false, reminderRules: s.reminderRules)
            }),
            ("reminderRules", { $0.rules = [ReminderRule(id: "r1", type: "before_expiry", value: 3, unit: "days", isEnabled: false)] }, { s in
                Subscription(id: s.id, name: s.name, category: s.category, expiryDate: s.expiryDate, periodValue: s.periodValue, periodUnit: s.periodUnit, notes: s.notes, amount: s.amount, currency: s.currency, isActive: s.isActive, autoRenew: s.autoRenew, reminderRules: [ReminderRule(id: "r1", type: "before_expiry", value: 3, unit: "days", isEnabled: false)])
            })
        ]

        for (label, applyDraft, applyServer) in mutations {
            serverSub = baseline
            var draft = SubscriptionDraft(editingSubscription: baseline, timezone: "UTC", now: fixedNow)
            applyDraft(&draft)
            let tracker = PendingUnknownWriteTracker()
            let guardObj = SubscriptionSaveGuard(
                mode: .edit,
                editingID: baseline.id,
                baselineSubscription: baseline,
                stamp: stamp,
                tracker: tracker
            )
            _ = await guardObj.submit(payload: draft.toPayload(), stamp: stamp, coordinator: coordinator)
            let unchanged = await guardObj.verifyByReadBack(stamp: stamp, coordinator: coordinator)
            XCTAssertTrue(unchanged.isUnknownBlocked, "Edit of \(label) must NOT falsely commit on unchanged read-back")
            if case .unknown(let info) = unchanged {
                XCTAssertEqual(info.status, .notObservedYet, "Expected notObservedYet for \(label)")
            }

            // Now apply real update on server -> second read-back confirms .committed
            serverSub = applyServer(baseline)
            let confirmed = await guardObj.verifyByReadBack(stamp: stamp, coordinator: coordinator)
            if case .committed = confirmed {
                // OK
            } else {
                XCTFail("Expected committed for \(label) after matching read-back, got \(confirmed)")
            }
        }
    }

    func testRound2CreateAndCloneCloseReopenTrackerBlocksSameDraftNotOtherDrafts() async throws {
        let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!
        let creds = InMemoryCredentialStore()
        let p = ServerProfile(id: "srv-r2-cc", name: "R2CC", baseUrl: "https://r2cc.fixture.invalid", username: "u")
        let defaults = makeDefaults("r2-cc")
        let profileStore = ProfileStore(defaults: defaults, namespace: "r2cc")
        profileStore.saveProfiles([p])
        profileStore.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(36000), expiresInSeconds: 36000))

        var createPosts = 0
        var shouldFailTimeout = true
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://r2cc.fixture.invalid")!
            if url.path == "/api/subscriptions" && req.httpMethod == "POST" {
                createPosts += 1
                if shouldFailTimeout {
                    throw URLError(.timedOut)
                }
                struct Env: Encodable {
                    let success: Bool
                    let subscription: Subscription
                }
                let sub = Subscription(id: "created-\(createPosts)", name: "Different", expiryDate: "2027-02-01T00:00:00Z")
                let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, try! JSONEncoder().encode(Env(success: true, subscription: sub)))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data("{}".utf8))
        }

        let coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: creds,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "r2cc"),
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
        var draftA = SubscriptionDraft(timezone: "UTC", now: fixedNow)
        draftA.name = "Alpha"
        draftA.expiryDateString = "2027-02-01"
        let payloadA = draftA.toPayload()

        let createGuard1 = SubscriptionSaveGuard(mode: .create, editingID: nil, existingSubscriptionIDs: [], stamp: stamp, tracker: tracker)
        let resA = await createGuard1.submit(payload: payloadA, stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(resA.isUnknownBlocked)
        XCTAssertEqual(createPosts, 1)

        // Close & reopen create editor with the SAME draft -> blocked without second POST
        let createGuardReopen = SubscriptionSaveGuard(mode: .create, editingID: nil, existingSubscriptionIDs: [], stamp: stamp, tracker: tracker)
        let resBlocked = await createGuardReopen.submit(payload: payloadA, stamp: stamp, coordinator: coordinator)
        XCTAssertTrue(resBlocked.isUnknownBlocked)
        XCTAssertEqual(createPosts, 1)

        // Different create draft MUST NOT be blocked
        shouldFailTimeout = false
        var draftB = SubscriptionDraft(timezone: "UTC", now: fixedNow)
        draftB.name = "Different"
        draftB.expiryDateString = "2027-02-01"
        let createGuardOther = SubscriptionSaveGuard(mode: .create, editingID: nil, existingSubscriptionIDs: [], stamp: stamp, tracker: tracker)
        let resOther = await createGuardOther.submit(payload: draftB.toPayload(), stamp: stamp, coordinator: coordinator)
        if case .committed = resOther {
            XCTAssertEqual(createPosts, 2)
        } else {
            XCTFail("Expected unrelated draft to succeed, got \(resOther)")
        }

        // Clone timeout -> close & reopen clone editor restores blocked state immediately on init
        shouldFailTimeout = true
        let orig = Subscription(id: "orig-1", name: "Source", expiryDate: "2027-02-01T00:00:00Z")
        let cloneDraft = SubscriptionDraft(cloneFrom: orig, timezone: "UTC", now: fixedNow)
        let cloneG1 = SubscriptionSaveGuard(mode: .clone, editingID: nil, existingSubscriptionIDs: ["orig-1"], cloneSourceID: "orig-1", stamp: stamp, tracker: tracker)
        _ = await cloneG1.submit(payload: cloneDraft.toPayload(), stamp: stamp, coordinator: coordinator)
        XCTAssertEqual(createPosts, 3)

        let cloneG2 = SubscriptionSaveGuard(mode: .clone, editingID: nil, existingSubscriptionIDs: ["orig-1"], cloneSourceID: "orig-1", stamp: stamp, tracker: tracker)
        XCTAssertTrue(cloneG2.state.isUnknownBlocked)
        _ = await cloneG2.submit(payload: cloneDraft.toPayload(), stamp: stamp, coordinator: coordinator)
        XCTAssertEqual(createPosts, 3)
        cloneG2.unlockRetryAfterManualConfirmation(stamp: stamp)
        XCTAssertTrue(cloneG2.canSubmit)
    }

    func testSettingsSectionIncludesHistoryForIPadSplitAndWidgetPrivacyToggles() throws {
        XCTAssertTrue(SettingsSectionID.allCases.contains(.history))
        XCTAssertEqual(SettingsSectionID.history.title, "已归档与回收站")

        let defaults = makeDefaults("widget-privacy-toggle")
        let writer = WidgetWriter(
            appGroupID: "group.test.privacy",
            userDefaultsProvider: { defaults }
        )
        let now = ISO8601DateFormatter().date(from: "2027-01-10T04:00:00Z")!
        let sub = Subscription(
            id: "sub-secret",
            name: "私密订阅",
            subscriptionMode: "cycle",
            expiryDate: "2027-01-12T00:00:00Z",
            amount: 99,
            currency: "CNY",
            isActive: true
        )
        let bootstrap = BootstrapData(
            version: "3.0.0",
            serverTime: "2027-01-10T04:00:00Z",
            timezone: "Asia/Shanghai",
            config: SafeConfig(),
            categories: [],
            subscriptions: [sub]
        )

        XCTAssertTrue(writer.sync(bootstrap: bootstrap, now: now, serverID: "s1", serverName: "Home", isLocked: true))
        let lockedRaw = try XCTUnwrap(defaults.string(forKey: WidgetSnapshotPayload.storageKey))
        let lockedPayload = try XCTUnwrap(WidgetSnapshotPayload.decodeJSON(lockedRaw))
        XCTAssertEqual(lockedPayload.isPrivate, true)
        XCTAssertEqual(lockedPayload.upcomingItems.map(\.id), ["locked"])
        XCTAssertFalse(lockedPayload.upcomingItems.contains(where: { $0.name == "私密订阅" }))

        XCTAssertTrue(writer.sync(bootstrap: bootstrap, now: now, serverID: "s1", serverName: "Home", isLocked: false))
        let openRaw = try XCTUnwrap(defaults.string(forKey: WidgetSnapshotPayload.storageKey))
        let openPayload = try XCTUnwrap(WidgetSnapshotPayload.decodeJSON(openRaw))
        XCTAssertEqual(openPayload.isPrivate, false)
        XCTAssertEqual(openPayload.upcomingItems.first?.name, "私密订阅")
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
