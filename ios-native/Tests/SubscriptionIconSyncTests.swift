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
            var body = req.httpBody ?? Data()
            if body.isEmpty, let stream = req.httpBodyStream {
                stream.open()
                defer { stream.close() }
                let bufferSize = 4096
                let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
                defer { buffer.deallocate() }
                while stream.hasBytesAvailable {
                    let read = stream.read(buffer, maxLength: bufferSize)
                    if read > 0 { body.append(buffer, count: read) } else { break }
                }
            }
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
        iconStore.queuePending(serverID: "srv-a", subscriptionID: "late-sub", expectedRevision: 0, icon: .symbol("heart", color: "red"), mutationID: "mut-late")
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

    func testRemoveSubscriptionClearsConfirmedPendingAndConflictsAcrossReload() {
        let store1 = SubscriptionIconStore(defaults: defaults, namespace: "del-clean")
        store1.saveConfirmed(
            serverID: "srv-a",
            subscriptionID: "sub-del",
            state: SubscriptionIconState(revision: 2, icon: .symbol("cloud", color: "blue"))
        )
        store1.queuePending(
            serverID: "srv-a",
            subscriptionID: "sub-del",
            expectedRevision: 2,
            icon: .character("云", color: "purple"),
            mutationID: "mut-del"
        )
        store1.recordConflict(
            serverID: "srv-a",
            record: IconConflictRecord(
                subscriptionID: "sub-del",
                localIcon: .symbol("heart", color: "red"),
                localMutationID: "mut-c",
                localExpectedRevision: 2,
                serverState: SubscriptionIconState(revision: 3, icon: .symbol("music", color: "green")),
                message: "冲突"
            )
        )
        // Other server with same ID must remain intact
        store1.queuePending(
            serverID: "srv-b",
            subscriptionID: "sub-del",
            expectedRevision: 1,
            icon: .symbol("tv", color: "orange"),
            mutationID: "mut-b"
        )

        store1.removeSubscription(serverID: "srv-a", subscriptionID: "sub-del")

        let store2 = SubscriptionIconStore(defaults: defaults, namespace: "del-clean")
        XCTAssertNil(store2.confirmedState(serverID: "srv-a", subscriptionID: "sub-del"))
        XCTAssertNil(store2.pendingMutation(serverID: "srv-a", subscriptionID: "sub-del"))
        XCTAssertNil(store2.conflictRecord(serverID: "srv-a", subscriptionID: "sub-del"))
        XCTAssertEqual(store2.pendingMutation(serverID: "srv-b", subscriptionID: "sub-del")?.mutationID, "mut-b")
    }

    func testDeleteHTTP400ThrowsAndGetByIDDistinguishes404And403() async throws {
        let profileStore = ProfileStore(defaults: defaults, namespace: "del-prof")
        let credStore = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "tok-a", expiresAt: Date().addingTimeInterval(86400), expiresInSeconds: 86400)
        ])
        profileStore.upsert(ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.example.invalid", username: "admin"))
        profileStore.setActiveServerID("srv-a")
        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "del-snap"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession()
        )
        await coord.restoreSession()
        guard let client = await coord.currentClient() else {
            return XCTFail("expected client")
        }
        let repo = SubscriptionRepository(client: client)

        StubURLProtocol.setHandler { req in
            if req.httpMethod == "DELETE" {
                let body = #"{"success":false,"message":"订阅不存在"}"#
                return (HTTPURLResponse(url: req.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if req.url?.path.contains("sub-404") == true {
                let body = #"{"success":false,"message":"订阅不存在"}"#
                return (HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            let body = #"{"success":false,"message":"未授权"}"#
            return (HTTPURLResponse(url: req.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }

        do {
            try await repo.delete(id: "sub-400")
            XCTFail("HTTP 400 delete must throw instead of silently succeeding")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("订阅不存在"))
        }

        do {
            _ = try await repo.getByID("sub-404")
            XCTFail("expected 404")
        } catch let e as APIError {
            XCTAssertEqual(e.statusCode, 404)
        }

        do {
            _ = try await repo.getByID("sub-403")
            XCTFail("expected 403")
        } catch let e as APIError {
            XCTAssertEqual(e.statusCode, 403)
        }
    }

    func testNetworkRecoveryMonitorAutoFlushesPendingIconsOnReconnect() async throws {
        let profileStore = ProfileStore(defaults: defaults, namespace: "net-prof")
        let credStore = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "tok-a", expiresAt: Date().addingTimeInterval(86400), expiresInSeconds: 86400)
        ])
        profileStore.upsert(ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.example.invalid", username: "admin"))
        profileStore.setActiveServerID("srv-a")

        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "net-snap"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession()
        )
        await coord.restoreSession()
        guard case .authenticated(_, let stampA) = await coord.currentStatus() else {
            return XCTFail("expected authenticated")
        }

        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var count = 0
            var triggerCount = 0
            var mutationIDs: [String] = []
        }
        let box = Box()

        StubURLProtocol.setHandler { req in
            var body = req.httpBody ?? Data()
            if body.isEmpty, let stream = req.httpBodyStream {
                stream.open()
                defer { stream.close() }
                let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
                defer { buffer.deallocate() }
                while stream.hasBytesAvailable {
                    let read = stream.read(buffer, maxLength: 4096)
                    if read > 0 { body.append(buffer, count: read) } else { break }
                }
            }
            if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
               let mid = obj["mutationId"] as? String {
                box.lock.lock()
                box.count += 1
                box.mutationIDs.append(mid)
                box.lock.unlock()
            }
            let res = #"{"success":true,"iconState":{"revision":2,"icon":{"v":1,"mode":"symbol","value":"cloud","color":"blue"}}}"#
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(res.utf8))
        }

        let iconStore = SubscriptionIconStore(defaults: defaults, namespace: "net-icon")
        let monitor = NetworkRecoveryMonitor()
        let flushed = expectation(description: "auto flush triggered on reconnect")

        monitor.setCallbackForTesting {
            box.lock.lock()
            box.triggerCount += 1
            box.lock.unlock()
            Task { @MainActor in
                _ = await iconStore.flushPending(stamp: stampA, coordinator: coord, supportsRemote: true)
                flushed.fulfill()
            }
        }

        // Initial satisfied state must NOT trigger a spurious flush
        monitor.processPathSatisfaction(true)
        XCTAssertEqual(box.triggerCount, 0)

        // Go offline and queue a pending icon mutation
        monitor.processPathSatisfaction(false)
        iconStore.queuePending(
            serverID: "srv-a",
            subscriptionID: "sub-net",
            expectedRevision: 1,
            icon: .symbol("cloud", color: "blue"),
            mutationID: "mut-ios-net-1"
        )
        XCTAssertEqual(box.triggerCount, 0)
        XCTAssertNotNil(iconStore.pendingMutation(serverID: "srv-a", subscriptionID: "sub-net"))

        // Regain network -> must automatically flush pending icon mutation
        monitor.processPathSatisfaction(true)
        await fulfillment(of: [flushed], timeout: 5.0)

        XCTAssertEqual(box.triggerCount, 1)
        XCTAssertEqual(box.count, 1)
        XCTAssertEqual(box.mutationIDs, ["mut-ios-net-1"])
        XCTAssertNil(iconStore.pendingMutation(serverID: "srv-a", subscriptionID: "sub-net"))
        XCTAssertEqual(iconStore.confirmedState(serverID: "srv-a", subscriptionID: "sub-net")?.revision, 2)
    }

    func testCrossInstanceIconCleanupOnRemovePreservesOnSwitch() async {
        let profileStore = ProfileStore(defaults: defaults, namespace: "prof-clean")
        let credStore = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "tok-a", expiresAt: Date().addingTimeInterval(3600 * 24), expiresInSeconds: 86400),
            "srv-b": AuthSession(token: "tok-b", expiresAt: Date().addingTimeInterval(3600 * 24), expiresInSeconds: 86400)
        ])
        let srvA = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.example.invalid", username: "admin")
        let srvB = ServerProfile(id: "srv-b", name: "B", baseUrl: "https://b.example.invalid", username: "admin")
        profileStore.upsert(srvA)
        profileStore.upsert(srvB)
        profileStore.setActiveServerID("srv-a")

        let iconStore = SubscriptionIconStore(defaults: defaults, namespace: "clean-icon")
        iconStore.queuePending(serverID: "srv-a", subscriptionID: "s1", expectedRevision: 0, icon: .symbol("cloud", color: "blue"), mutationID: "m-a")
        iconStore.queuePending(serverID: "srv-b", subscriptionID: "s1", expectedRevision: 0, icon: .symbol("music", color: "green"), mutationID: "m-b")

        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: SnapshotStore(defaults: defaults, namespace: "snap-clean"),
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession(),
            iconCleaner: iconStore
        )
        await coord.restoreSession()

        // Switching servers MUST preserve srv-a pending icon queue
        await coord.switchServer(to: srvB)
        XCTAssertNotNil(iconStore.pendingMutation(serverID: "srv-a", subscriptionID: "s1"))
        XCTAssertNotNil(iconStore.pendingMutation(serverID: "srv-b", subscriptionID: "s1"))

        // Removing srv-a MUST wipe srv-a icon data while leaving srv-b untouched
        await coord.removeServer(id: "srv-a")
        XCTAssertNil(iconStore.pendingMutation(serverID: "srv-a", subscriptionID: "s1"))
        XCTAssertNotNil(iconStore.pendingMutation(serverID: "srv-b", subscriptionID: "s1"))
    }
}
