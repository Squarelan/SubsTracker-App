import Foundation
import XCTest
@testable import SubsTrackerCore

@MainActor
final class SubscriptionIconSyncTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "icon-sync-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testQueueAndConflictPersistAcrossReloadAndIsolateServers() {
        let store1 = SubscriptionIconStore(defaults: defaults, namespace: "test-icon")
        store1.queuePending(
            serverID: "srv-a",
            subscriptionID: "sub-1",
            expectedRevision: 1,
            icon: .symbol("cloud", color: "blue"),
            mutationID: "mut-a1"
        )
        store1.recordConflict(
            serverID: "srv-b",
            record: IconConflictRecord(
                subscriptionID: "sub-1",
                localIcon: .character("云", color: "purple"),
                localMutationID: "mut-b1",
                localExpectedRevision: 2,
                serverState: SubscriptionIconState(revision: 4, icon: .symbol("music", color: "green")),
                message: "冲突"
            )
        )

        // Simulate app restart with fresh store instance
        let store2 = SubscriptionIconStore(defaults: defaults, namespace: "test-icon")
        XCTAssertEqual(store2.pendingMutation(serverID: "srv-a", subscriptionID: "sub-1")?.mutationID, "mut-a1")
        XCTAssertNil(store2.pendingMutation(serverID: "srv-b", subscriptionID: "sub-1"))
        XCTAssertEqual(store2.conflictRecord(serverID: "srv-b", subscriptionID: "sub-1")?.serverState?.revision, 4)
        XCTAssertNil(store2.conflictRecord(serverID: "srv-a", subscriptionID: "sub-1"))

        store2.resolveConflictAcceptServer(serverID: "srv-b", subscriptionID: "sub-1")
        XCTAssertNil(store2.conflictRecord(serverID: "srv-b", subscriptionID: "sub-1"))
        XCTAssertEqual(store2.confirmedState(serverID: "srv-b", subscriptionID: "sub-1")?.revision, 4)
    }

    func testFlushPendingReplaysMutationIDHandles409AndAbortsOnServerSwitch() async throws {
        let profileStore = ProfileStore(defaults: defaults, namespace: "prof")
        let credStore = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "tok-a", expiresAt: Date().addingTimeInterval(3600 * 24 * 30), expiresInSeconds: 2_592_000),
            "srv-b": AuthSession(token: "tok-b", expiresAt: Date().addingTimeInterval(3600 * 24 * 30), expiresInSeconds: 2_592_000)
        ])
        let srvA = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.example.invalid", username: "admin")
        let srvB = ServerProfile(id: "srv-b", name: "B", baseUrl: "https://b.example.invalid", username: "admin")
        profileStore.upsert(srvA)
        profileStore.upsert(srvB)
        profileStore.setActiveServerID("srv-a")

        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "snap"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession()
        )
        await coord.restoreSession()
        guard case .authenticated(_, let stampA) = await coord.currentStatus() else {
            return XCTFail("expected authenticated")
        }

        final class Captured: @unchecked Sendable {
            let lock = NSLock()
            var seen: [String: String] = [:]
        }
        let captured = Captured()

        StubURLProtocol.setHandler { req in
            let body = req.httpBody ?? Data()
            if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               let mid = obj["mutationId"] as? String {
                captured.lock.lock()
                captured.seen[req.url?.path ?? ""] = mid
                captured.lock.unlock()
            }
            if req.url?.path.contains("ok-sub") == true {
                let res = #"{"success":true,"iconState":{"revision":2,"icon":{"v":1,"mode":"symbol","value":"cloud","color":"blue"}}}"#
                return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(res.utf8))
            }
            let conflict = #"{"success":false,"code":"revision_conflict","message":"conflict","iconState":{"revision":5,"icon":{"v":1,"mode":"symbol","value":"music","color":"green"}}}"#
            return (HTTPURLResponse(url: req.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!, Data(conflict.utf8))
        }

        let iconStore = SubscriptionIconStore(defaults: defaults, namespace: "flush")
        iconStore.queuePending(serverID: "srv-a", subscriptionID: "ok-sub", expectedRevision: 1, icon: .symbol("cloud", color: "blue"), mutationID: "mut-ok")
        iconStore.queuePending(serverID: "srv-a", subscriptionID: "c-sub", expectedRevision: 1, icon: .character("云", color: "purple"), mutationID: "mut-409")

        let summary = await iconStore.flushPending(stamp: stampA, coordinator: coord, supportsRemote: true)
        XCTAssertEqual(summary.applied, 1)
        XCTAssertEqual(summary.conflicts, 1)
        XCTAssertEqual(summary.failed, 0)
        XCTAssertEqual(captured.seen["/api/subscriptions/ok-sub/icon"], "mut-ok")
        XCTAssertEqual(captured.seen["/api/subscriptions/c-sub/icon"], "mut-409")
        XCTAssertNil(iconStore.pendingMutation(serverID: "srv-a", subscriptionID: "c-sub"))
        XCTAssertEqual(iconStore.conflictRecord(serverID: "srv-a", subscriptionID: "c-sub")?.serverState?.revision, 5)

        // Switching servers mid-flush must abort cleanly
        iconStore.queuePending(serverID: "srv-a", subscriptionID: "late-sub", expectedRevision: 0, icon: .symbol("star", color: "red"), mutationID: "mut-late")
        StubURLProtocol.setHandler { req in
            let sem = DispatchSemaphore(value: 0)
            Task {
                await coord.switchServer(to: srvB)
                sem.signal()
            }
            sem.wait()
            let res = #"{"success":true,"iconState":{"revision":1,"icon":{"v":1,"mode":"symbol","value":"card","color":"gray"}}}"#
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(res.utf8))
        }
        let aborted = await iconStore.flushPending(stamp: stampA, coordinator: coord, supportsRemote: true)
        XCTAssertTrue(aborted.skipped)
        XCTAssertNil(iconStore.confirmedState(serverID: "srv-a", subscriptionID: "late-sub"))
        XCTAssertNotNil(iconStore.pendingMutation(serverID: "srv-a", subscriptionID: "late-sub"))
    }
}
