import Foundation
import XCTest
@testable import SubsTrackerCore

private func makeBootstrap(version: String, subID: String, name: String) -> BootstrapData {
    let json = """
    {"version":"\(version)","serverTime":"2026-12-28T05:00:00Z","timezone":"Asia/Shanghai","config":{"ADMIN_USERNAME":"demo","TIMEZONE":"Asia/Shanghai","SHOW_LUNAR":false},"categories":["云服务"],"subscriptions":[{"id":"\(subID)","name":"\(name)","subscriptionMode":"cycle","customType":"云存储","category":"云服务","expiryDate":"2027-01-05T00:00:00Z","periodValue":1,"periodUnit":"month","notes":"","amount":10.0,"currency":"CNY","isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}]}
    """
    return try! JSONDecoder().decode(BootstrapData.self, from: Data(json.utf8))
}

/// Deliberately ignores `Task.isCancelled` so tests prove persistence/commit gating does NOT rely
/// on cooperative cancellation.
private final class ControlledBootstrapFetcher: BootstrapFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [Int: CheckedContinuation<BootstrapData, Error>] = [:]
    private var waiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var startedCount = 0

    func fetchBootstrap(client: APIClient) async throws -> BootstrapData {
        let index: Int = lock.withLock {
            startedCount += 1
            return startedCount
        }
        return try await withCheckedThrowingContinuation { cont in
            lock.withLock {
                continuations[index] = cont
                if let waiter = waiters.removeValue(forKey: index) {
                    waiter.resume()
                }
            }
        }
    }

    func waitUntilStarted(_ index: Int) async {
        await withCheckedContinuation { cont in
            lock.withLock {
                if continuations[index] != nil {
                    cont.resume()
                } else {
                    waiters[index] = cont
                }
            }
        }
    }

    func complete(_ index: Int, with data: BootstrapData) {
        let cont = lock.withLock { continuations.removeValue(forKey: index) }
        cont?.resume(returning: data)
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}

final class BootstrapPersistenceTests: XCTestCase {
    private func makeHarness(suite: String) -> (UserDefaults, ProfileStore, InMemoryCredentialStore, SnapshotStore, SessionCoordinator, ServerProfile, ServerProfile) {
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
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
        let valid = AuthSession(token: "t", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30)
        try! credStore.saveSession(serverID: "srv-a", session: valid)
        try! credStore.saveSession(serverID: "srv-b", session: valid)
        return (defaults, profileStore, credStore, snapStore, coord, srvA, srvB)
    }

    @MainActor
    func testSlowRequest1DoesNotOverwriteFastRequest2OnDiskOrMemory() async throws {
        let suite = "bp-race-\(UUID().uuidString)"
        let (defaults, _, _, snapStore, coord, _, _) = makeHarness(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        await coord.restoreSession()
        guard case .authenticated(_, let stamp) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated")
        }

        let fetcher = ControlledBootstrapFetcher()
        let store = BootstrapStore(fetcher: fetcher)
        let fixedNow = Date(timeIntervalSince1970: 1_798_000_000)
        store.bind(stamp: stamp, coordinator: coord, snapshotStore: snapStore, nowProvider: { fixedNow }, autoRefresh: false)

        let task1 = store.refresh(coordinator: coord, snapshotStore: snapStore, nowProvider: { fixedNow })
        await fetcher.waitUntilStarted(1)

        let task2 = store.refresh(coordinator: coord, snapshotStore: snapStore, nowProvider: { fixedNow.addingTimeInterval(10) })
        await fetcher.waitUntilStarted(2)

        // Complete request 2 FIRST, then slow request 1 (fetcher ignores Task.isCancelled).
        fetcher.complete(2, with: makeBootstrap(version: "2.0", subID: "sub-shared-1", name: "Fresh-2"))
        await task2?.value

        fetcher.complete(1, with: makeBootstrap(version: "1.0", subID: "sub-shared-1", name: "Stale-1"))
        await task1?.value

        XCTAssertEqual(store.data?.subscriptions.first?.name, "Fresh-2")
        // Re-read offline snapshot from disk to prove stale request 1 never wrote SnapshotStore.
        let cached = snapStore.loadBootstrap(serverID: "srv-a")
        XCTAssertEqual(cached?.data.subscriptions.first?.name, "Fresh-2")
        XCTAssertEqual(cached?.data.version, "2.0")
    }

    @MainActor
    func testLogoutClearsCacheAndRejectsLateReturningRequest1() async throws {
        let suite = "bp-logout-\(UUID().uuidString)"
        let (defaults, _, _, snapStore, coord, _, _) = makeHarness(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        StubURLProtocol.setHandler { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"success":true}"#.utf8))
        }

        await coord.restoreSession()
        guard case .authenticated(_, let stamp) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated")
        }

        snapStore.saveBootstrap(serverID: "srv-a", data: makeBootstrap(version: "0.9", subID: "sub-shared-1", name: "OldCached"))
        let fetcher = ControlledBootstrapFetcher()
        let store = BootstrapStore(fetcher: fetcher)
        store.bind(stamp: stamp, coordinator: coord, snapshotStore: snapStore, nowProvider: { Date() }, autoRefresh: false)

        let task1 = store.refresh(coordinator: coord, snapshotStore: snapStore, nowProvider: { Date() })
        await fetcher.waitUntilStarted(1)

        await coord.logout()
        XCTAssertNil(snapStore.loadBootstrap(serverID: "srv-a"), "Logout must clear disk snapshot")

        fetcher.complete(1, with: makeBootstrap(version: "1.0", subID: "sub-shared-1", name: "GhostAfterLogout"))
        await task1?.value

        XCTAssertNil(snapStore.loadBootstrap(serverID: "srv-a"), "Late response after logout must NEVER rewrite SnapshotStore")
    }

    @MainActor
    func testRemoveServerAndReloginRejectsPreRemovalRequest1() async throws {
        let suite = "bp-remove-\(UUID().uuidString)"
        let (defaults, profileStore, credStore, snapStore, coord, srvA, _) = makeHarness(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        await coord.restoreSession()
        guard case .authenticated(_, let stampBefore) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated")
        }

        let fetcher = ControlledBootstrapFetcher()
        let store = BootstrapStore(fetcher: fetcher)
        store.bind(stamp: stampBefore, coordinator: coord, snapshotStore: snapStore, nowProvider: { Date() }, autoRefresh: false)

        let staleTask = store.refresh(coordinator: coord, snapshotStore: snapStore, nowProvider: { Date() })
        await fetcher.waitUntilStarted(1)

        await coord.removeServer(id: "srv-a")
        XCTAssertNil(snapStore.loadBootstrap(serverID: "srv-a"))

        // Re-add server A with same ID and login again (new epoch).
        profileStore.upsert(srvA)
        profileStore.setActiveServerID(srvA.id)
        try credStore.saveSession(serverID: srvA.id, session: AuthSession(token: "relogin-token", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))
        await coord.switchServer(to: srvA)
        guard case .authenticated(_, let stampAfter) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated after relogin")
        }
        XCTAssertNotEqual(stampBefore, stampAfter)

        fetcher.complete(1, with: makeBootstrap(version: "old", subID: "sub-shared-1", name: "PreRemovalA"))
        await staleTask?.value

        XCTAssertNil(snapStore.loadBootstrap(serverID: "srv-a"), "Pre-removal response must not pollute re-logged-in server A cache")
    }

    @MainActor
    func testSwitchAToBToASameIDRejectsStaleEpochARequest() async throws {
        let suite = "bp-aba-\(UUID().uuidString)"
        let (defaults, _, _, snapStore, coord, srvA, srvB) = makeHarness(suite: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        await coord.restoreSession()
        guard case .authenticated(_, let stampA1) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated A1")
        }

        let fetcher = ControlledBootstrapFetcher()
        let store = BootstrapStore(fetcher: fetcher)
        store.bind(stamp: stampA1, coordinator: coord, snapshotStore: snapStore, nowProvider: { Date() }, autoRefresh: false)

        let taskA1 = store.refresh(coordinator: coord, snapshotStore: snapStore, nowProvider: { Date() })
        await fetcher.waitUntilStarted(1)

        await coord.switchServer(to: srvB)
        await coord.switchServer(to: srvA)
        guard case .authenticated(_, let stampA2) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated A2")
        }
        XCTAssertNotEqual(stampA1, stampA2)

        fetcher.complete(1, with: makeBootstrap(version: "stale-a1", subID: "sub-shared-1", name: "Stale-A1"))
        await taskA1?.value

        XCTAssertNil(snapStore.loadBootstrap(serverID: "srv-a"), "Old epoch A request must be rejected after A->B->A")
        let directCommit = await coord.commitBootstrap(makeBootstrap(version: "stale-direct", subID: "sub-shared-1", name: "DirectStale"), for: stampA1, requestSeq: 99, now: Date())
        XCTAssertFalse(directCommit)
    }
}
