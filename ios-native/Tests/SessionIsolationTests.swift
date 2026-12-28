import Foundation
import XCTest
@testable import SubsTrackerCore

final class SessionIsolationTests: XCTestCase {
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
        try await Task.sleep(nanoseconds: 350_000_000)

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
            // Simulate token rotation happening on server/client while this request is in flight.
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

        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: true))
        XCTAssertEqual(queue.consumeIfReady(isAuthenticated: true, isLocked: false), link)
        XCTAssertNil(queue.consumeIfReady(isAuthenticated: true, isLocked: false))
    }
}
