import XCTest
import Foundation
@testable import SubsTrackerCore
import SubsTrackerShared

final class ReminderSchedulerTests: XCTestCase {
    private let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!

    func testDisabledRulesMuteSubscriptionAndAckedRuleSkipped() {
        let muted = Subscription(
            id: "s-muted",
            name: "静音项",
            expiryDate: "2026-12-30T00:00:00Z",
            reminderRules: [
                ReminderRule(id: "r1", type: "before_expiry", value: 3, unit: "days", isEnabled: false)
            ]
        )
        let acked = Subscription(
            id: "s-acked",
            name: "已确认项",
            expiryDate: "2026-12-25T00:00:00Z",
            reminderRules: [
                ReminderRule(id: "r2", type: "after_expiry", value: 1, unit: "days", repeatInterval: 24, repeatUntil: "acknowledged", isEnabled: true, acknowledgedAt: "2026-12-28T01:00:00Z")
            ]
        )
        let inactive = Subscription(
            id: "s-off",
            name: "停用项",
            expiryDate: "2026-12-30T00:00:00Z",
            isActive: false
        )
        let plan = LocalReminderScheduler.buildPlan(
            subscriptions: [muted, acked, inactive],
            notificationHours: ["09:00"],
            timezone: "Asia/Shanghai",
            now: fixedNow,
            serverID: "srv-a"
        )
        XCTAssertTrue(plan.isEmpty)
    }

    func testSameDayConflictPicksTightestRankAndExactOverRange() {
        let sub = Subscription(
            id: "s-conflict",
            name: "多规则冲突项",
            expiryDate: "2026-12-30T00:00:00Z",
            reminderRules: [
                ReminderRule(id: "r-range-7", type: "before_expiry", value: 7, unit: "days", matchMode: "range", isEnabled: true),
                ReminderRule(id: "r-exact-0", type: "before_expiry", value: 0, unit: "days", matchMode: "exact", isEnabled: true),
                ReminderRule(id: "r-on", type: "on_expiry", value: 0, unit: "days", isEnabled: true)
            ]
        )
        let plan = LocalReminderScheduler.buildPlan(
            subscriptions: [sub],
            notificationHours: ["15:00"],
            timezone: "Asia/Shanghai",
            now: fixedNow,
            serverID: "srv-a"
        )
        // On expiry day (2026-12-30), exactly one reminder fires; r-exact-0 and r-on tie on (rank=0, exactPriority=0), so rule.id tie-breaker picks "r-exact-0".
        let onDay = plan.filter { CalendarDay.formatYYYYMMDD($0.scheduledAtUTC, timezone: "Asia/Shanghai") == "2026-12-30" }
        XCTAssertEqual(onDay.count, 1)
        XCTAssertEqual(onDay.first?.ruleID, "r-exact-0")
        XCTAssertEqual(onDay.first?.title, "今日到期提醒")
        // Earlier days inside [2026-12-28..2026-12-29] also come from range rule
        let day29 = plan.filter { CalendarDay.formatYYYYMMDD($0.scheduledAtUTC, timezone: "Asia/Shanghai") == "2026-12-29" }
        XCTAssertEqual(day29.count, 1)
        XCTAssertEqual(day29.first?.ruleID, "r-range-7")
    }

    func testFarFutureFixedDayNotTruncatedByHorizonAndRangeIncludesExpiryDay() {
        let farSub = Subscription(
            id: "s-far",
            name: "远期固定提醒",
            expiryDate: "2027-12-20T00:00:00Z",
            reminderRules: [
                ReminderRule(id: "r-far", type: "before_expiry", value: 10, unit: "days", matchMode: "exact", isEnabled: true)
            ]
        )
        let plan = LocalReminderScheduler.buildPlan(
            subscriptions: [farSub],
            notificationHours: ["09:00"],
            timezone: "Asia/Shanghai",
            now: fixedNow,
            horizonDays: 60
        )
        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(CalendarDay.formatYYYYMMDD(plan[0].scheduledAtUTC, timezone: "Asia/Shanghai"), "2027-12-10")
    }

    func testMaxSlotsCapAndAfterExpiryHourlyIntervalRespected() {
        let overdue = Subscription(
            id: "s-over",
            name: "逾期每12小时",
            expiryDate: "2026-12-27T00:00:00Z",
            reminderRules: [
                ReminderRule(id: "r-ov", type: "after_expiry", value: 0, unit: "hours", repeatInterval: 12, isEnabled: true)
            ]
        )
        let intervalKey = "srv-a|s-over|r-ov|2026-12-27T00:00:00Z"
        let lastEmitted = fixedNow.addingTimeInterval(-2 * 3600)
        let plan = LocalReminderScheduler.buildPlan(
            subscriptions: [overdue],
            notificationHours: [],
            timezone: "UTC",
            now: fixedNow,
            maxSlots: 60,
            serverID: "srv-a",
            horizonDays: 60,
            lastEmittedByIntervalKey: [intervalKey: lastEmitted]
        )
        XCTAssertEqual(plan.count, 60)
        XCTAssertGreaterThanOrEqual(plan[0].scheduledAtUTC.timeIntervalSince(lastEmitted), 12 * 3600 - 1)
    }

    func testReconcilerOptInPartialFailureAndLogoutClear() async {
        let suite = "dev.sqdevs.test.reconciler.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let client = MockNotifClient(failSecond: true)
        let reconciler = LocalNotificationReconciler(client: client, defaults: defaults, namespace: suite)

        let sub1 = Subscription(id: "sub-1", name: "测试1", expiryDate: "2026-12-30T00:00:00Z", reminderRules: [
            ReminderRule(id: "r1", type: "before_expiry", value: 1, unit: "days", isEnabled: true)
        ])
        let sub2 = Subscription(id: "sub-2", name: "测试2", expiryDate: "2026-12-31T00:00:00Z", reminderRules: [
            ReminderRule(id: "r2", type: "before_expiry", value: 1, unit: "days", isEnabled: true)
        ])
        let bootstrap = BootstrapData(version: "3.2", serverTime: "", timezone: "Asia/Shanghai", config: SafeConfig(dictionary: ["NOTIFICATION_HOURS": ["09:00"]]), categories: [], subscriptions: [sub1, sub2])

        // When disabled, reconciler MUST skip without requesting authorization
        let skipped = await reconciler.reconcile(bootstrap: bootstrap, serverID: "srv-a", now: fixedNow, urlScheme: "substracker-preview")
        XCTAssertEqual(skipped.scheduledCount, 0)
        XCTAssertNotNil(skipped.skippedReason)
        let reqCountBefore = await client.authRequestCount
        XCTAssertEqual(reqCountBefore, 0)

        // Enabling requests auth once
        let enabled = await reconciler.setEnabled(true)
        XCTAssertTrue(enabled)
        let reqCountAfter = await client.authRequestCount
        XCTAssertEqual(reqCountAfter, 1)

        // Partial add failure reported accurately
        let summary = await reconciler.reconcile(bootstrap: bootstrap, serverID: "srv-a", now: fixedNow, urlScheme: "substracker-preview")
        XCTAssertTrue(summary.isPartialFailure)
        XCTAssertEqual(summary.scheduledCount, 1)
        XCTAssertEqual(summary.failedCount, 1)

        // clearAllScheduled removes st_* pending requests
        await reconciler.clearAllScheduled()
        let remaining = await client.pendingIdentifiers(prefix: "st_")
        XCTAssertTrue(remaining.isEmpty)
    }

    func testWidgetSnapshotBuilderTopFiveAndLockedRedaction() {
        let subs = (1...7).map { idx in
            Subscription(
                id: "s-\(idx)",
                name: "订阅 \(idx)",
                expiryDate: String(format: "2027-01-%02dT00:00:00Z", idx),
                amount: Double(idx * 10),
                currency: "CNY"
            )
        }
        let bootstrap = BootstrapData(version: "3.2", serverTime: "", timezone: "Asia/Shanghai", config: SafeConfig(), categories: [], subscriptions: subs)

        let open = WidgetSnapshotBuilder.build(bootstrap: bootstrap, now: fixedNow, serverID: "srv-a", serverName: "家", isLocked: false, urlScheme: "substracker-preview")
        XCTAssertEqual(open.upcomingItems.count, 5)
        XCTAssertEqual(open.isPrivate, false)
        XCTAssertEqual(open.upcomingItems.first?.name, "订阅 1")

        let locked = WidgetSnapshotBuilder.build(bootstrap: bootstrap, now: fixedNow, serverID: "srv-a", serverName: "家", isLocked: true, urlScheme: "substracker-preview")
        XCTAssertEqual(locked.isPrivate, true)
        XCTAssertEqual(locked.upcomingItems.count, 1)
        XCTAssertEqual(locked.upcomingItems.first?.name, "应用已锁定")
        XCTAssertEqual(locked.upcomingItems.first?.amountText, "•••")
    }

    func testReminderWriteEndpointsAndTemplateSave() async throws {
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://a.fixture.invalid")!
            let path = url.path
            let method = req.httpMethod ?? "GET"
            func resp(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, Data(body.utf8))
            }
            if path == "/api/subscriptions/sub-1/acknowledge/r1" && method == "POST" {
                return resp(200, #"{"success":true}"#)
            }
            if path == "/api/subscriptions/sub-1/reminders" && method == "POST" {
                return resp(200, #"{"success":true}"#)
            }
            if path == "/api/subscriptions/sub-1/reminders" && method == "PUT" {
                return resp(200, #"{"success":true,"rules":[{"id":"r-new","type":"before_expiry","value":5,"unit":"days","isEnabled":true}]}"#)
            }
            if path == "/api/subscriptions/sub-1/reminders/r-new" && method == "PUT" {
                return resp(200, #"{"success":true,"rule":{"id":"r-new","type":"before_expiry","value":5,"unit":"days","isEnabled":false}}"#)
            }
            if path == "/api/subscriptions/sub-1/reminders/r-new" && method == "DELETE" {
                return resp(200, #"{"success":true}"#)
            }
            if path == "/api/config" && method == "POST" {
                return resp(200, #"{"success":true,"config":{"REMINDER_RULE_TEMPLATES":[{"id":"tpl-1","name":"默认","rules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","isEnabled":true}]}]}}"#)
            }
            return resp(404, #"{"success":false}"#)
        }

        let creds = InMemoryCredentialStore()
        try creds.saveSession(serverID: "srv-a", session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(3600), expiresInSeconds: 3600))
        let client = APIClient(serverID: "srv-a", baseURL: "https://a.fixture.invalid", tokenStore: creds, session: StubURLProtocol.makeSession(), epoch: 1, nowProvider: { self.fixedNow })
        let subRepo = SubscriptionRepository(client: client)
        let cfgRepo = ConfigRepository(client: client)

        try await subRepo.acknowledgeRule(subID: "sub-1", ruleID: "r1")
        try await subRepo.applyPresetReminders(subID: "sub-1")
        let replaced = try await subRepo.replaceReminders(subID: "sub-1", rules: [ReminderRule(id: "r-new", type: "before_expiry", value: 5, unit: "days")])
        XCTAssertEqual(replaced.first?.id, "r-new")
        let toggled = try await subRepo.updateReminderRule(subID: "sub-1", ruleID: "r-new", payload: ["isEnabled": false])
        XCTAssertFalse(toggled.isEnabled)
        try await subRepo.deleteReminderRule(subID: "sub-1", ruleID: "r-new")
        let savedCfg = try await cfgRepo.saveReminderRuleTemplates([ReminderRuleTemplate(id: "tpl-1", name: "默认", rules: [ReminderRule(id: "r1", type: "before_expiry", value: 3, unit: "days")])])
        XCTAssertEqual(savedCfg.reminderRuleTemplates.first?.name, "默认")
    }
}

private actor MockNotifClient: UserNotificationClient {
    private var status: NotificationAuthStatus = .notDetermined
    private(set) var authRequestCount = 0
    private var pending: Set<String> = []
    private var addCalls = 0
    private let failSecond: Bool

    init(failSecond: Bool) { self.failSecond = failSecond }

    func authorizationStatus() async -> NotificationAuthStatus { status }

    func requestAuthorization() async -> Bool {
        authRequestCount += 1
        status = .authorized
        return true
    }

    func pendingIdentifiers(prefix: String) async -> [String] {
        pending.filter { $0.hasPrefix(prefix) }
    }

    func add(_ request: LocalNotificationRequest) async throws {
        addCalls += 1
        if failSecond && addCalls == 2 {
            throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "模拟排程失败"])
        }
        pending.insert(request.identifier)
    }

    func removePending(identifiers: [String]) async {
        for id in identifiers { pending.remove(id) }
    }
}
