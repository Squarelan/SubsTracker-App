import Foundation
import XCTest
@testable import SubsTrackerCore

final class SessionIsolationTests: XCTestCase {
    @MainActor
    func testColdUnlockDiscardsOldBackgroundTimerButKeepsNextTimeout() async {
        let lock = AppLockController()
        let stamp = SessionStamp(serverID: "a", epoch: 1)
        let start = Date(timeIntervalSince1970: 100)
        lock.onColdLaunch(lockEnabled: true)
        lock.handleScenePhase(.background, isAuthenticated: true, lockEnabled: true, now: start)
        lock.handleScenePhase(.active, isAuthenticated: true, lockEnabled: true, now: start.addingTimeInterval(8))
        XCTAssertNil(lock.lockMessage)
        let ok = await lock.unlock(expectedStamp: stamp, currentStamp: { stamp }, adapter: FakeBiometricAdapter())
        XCTAssertTrue(ok)
        lock.handleScenePhase(.active, isAuthenticated: true, lockEnabled: true, now: start.addingTimeInterval(10))
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(lock.isPrivacyCurtainVisible)
        lock.handleScenePhase(.background, isAuthenticated: true, lockEnabled: true, now: start.addingTimeInterval(12))
        lock.handleScenePhase(.active, isAuthenticated: true, lockEnabled: true, now: start.addingTimeInterval(18))
        XCTAssertTrue(lock.isLocked)
    }

    func testProfileRenameAndValidatedReplacement() async throws {
        let suite = "edit-profile-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let profiles = ProfileStore(defaults: defaults, namespace: "test")
        let credentials = InMemoryCredentialStore()
        let original = ServerProfile(id: "a", name: "Old", baseUrl: "https://a.example", username: "admin")
        let other = ServerProfile(id: "b", name: "Other", baseUrl: "https://b.example", username: "other")
        profiles.saveProfiles([original, other])
        profiles.setActiveServerID(original.id)
        let session = StubURLProtocol.makeSession()
        let coordinator = SessionCoordinator(profileStore: profiles, credentialStore: credentials,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "test"),
            authRepository: AuthRepository(session: session), urlSession: session)
        try await coordinator.editProfile(original, name: "Home", baseURL: original.baseUrl, username: "admin", password: "")
        let renamed = try XCTUnwrap(profiles.loadProfiles().first)
        XCTAssertEqual(renamed.name, "Home")
        XCTAssertEqual(renamed.id, original.id)
        StubURLProtocol.setHandler { request in
            let success = request.url?.host == "new.example"
            let body = success ? #"{"success":true,"token":"fixture","expiresInSeconds":2592000}"# : #"{"success":false}"#
            return (HTTPURLResponse(url: request.url!, statusCode: success ? 200 : 401, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        for (url, user, password) in [("https://new.example", "admin", ""), (other.baseUrl, other.username, "pw"), ("https://wrong.example", "admin", "bad")] {
            do {
                try await coordinator.editProfile(renamed, name: "Work", baseURL: url, username: user, password: password)
                XCTFail("Invalid edit unexpectedly saved")
            } catch {
                XCTAssertEqual(profiles.loadProfiles(), [renamed, other])
                XCTAssertEqual(profiles.activeServerID(), original.id)
            }
        }
        try await coordinator.editProfile(renamed, name: "Work", baseURL: "https://new.example", username: "admin", password: "pw")
        let changed = try XCTUnwrap(profiles.loadProfiles().first)
        XCTAssertNotEqual(changed.id, original.id)
        XCTAssertEqual(profiles.activeServerID(), changed.id)
        XCTAssertNotNil(try credentials.readSession(serverID: changed.id))
        XCTAssertNil(try credentials.readSession(serverID: original.id))
        XCTAssertEqual(profiles.loadProfiles().count, 2)
    }

    @MainActor
    func testActiveSceneDuringRestoreCannotUnlockColdSession() {
        let lock = AppLockController()
        lock.onColdLaunch(lockEnabled: true)
        for authenticated in [false, true] {
            lock.handleScenePhase(.active, isAuthenticated: authenticated, lockEnabled: true, now: Date())
            XCTAssertTrue(lock.requiresColdUnlock)
            XCTAssertTrue(lock.isLocked)
            XCTAssertTrue(lock.isPrivacyCurtainVisible)
        }
        lock.onSessionInvalidated()
        XCTAssertFalse(lock.requiresColdUnlock)
    }

    func testSingleFlightRefreshTriggersOnceAcross10ConcurrentRequests() async throws {
        let clock = TestClock("2026-12-28T05:00:00Z")
        let nearExpiry = clock.now.addingTimeInterval(3 * 86400) // < 15 days
        let store = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "old-token", expiresAt: nearExpiry, expiresInSeconds: 3 * 86400)
        ])

        final class Counter: @unchecked Sendable {
            let lock = NSLock()
            var refreshCount = 0
        }
        let counter = Counter()

        StubURLProtocol.setHandler { request in
            let path = request.url?.path ?? ""
            if path == "/api/auth/refresh" {
                counter.lock.lock()
                counter.refreshCount += 1
                counter.lock.unlock()
                Thread.sleep(forTimeInterval: 0.12)
                let body = #"{"success":true,"token":"fresh-token","expiresInSeconds":2592000,"expiresAt":"2027-01-27T00:00:00Z"}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("[]".utf8))
        }

        let client = APIClient(
            serverID: "srv-a",
            baseURL: "https://a.fixture.invalid",
            tokenStore: store,
            session: StubURLProtocol.makeSession(),
            nowProvider: { clock.now }
        )

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<10 {
                group.addTask {
                    _ = try? await client.sendData(method: "GET", path: "/api/subscriptions")
                }
            }
        }
        // Bounded poll until background single-flight refresh commits (up to 3s), then settle 100ms.
        let deadline = Date().addingTimeInterval(3.0)
        while (try? store.readSession(serverID: "srv-a")?.token) != "fresh-token" && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        try await Task.sleep(nanoseconds: 100_000_000)

        counter.lock.lock()
        let total = counter.refreshCount
        counter.lock.unlock()
        XCTAssertEqual(total, 1, "10 concurrent near-expiry requests must trigger exactly ONE refresh")
        XCTAssertEqual(try store.readSession(serverID: "srv-a")?.token, "fresh-token")
    }

    func testStale401FromPreRotationTokenDoesNotLogOutCurrentSession() async throws {
        let store = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "old-token", expiresAt: Date().addingTimeInterval(30 * 86400), expiresInSeconds: 2_592_000)
        ])

        final class Flag: @unchecked Sendable {
            var unauthorizedFired = false
        }
        let flag = Flag()

        StubURLProtocol.setHandler { request in
            let authHeader = request.value(forHTTPHeaderField: "Authorization")
            if authHeader == "Bearer old-token" {
                Thread.sleep(forTimeInterval: 0.08)
                return (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data(#"{"message":"expired"}"#.utf8))
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("[]".utf8))
        }

        let client = APIClient(
            serverID: "srv-a",
            baseURL: "https://a.fixture.invalid",
            tokenStore: store,
            session: StubURLProtocol.makeSession(),
            onUnauthorized: { _, _ in flag.unauthorizedFired = true }
        )

        async let late401: Void = {
            _ = try? await client.sendData(method: "GET", path: "/api/subscriptions")
        }()
        try await Task.sleep(nanoseconds: 20_000_000)
        try client.commitRotatedSession(
            AuthSession(token: "rotated-token", expiresAt: Date().addingTimeInterval(30 * 86400), expiresInSeconds: 2_592_000)
        )
        await late401

        XCTAssertFalse(flag.unauthorizedFired, "Stale 401 must never log out a rotated session")
        XCTAssertEqual(try store.readSession(serverID: "srv-a")?.token, "rotated-token")
    }

    func testSwitchingServerInvalidatesPriorSessionStamp() async throws {
        let suiteName = "session-iso-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = ProfileStore(defaults: defaults, namespace: "test")
        let credStore = InMemoryCredentialStore()
        let snapStore = SnapshotStore(defaults: defaults, namespace: "test")
        let session = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: snapStore,
            authRepository: AuthRepository(session: session),
            urlSession: session
        )

        let srvA = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        let srvB = ServerProfile(id: "srv-b", name: "B", baseUrl: "https://b.fixture.invalid", username: "u")
        profileStore.saveProfiles([srvA, srvB])
        profileStore.setActiveServerID("srv-a")
        try credStore.saveSession(serverID: "srv-a", session: AuthSession(token: "ta", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))
        try credStore.saveSession(serverID: "srv-b", session: AuthSession(token: "tb", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))

        await coord.restoreSession()
        let stampA: SessionStamp
        if case .authenticated(_, let s) = await coord.currentStatus() {
            stampA = s
        } else {
            return XCTFail("Expected authenticated state for server A")
        }

        await coord.switchServer(to: srvB)
        let isAValid = await coord.isCurrent(stamp: stampA)
        XCTAssertFalse(isAValid, "Server A stamp must be invalidated after switching to B")
    }

    func testLateLoginBDoesNotOverwriteNewerLoginC() async throws {
        let suiteName = "login-race-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = ProfileStore(defaults: defaults, namespace: "test")
        let credStore = InMemoryCredentialStore()
        let snapStore = SnapshotStore(defaults: defaults, namespace: "test")

        StubURLProtocol.setHandler { request in
            let host = request.url?.host ?? ""
            if host.hasPrefix("b.") {
                Thread.sleep(forTimeInterval: 0.25)
                let body = #"{"success":true,"token":"tok-b","expiresInSeconds":2592000,"expiresAt":"2027-01-27T00:00:00Z"}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            let body = #"{"success":true,"token":"tok-c","expiresInSeconds":2592000,"expiresAt":"2027-01-27T00:00:00Z"}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }

        let session = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: snapStore,
            authRepository: AuthRepository(session: session),
            urlSession: session
        )

        let loginB = Task {
            try? await coord.login(baseURL: "https://b.fixture.invalid", username: "buser", password: "pw", alias: "B")
        }
        try await Task.sleep(nanoseconds: 50_000_000)
        _ = try await coord.login(baseURL: "https://c.fixture.invalid", username: "cuser", password: "pw", alias: "C")
        let resultB = await loginB.value

        XCTAssertNil(resultB, "Stale login B must throw and not return a valid stamp")
        if case .authenticated(let active, _) = await coord.currentStatus() {
            XCTAssertEqual(active.baseUrl, "https://c.fixture.invalid")
        } else {
            XCTFail("Expected active server C")
        }
        XCTAssertEqual(profileStore.loadProfiles().filter { $0.baseUrl == "https://b.fixture.invalid" }.count, 0)
    }

    func testLoginCredentialSaveFailureRollsBackActiveServerAndProfiles() async throws {
        let suiteName = "login-rollback-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = ProfileStore(defaults: defaults, namespace: "test")
        let credStore = InMemoryCredentialStore()
        let snapStore = SnapshotStore(defaults: defaults, namespace: "test")

        let srvA = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        profileStore.saveProfiles([srvA])
        profileStore.setActiveServerID("srv-a")
        try credStore.saveSession(serverID: "srv-a", session: AuthSession(token: "ta", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))

        StubURLProtocol.setHandler { request in
            let body = #"{"success":true,"token":"tok-b","expiresInSeconds":2592000,"expiresAt":"2027-01-27T00:00:00Z"}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }

        let session = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: snapStore,
            authRepository: AuthRepository(session: session),
            urlSession: session
        )

        await coord.restoreSession()
        credStore.setSimulatedSaveError(.unexpectedStatus(-25308))

        do {
            _ = try await coord.login(baseURL: "https://b.fixture.invalid", username: "buser", password: "pw", alias: "B")
            XCTFail("Expected login to fail when Keychain save fails")
        } catch {
            // Expected failure
        }

        XCTAssertEqual(profileStore.activeServerID(), "srv-a", "activeServerID must remain srv-a on Keychain failure")
        XCTAssertEqual(profileStore.loadProfiles().count, 1, "Failed login must not leave orphaned profile")
        if case .authenticated(let active, _) = await coord.currentStatus() {
            XCTAssertEqual(active.id, "srv-a")
        } else {
            XCTFail("Expected server A session to remain intact")
        }
    }

    func testConcurrentLogoutDuringSwitchServerLeavesUnauthenticated() async throws {
        actor DelayedCleaner: WidgetClearing {
            var started = false
            private var cont: CheckedContinuation<Void, Never>?
            func clearSnapshot() async {
                if !started {
                    started = true
                    await withCheckedContinuation { c in cont = c }
                }
            }
            func resume() { cont?.resume(); cont = nil }
        }

        let suiteName = "switch-logout-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = ProfileStore(defaults: defaults, namespace: "test")
        let credStore = InMemoryCredentialStore()
        let snapStore = SnapshotStore(defaults: defaults, namespace: "test")
        let cleaner = DelayedCleaner()

        StubURLProtocol.setHandler { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"success":true}"#.utf8))
        }
        let session = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: snapStore,
            authRepository: AuthRepository(session: session),
            urlSession: session,
            widgetCleaner: cleaner
        )

        let srvA = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        let srvB = ServerProfile(id: "srv-b", name: "B", baseUrl: "https://b.fixture.invalid", username: "u")
        profileStore.saveProfiles([srvA, srvB])
        profileStore.setActiveServerID("srv-a")
        try credStore.saveSession(serverID: "srv-a", session: AuthSession(token: "ta", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))
        try credStore.saveSession(serverID: "srv-b", session: AuthSession(token: "tb", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))

        await coord.restoreSession()
        let switchTask = Task { await coord.switchServer(to: srvB) }
        try await Task.sleep(nanoseconds: 50_000_000)
        await coord.logout()
        await cleaner.resume()
        await switchTask.value

        if case .unauthenticated = await coord.currentStatus() {
            // expected
        } else {
            XCTFail("Logout during switchServer must leave session unauthenticated")
        }
    }

    func testLogoutClearsLocalCredentialsEvenWhenRemoteFails() async throws {
        final class MockCleaner: WidgetClearing, @unchecked Sendable {
            var cleared = false
            func clearSnapshot() async { cleared = true }
        }
        let suiteName = "logout-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = ProfileStore(defaults: defaults, namespace: "test")
        let credStore = InMemoryCredentialStore()
        let snapStore = SnapshotStore(defaults: defaults, namespace: "test")
        let cleaner = MockCleaner()

        StubURLProtocol.setHandler { _ in
            throw URLError(.notConnectedToInternet)
        }
        let session = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: snapStore,
            authRepository: AuthRepository(session: session),
            urlSession: session,
            widgetCleaner: cleaner
        )

        let srv = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        profileStore.saveProfiles([srv])
        profileStore.setActiveServerID("srv-a")
        try credStore.saveSession(serverID: "srv-a", session: AuthSession(token: "ta", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))

        await coord.restoreSession()
        await coord.logout()

        XCTAssertNil(try credStore.readSession(serverID: "srv-a"))
        XCTAssertTrue(cleaner.cleared)
        if case .unauthenticated = await coord.currentStatus() {
            // expected
        } else {
            XCTFail("Expected unauthenticated state after logout")
        }
    }

    func testDeepLinkParserSingleDecodesSlashAndRespectsScheme() {
        let valid = URL(string: "substracker-preview://sub/foo%2Fbar?serverId=srv-b")!
        let parsed = DeepLinkParser.parse(valid, acceptedSchemes: ["substracker-preview"])
        XCTAssertEqual(parsed, ParsedDeepLink(target: .subscriptionDetail(id: "foo/bar"), serverID: "srv-b"))

        let foreign = URL(string: "https://evil.example/sub/1")!
        XCTAssertNil(DeepLinkParser.parse(foreign, acceptedSchemes: ["substracker-preview"]))

        let unknownHost = URL(string: "substracker-preview://unknown/path")!
        XCTAssertEqual(DeepLinkParser.parse(unknownHost, acceptedSchemes: ["substracker-preview"]), ParsedDeepLink(target: .subscriptions))
    }

    @MainActor
    func testPendingIntentQueueHoldsWhileLockedAndConsumesOnce() {
        let queue = PendingIntentQueue()
        let link = ParsedDeepLink(target: .subscriptionDetail(id: "sub-1"), serverID: "srv-a")
        queue.enqueue(link)

        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: true, activeServerID: "srv-a"))
        XCTAssertEqual(queue.consumeIfReady(isAuthenticated: true, isLocked: false, activeServerID: "srv-a"), link)
        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: false, activeServerID: "srv-a"))
    }

    @MainActor
    func testCrossServerDeepLinkConfirmedSwitchConsumesOnceOnlyForTargetServer() {
        let queue = PendingIntentQueue()
        let link = ParsedDeepLink(target: .subscriptionDetail(id: "sub-shared-1"), serverID: "srv-b")
        queue.retainAfterSwitchConfirmation(link, expectedServerID: "srv-b")

        // Still on server A? Discards stale target rather than misrouting to A's same ID.
        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: false, activeServerID: "srv-a"))
        XCTAssertNil(queue.pending)

        // Confirmed switch to B, authenticates B while locked, then unlocks -> consumes once.
        queue.retainAfterSwitchConfirmation(link, expectedServerID: "srv-b")
        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: true, activeServerID: "srv-b"))
        XCTAssertEqual(queue.consumeIfReady(isAuthenticated: true, isLocked: false, activeServerID: "srv-b"), link)
        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: false, activeServerID: "srv-b"))
    }

    @MainActor
    func testCrossServerDeepLinkUnauthCancelClearsPendingTarget() {
        let queue = PendingIntentQueue()
        let link = ParsedDeepLink(target: .subscriptionDetail(id: "sub-shared-1"), serverID: "srv-b")
        queue.retainAfterSwitchConfirmation(link, expectedServerID: "srv-b")
        XCTAssertNil(queue.consumeIfReady(isAuthenticated: false, isLocked: false, activeServerID: nil))
        queue.cancelPendingTarget()
        XCTAssertNil(queue.pending)
        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: false, activeServerID: "srv-b"))
    }

    @MainActor
    func testLockControllerMasksImmediatelyOnInactiveAndEnforcesFiveSecondRule() {
        let controller = AppLockController(backgroundGraceSeconds: 5.0)
        let t0 = Date(timeIntervalSince1970: 1_000)

        controller.handleScenePhase(.inactive, isAuthenticated: true, lockEnabled: true, now: t0)
        XCTAssertTrue(controller.isPrivacyCurtainVisible, "Must mask immediately on inactive")
        XCTAssertFalse(controller.isLocked)

        controller.handleScenePhase(.background, isAuthenticated: true, lockEnabled: true, now: t0)
        controller.handleScenePhase(.active, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(3))
        XCTAssertFalse(controller.isLocked)
        XCTAssertFalse(controller.isPrivacyCurtainVisible)

        controller.handleScenePhase(.background, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(10))
        controller.handleScenePhase(.active, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(16))
        XCTAssertTrue(controller.isLocked, "Background > 5s must require authentication")
        XCTAssertTrue(controller.isPrivacyCurtainVisible)
    }

    @MainActor
    func testLockControllerMaintainsMaskUntilLogoutCompletesAndBindsAuthToSessionStamp() async {
        final class SlowBio: BiometricAuthAdapter, @unchecked Sendable {
            let contBox = NSLock()
            var cont: CheckedContinuation<BiometricResult, Never>?
            func isAvailable() -> Bool { true }
            func authenticate(reason: String) async -> BiometricResult {
                await withCheckedContinuation { c in
                    contBox.lock(); cont = c; contBox.unlock()
                }
            }
            func finish(_ r: BiometricResult) {
                contBox.lock(); let c = cont; cont = nil; contBox.unlock()
                c?.resume(returning: r)
            }
        }

        let controller = AppLockController()
        controller.onColdLaunch(lockEnabled: true)
        let stampA = SessionStamp(serverID: "srv-a", epoch: 1)
        let stampB = SessionStamp(serverID: "srv-b", epoch: 2)
        var current: SessionStamp? = stampA
        let bio = SlowBio()

        let unlockTask = Task {
            await controller.unlock(expectedStamp: stampA, currentStamp: { current }, adapter: bio)
        }
        try? await Task.sleep(nanoseconds: 30_000_000)
        current = stampB // Session switched mid-authentication!
        bio.finish(.success)
        let ok = await unlockTask.value
        XCTAssertFalse(ok, "Auth success bound to stale stamp must NOT unlock new session")
        XCTAssertTrue(controller.isLocked)

        var sawCurtainDuringLogout = false
        await controller.performLockedLogout {
            sawCurtainDuringLogout = controller.isPrivacyCurtainVisible && controller.isLoggingOut
        }
        XCTAssertTrue(sawCurtainDuringLogout, "Privacy curtain MUST stay up until async logout finishes")
        XCTAssertFalse(controller.isLocked)
        XCTAssertFalse(controller.isPrivacyCurtainVisible)
    }

    @MainActor
    func testAutoUnlockFiresOncePerEpisodeAndCancelEntersRetryWithoutLoop() async {
        let controller = AppLockController(backgroundGraceSeconds: 5.0)
        let stamp = SessionStamp(serverID: "srv-a", epoch: 1)
        let cancelBio = FakeBiometricAdapter(available: true, result: .cancelled("身份验证已取消，请重试"))

        // Order 1: session ready before scene becomes active
        controller.onColdLaunch(lockEnabled: true)
        let beforeActive = await controller.requestAutomaticUnlockIfNeeded(
            isSceneActive: false,
            isAuthenticated: true,
            lockEnabled: true,
            expectedStamp: stamp,
            currentStamp: { stamp },
            adapter: cancelBio
        )
        XCTAssertFalse(beforeActive)
        XCTAssertEqual(controller.authCallCount, 0)

        let autoResult = await controller.requestAutomaticUnlockIfNeeded(
            isSceneActive: true,
            isAuthenticated: true,
            lockEnabled: true,
            expectedStamp: stamp,
            currentStamp: { stamp },
            adapter: cancelBio
        )
        XCTAssertFalse(autoResult)
        XCTAssertEqual(controller.authCallCount, 1)
        XCTAssertTrue(controller.isLocked)
        XCTAssertTrue(controller.isRetryRequired)
        XCTAssertEqual(controller.lockMessage, "身份验证已取消，请重试")

        // Repeated scene/session callbacks must NOT auto-retrigger the same episode
        let secondAuto = await controller.requestAutomaticUnlockIfNeeded(
            isSceneActive: true,
            isAuthenticated: true,
            lockEnabled: true,
            expectedStamp: stamp,
            currentStamp: { stamp },
            adapter: cancelBio
        )
        XCTAssertFalse(secondAuto)
        XCTAssertEqual(controller.authCallCount, 1)

        // Manual retry succeeds
        let ok = await controller.unlock(
            expectedStamp: stamp,
            currentStamp: { stamp },
            adapter: FakeBiometricAdapter(available: true, result: .success)
        )
        XCTAssertTrue(ok)
        XCTAssertEqual(controller.authCallCount, 2)
        XCTAssertFalse(controller.isLocked)
        XCTAssertFalse(controller.isRetryRequired)
    }

    @MainActor
    func testPrivacyCurtainAlwaysActiveAndStrictFiveSecondBoundary() {
        let controller = AppLockController(backgroundGraceSeconds: 5.0)
        let sceneA = UUID()
        let t0 = Date(timeIntervalSince1970: 2_000)

        // Even when lock is disabled and user is unauthenticated, inactive/background masks preview
        controller.handleScenePhase(.inactive, sceneID: sceneA, isAuthenticated: false, lockEnabled: false, now: t0)
        XCTAssertTrue(controller.isCurtainVisible(for: sceneA))
        XCTAssertFalse(controller.isLocked)
        controller.handleScenePhase(.active, sceneID: sceneA, isAuthenticated: false, lockEnabled: false, now: t0.addingTimeInterval(10))
        XCTAssertFalse(controller.isCurtainVisible(for: sceneA))
        XCTAssertFalse(controller.isLocked)

        // Strictly > 5.000s rule: exactly 5.000s stays unlocked, 5.001s re-locks with new episode
        controller.handleScenePhase(.active, sceneID: sceneA, isAuthenticated: true, lockEnabled: true, now: t0)
        let epBefore = controller.lockEpisode
        controller.handleScenePhase(.inactive, sceneID: sceneA, isAuthenticated: true, lockEnabled: true, now: t0)
        // .inactive must NOT start the 5s timer
        controller.handleScenePhase(.active, sceneID: sceneA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(30))
        XCTAssertFalse(controller.isLocked)

        controller.handleScenePhase(.background, sceneID: sceneA, isAuthenticated: true, lockEnabled: true, now: t0)
        controller.handleScenePhase(.active, sceneID: sceneA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(5.0))
        XCTAssertFalse(controller.isLocked, "Exactly 5.000s in background must stay unlocked")

        controller.handleScenePhase(.background, sceneID: sceneA, isAuthenticated: true, lockEnabled: true, now: t0)
        controller.handleScenePhase(.active, sceneID: sceneA, isAuthenticated: true, lockEnabled: true, now: t0.addingTimeInterval(5.001))
        XCTAssertTrue(controller.isLocked, "5.001s in background must lock")
        XCTAssertEqual(controller.lockEpisode, epBefore + 1)
    }

    @MainActor
    func testBackgroundDuringInFlightAuthInvalidatesStaleSuccess() async {
        final class DelayedBio: BiometricAuthAdapter, @unchecked Sendable {
            let lock = NSLock()
            var cont: CheckedContinuation<BiometricResult, Never>?
            func isAvailable() -> Bool { true }
            func authenticate(reason: String) async -> BiometricResult {
                await withCheckedContinuation { c in
                    lock.lock(); cont = c; lock.unlock()
                }
            }
            func finish(_ r: BiometricResult) {
                lock.lock(); let c = cont; cont = nil; lock.unlock()
                c?.resume(returning: r)
            }
        }

        let controller = AppLockController()
        let scene = UUID()
        let stamp = SessionStamp(serverID: "srv-a", epoch: 1)
        let bio = DelayedBio()
        let now = Date(timeIntervalSince1970: 5_000)

        controller.onColdLaunch(lockEnabled: true)
        controller.handleScenePhase(.active, sceneID: scene, isAuthenticated: true, lockEnabled: true, now: now)

        let task = Task {
            await controller.requestAutomaticUnlockIfNeeded(
                isSceneActive: true,
                isAuthenticated: true,
                lockEnabled: true,
                expectedStamp: stamp,
                currentStamp: { stamp },
                adapter: bio
            )
        }
        try? await Task.sleep(nanoseconds: 25_000_000)
        // Truly entering background invalidates the pending auth attempt
        controller.handleScenePhase(.background, sceneID: scene, isAuthenticated: true, lockEnabled: true, now: now.addingTimeInterval(1))
        bio.finish(.success)
        let result = await task.value
        XCTAssertFalse(result, "Stale auth success after entering background must NOT unlock")
        XCTAssertTrue(controller.isLocked)
        XCTAssertNil(controller.autoAttemptedEpisode)
    }
}
