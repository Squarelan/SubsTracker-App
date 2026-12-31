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
}
