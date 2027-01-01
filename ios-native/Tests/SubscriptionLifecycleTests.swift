import Foundation
import XCTest
@testable import SubsTrackerCore

final class SubscriptionLifecycleTests: XCTestCase {
    private func fixturesURL(_ filename: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("modes")
            .appendingPathComponent(filename)
    }

    func testAll24FrozenTransitionVectors() throws {
        let data = try Data(contentsOf: fixturesURL("transitions.json"))
        let vectors = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(vectors.count, 24)

        for v in vectors {
            let id = v["id"] as? String ?? "unknown"
            let actual = SubscriptionLifecycleDecision.decideTransition(
                subscriptionMode: v["subscriptionMode"] as? String ?? "",
                expiryDay: v["expiryDay"] as? String,
                expiryAction: v["expiryAction"] as? String,
                lifecycleState: v["lifecycleState"] as? String ?? "normal",
                isActive: (v["isActive"] as? Bool) == true,
                revision: (v["revision"] as? NSNumber)?.intValue ?? 0,
                taskRevision: (v["taskRevision"] as? NSNumber)?.intValue,
                nowISO: v["now"] as? String ?? "",
                timezone: v["timezone"] as? String ?? "UTC",
                processedAt: v["processedAt"] as? String,
                purgeAt: v["purgeAt"] as? String
            )
            XCTAssertEqual(actual, v["expected"] as? String, "vector \(id)")
        }
    }

    func testCanonicalPayloadsDecodeAndRoundTripNullableFields() throws {
        let data = try Data(contentsOf: fixturesURL("payloads.json"))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let creates = try XCTUnwrap(root["create"] as? [[String: Any]])
        XCTAssertEqual(creates.count, 6)

        for item in creates {
            var dict = item
            dict["id"] = "sub-\(item["subscriptionMode"] ?? "")-\(item["expiryAction"] ?? "none")"
            let raw = try JSONSerialization.data(withJSONObject: dict)
            let sub = try JSONDecoder().decode(Subscription.self, from: raw)
            XCTAssertFalse(sub.isUnknownMode)
            if sub.isLifetime {
                XCTAssertNil(sub.parsedExpiryDate)
                XCTAssertFalse(sub.canRenew)
                XCTAssertFalse(sub.canScheduleExpiry)
                XCTAssertEqual(sub.expiryLabel, "永久有效")
                let encoded = try JSONEncoder().encode(sub)
                let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
                XCTAssertTrue(obj["expiryDate"] is NSNull)
            } else if sub.isOnce {
                XCTAssertFalse(sub.canRenew)
                XCTAssertTrue(sub.canScheduleExpiry)
            } else {
                XCTAssertTrue(sub.canRenew)
                XCTAssertTrue(sub.isRecurring)
            }
        }
    }

    func testSchedulerAndWidgetExcludeLifetimeUnknownTrashedAndExpiredOnce() throws {
        let now = ISO8601DateFormatter().date(from: "2027-01-16T02:00:00Z")!
        let rule = ReminderRule(id: "r1", type: "before_expiry", value: 3, unit: "days", matchMode: "exact")
        let subs: [Subscription] = [
            Subscription(id: "cycle-ok", name: "Cycle", subscriptionMode: "cycle", expiryDate: "2027-01-20T00:00:00Z", isActive: true, reminderRules: [rule]),
            Subscription(id: "life-1", name: "Lifetime", subscriptionMode: "lifetime", expiryDate: "", isActive: true, reminderRules: [rule]),
            Subscription(id: "once-exp", name: "Expired Once", subscriptionMode: "once", expiryDate: "2027-01-15", isActive: true, expiryAction: "keep", reminderRules: [rule]),
            Subscription(id: "once-fut", name: "Future Once", subscriptionMode: "once", expiryDate: "2027-01-18", isActive: true, expiryAction: "archive", reminderRules: [rule]),
            Subscription(id: "trashed-1", name: "Trashed", subscriptionMode: "once", expiryDate: "2027-01-20", isActive: true, lifecycleState: "trashed"),
            Subscription(id: "unknown-1", name: "FutureV9", subscriptionMode: "v99", expiryDate: "2027-01-20", isActive: true)
        ]

        let plan = LocalReminderScheduler.buildPlan(
            subscriptions: subs,
            notificationHours: ["09:00", "21:00"],
            timezone: "Asia/Shanghai",
            now: now
        )
        let plannedIDs = Set(plan.map(\.subscriptionID))
        XCTAssertTrue(plannedIDs.contains("cycle-ok"))
        XCTAssertFalse(plannedIDs.contains("life-1"))
        XCTAssertFalse(plannedIDs.contains("once-exp"))
        XCTAssertFalse(plannedIDs.contains("trashed-1"))
        XCTAssertFalse(plannedIDs.contains("unknown-1"))

        let snapshot = WidgetSnapshotBuilder.build(
            bootstrap: BootstrapData(version: "3.0.0", serverTime: "2027-01-16T02:00:00Z", timezone: "Asia/Shanghai", config: SafeConfig(), categories: [], subscriptions: subs),
            now: now
        )
        let widgetIDs = Set(snapshot.upcomingItems.map(\.id))
        XCTAssertTrue(widgetIDs.contains("cycle-ok"))
        XCTAssertTrue(widgetIDs.contains("once-fut"))
        XCTAssertFalse(widgetIDs.contains("life-1"))
        XCTAssertFalse(widgetIDs.contains("once-exp"))
        XCTAssertFalse(widgetIDs.contains("trashed-1"))
        XCTAssertFalse(widgetIDs.contains("unknown-1"))
        XCTAssertEqual(snapshot.activeCount, 5)
    }

    func testDashboardPurgedPaymentAndOnceUpcomingFlags() throws {
        let payJSON = #"{"id":"p1","name":"旧券","amount":12,"currency":"CNY","paymentDate":"2027-01-10","subscriptionPurged":true}"#.data(using: .utf8)!
        let pay = try JSONDecoder().decode(DashboardPaymentItem.self, from: payJSON)
        XCTAssertTrue(pay.subscriptionPurged)

        let upJSON = #"{"subscriptionId":"o1","name":"券","subscriptionMode":"once","canRenew":false,"renewalDate":"2027-01-15"}"#.data(using: .utf8)!
        let up = try JSONDecoder().decode(DashboardUpcomingItem.self, from: upJSON)
        XCTAssertTrue(up.isOnce)
        XCTAssertEqual(up.canRenew, false)
    }

    func testOnceAutoDeleteConfirmationMatchesServerContract() {
        let now = ISO8601DateFormatter().date(from: "2027-01-10T04:00:00Z")!
        let tz = "Asia/Shanghai"

        // 1. Create once(delete) future -> required(false, .create)
        var createDraft = SubscriptionDraft(timezone: tz, now: now)
        createDraft.name = "新券"
        createDraft.subscriptionMode = "once"
        createDraft.expiryAction = "delete"
        createDraft.startDateString = "2027-01-01"
        createDraft.expiryDateString = "2027-01-20"
        XCTAssertEqual(
            createDraft.onceAutoDeleteConfirmation(isEdit: false, editing: nil, timezone: tz, now: now),
            .required(isAlreadyExpired: false, reason: .create)
        )

        // 2. Edit cycle -> once(delete) -> required(.switchedMode)
        let cycleSub = Subscription(id: "c1", name: "月卡", subscriptionMode: "cycle", expiryDate: "2027-01-25")
        XCTAssertEqual(
            createDraft.onceAutoDeleteConfirmation(isEdit: true, editing: cycleSub, timezone: tz, now: now),
            .required(isAlreadyExpired: false, reason: .switchedMode)
        )

        // 3. Edit once(keep) -> once(delete) -> required(.switchedToDelete)
        let onceKeepSub = Subscription(id: "ok1", name: "券", subscriptionMode: "once", expiryDate: "2027-01-25", expiryAction: "keep")
        XCTAssertEqual(
            createDraft.onceAutoDeleteConfirmation(isEdit: true, editing: onceKeepSub, timezone: tz, now: now),
            .required(isAlreadyExpired: false, reason: .switchedToDelete)
        )

        // 4. Edit once(delete) unchanged expiry -> .none
        let onceDelActive = Subscription(id: "od1", name: "券", subscriptionMode: "once", expiryDate: "2027-01-20", isActive: true, expiryAction: "delete")
        XCTAssertEqual(
            createDraft.onceAutoDeleteConfirmation(isEdit: true, editing: onceDelActive, timezone: tz, now: now),
            .none
        )

        // 5. Edit once(delete) advancing expiry earlier -> required(.advancedExpiry)
        var advancedDraft = createDraft
        advancedDraft.expiryDateString = "2027-01-15"
        XCTAssertEqual(
            advancedDraft.onceAutoDeleteConfirmation(isEdit: true, editing: onceDelActive, timezone: tz, now: now),
            .required(isAlreadyExpired: false, reason: .advancedExpiry)
        )

        // 6. Edit disabled already-expired once(delete) -> active -> required(true, .reactivatedExpired)
        let disabledExpired = Subscription(id: "od2", name: "过期券", subscriptionMode: "once", expiryDate: "2027-01-05", isActive: false, expiryAction: "delete")
        var reactDraft = createDraft
        reactDraft.expiryDateString = "2027-01-05"
        reactDraft.isActive = true
        XCTAssertEqual(
            reactDraft.onceAutoDeleteConfirmation(isEdit: true, editing: disabledExpired, timezone: tz, now: now),
            .required(isAlreadyExpired: true, reason: .reactivatedExpired)
        )

        // 7. deleteConfirmed == true -> .none
        reactDraft.deleteConfirmed = true
        XCTAssertEqual(
            reactDraft.onceAutoDeleteConfirmation(isEdit: true, editing: disabledExpired, timezone: tz, now: now),
            .none
        )

        // Helper for toggle-status
        XCTAssertTrue(
            SubscriptionDraft.needsExpiredOnceReactivationConfirm(
                subscription: disabledExpired,
                nextActive: true,
                timezone: tz,
                now: now
            )
        )
        XCTAssertFalse(
            SubscriptionDraft.needsExpiredOnceReactivationConfirm(
                subscription: onceDelActive,
                nextActive: true,
                timezone: tz,
                now: now
            )
        )
    }

    func testOnceDraftValidationRejectsExpiryBeforeStartAndAfterExpiryRule() {
        let now = ISO8601DateFormatter().date(from: "2027-01-10T04:00:00Z")!
        var draft = SubscriptionDraft(timezone: "Asia/Shanghai", now: now)
        draft.name = "测试券"
        draft.subscriptionMode = "once"
        draft.startDateString = "2027-01-20"
        draft.expiryDateString = "2027-01-10"
        draft.rules = [ReminderRule(id: "r-after", type: "after_expiry", value: 1, unit: "days")]

        let errors = draft.validate()
        XCTAssertNotNil(errors["expiry"])
        XCTAssertNotNil(errors["reminderRules"])
    }

    func testHistoryQueryUsesQParamAndToggleStatusEncodesDeleteConfirmed() async throws {
        final class RequestLog: @unchecked Sendable {
            let lock = NSLock()
            var entries: [(url: URL, body: Data)] = []
        }
        let log = RequestLog()
        let testHost = "interop-\(UUID().uuidString.lowercased()).invalid"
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
            if req.url?.host == testHost, let u = req.url {
                log.lock.lock()
                log.entries.append((url: u, body: body))
                log.lock.unlock()
            }

            let payload: String
            if req.url?.path.contains("subscription-history") == true {
                payload = #"{"state":"trashed","items":[],"nextCursor":null,"retentionDays":7,"timezone":"Asia/Shanghai"}"#
            } else {
                payload = #"{"success":true}"#
            }
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, Data(payload.utf8))
        }

        let creds = InMemoryCredentialStore(initial: [
            "s1": AuthSession(token: "tok", expiresAt: Date().addingTimeInterval(3600 * 24), expiresInSeconds: 86400)
        ])
        let client = APIClient(
            serverID: "s1",
            baseURL: "https://\(testHost)",
            tokenStore: creds,
            session: StubURLProtocol.makeSession(),
            epoch: 1
        )
        let repo = SubscriptionRepository(client: client)

        _ = try await repo.listHistory(state: "trashed", query: "流媒体")
        try await repo.toggleStatus(id: "once-1", isActive: true, deleteConfirmed: true)

        log.lock.lock()
        let captured = log.entries
        log.lock.unlock()

        let histEntry = try XCTUnwrap(captured.first(where: { $0.url.path == "/api/subscription-history" }), "captured: \(captured.map(\.url.absoluteString))")
        let histItems = URLComponents(url: histEntry.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(histItems.first(where: { $0.name == "q" })?.value, "流媒体")
        XCTAssertNil(histItems.first(where: { $0.name == "query" }))

        let toggleEntry = try XCTUnwrap(captured.first(where: { $0.url.path == "/api/subscriptions/once-1/toggle-status" }), "captured: \(captured.map(\.url.absoluteString))")
        let toggleObj = try XCTUnwrap(JSONSerialization.jsonObject(with: toggleEntry.body) as? [String: Any])
        XCTAssertEqual(toggleObj["isActive"] as? Bool, true)
        XCTAssertEqual(toggleObj["deleteConfirmed"] as? Bool, true)
    }
}
