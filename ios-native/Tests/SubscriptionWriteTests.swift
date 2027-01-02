import Foundation
import XCTest
@testable import SubsTrackerCore

final class SubscriptionWriteTests: XCTestCase {
    func testEditLoadsIndependentRulesAndRejectsMissingOrFailedResponse() async throws {
        let store = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "tok", expiresAt: Date().addingTimeInterval(86400), expiresInSeconds: 86400)
        ])
        StubURLProtocol.setHandler { request in
            let url = request.url!
            let json: String
            switch url.path {
            case "/api/subscriptions/sub-1": json = #"{"id":"sub-1","name":"测试","expiryDate":"2027-02-01"}"#
            case "/api/subscriptions/sub-1/reminders": json = #"{"success":true,"rules":[{"id":"r1","value":2,"unit":"hours","isEnabled":false}]}"#
            case "/api/subscriptions/empty/reminders": json = #"{"rules":[]}"#
            case "/api/subscriptions/rejected/reminders": json = #"{"success":false,"rules":[]}"#
            default: json = #"{"success":true}"#
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        defer { StubURLProtocol.setHandler(nil) }
        let client = APIClient(serverID: "srv-a", baseURL: "https://a.fixture.invalid", tokenStore: store, session: StubURLProtocol.makeSession())
        let repo = SubscriptionRepository(client: client)
        let sub = try await repo.getForEditing("sub-1")
        var draft = SubscriptionDraft(editingSubscription: sub)
        draft.name = "只修改名称"
        XCTAssertEqual(draft.toPayload().reminderRules, [ReminderRule(id: "r1", type: "before_expiry", value: 2, unit: "hours", isEnabled: false)])
        let empty = try await repo.getReminders(subID: "empty")
        XCTAssertTrue(empty.isEmpty)
        for id in ["rejected", "missing"] {
            do {
                _ = try await repo.getReminders(subID: id)
                XCTFail("读取失败不能当成空规则")
            } catch is APIError {}
        }
    }

    func testDraftPresetAndWebTemplates() throws {
        let config = SafeConfig(rawJSONData: Data(#"{"REMINDER_RULE_TEMPLATES":[null,{"id":"a","name":"混合","rules":[{"type":"on_expiry"},{"type":"after_expiry"}]}]}"#.utf8))
        XCTAssertTrue(config.reminderTemplateResult.incomplete)
        let template = try XCTUnwrap(config.reminderRuleTemplates.first)
        XCTAssertEqual(template.applicableRules(allowAfterExpiry: false).map(\.type), ["on_expiry"])
        XCTAssertEqual(template.applicableRules(allowAfterExpiry: true).count, 2)
        let rules = SubscriptionDraft.cloneReminderRulesFresh(ReminderRuleTemplate.systemPreset.rules)
        XCTAssertEqual(rules.map(\.value), [7, 3, 1, 0])
        XCTAssertEqual(rules.last?.type, "on_expiry")
        XCTAssertEqual(Set(rules.map(\.id)).count, 4)
    }

    func testDisplayDateUsesInstanceTimezoneWithoutShiftingPlainDays() {
        let zone = "Asia/Shanghai"
        XCTAssertEqual(CalendarDay.displayDate("2026-12-26T12:19:35.388Z", timezone: zone), "2026-12-26")
        XCTAssertEqual(CalendarDay.displayDate("2026-04-10T16:00:58.981Z", timezone: zone, includeTime: true), "2026-04-11 00:00")
        XCTAssertEqual(CalendarDay.displayDate("2026-04-10", timezone: "America/Los_Angeles", includeTime: true), "2026-04-10")
        XCTAssertEqual(CalendarDay.displayDate("2026-01-01T01:30:00+08:00", timezone: "UTC", includeTime: true), "2025-12-31 17:30")
        XCTAssertEqual(CalendarDay.displayDate("bad", timezone: zone), "—")
    }

    func testExprParserArithmeticPrecedenceAndErrors() {
        XCTAssertEqual(ExprParser.evaluate("12+8").value, 20.0)
        XCTAssertEqual(ExprParser.evaluate("(15+3)×12÷2").value, 108.0)
        XCTAssertEqual(ExprParser.evaluate("10/4").formatted, "2.50")
        XCTAssertEqual(ExprParser.evaluate("0").value, 0.0)
        XCTAssertEqual(ExprParser.evaluate("-5").value, -5.0)
        XCTAssertFalse(ExprParser.evaluate("10/0").ok)
        XCTAssertFalse(ExprParser.evaluate("(1+2").ok)
        XCTAssertFalse(ExprParser.evaluate("abc").ok)
        XCTAssertFalse(ExprParser.evaluate("").ok)
    }

    func testLunarCalendarRoundtripsLeapMonthsAndBoundaries() {
        // 1900-01-31 == Lunar 1900 正月初一
        let first = LunarCalendar.solar2lunar(year: 1900, month: 1, day: 31)
        XCTAssertEqual(first?.year, 1900)
        XCTAssertEqual(first?.month, 1)
        XCTAssertEqual(first?.day, 1)
        XCTAssertEqual(LunarCalendar.lunar2solar(year: 1900, month: 1, day: 1), SolarDate(year: 1900, month: 1, day: 31))

        // Out of range rejected
        XCTAssertNil(LunarCalendar.solar2lunar(year: 1899, month: 12, day: 31))
        XCTAssertNil(LunarCalendar.solar2lunar(year: 2101, month: 1, day: 1))

        // 2023 has leap 2nd month (29 days); 2024 has no leap month
        XCTAssertEqual(LunarCalendar.leapMonth(2023), 2)
        XCTAssertEqual(LunarCalendar.leapMonth(2024), 0)
        XCTAssertNotNil(LunarCalendar.lunar2solar(year: 2023, month: 2, day: 15, isLeap: true))
        XCTAssertNil(LunarCalendar.lunar2solar(year: 2023, month: 2, day: 30, isLeap: true))
        XCTAssertNil(LunarCalendar.lunar2solar(year: 2024, month: 2, day: 1, isLeap: true))

        // 2025 has leap 6th month
        XCTAssertEqual(LunarCalendar.leapMonth(2025), 6)
        if let solar = LunarCalendar.lunar2solar(year: 2025, month: 6, day: 1, isLeap: true) {
            let back = LunarCalendar.solar2lunar(year: solar.year, month: solar.month, day: solar.day)
            XCTAssertEqual(back?.isLeap, true)
            XCTAssertEqual(back?.month, 6)
            XCTAssertEqual(back?.day, 1)
        } else {
            XCTFail("Expected valid solar date for 2025 leap 6th month")
        }

        // Clamping when adding 1 lunar year onto a leap month in a non-leap year
        if let leap = LunarCalendar.solar2lunar(year: 2023, month: 3, day: 22) {
            XCTAssertTrue(leap.isLeap)
            let nextYear = LunarCalendar.addLunarPeriod(leap, value: 1, unit: "year")
            XCTAssertEqual(nextYear?.year, 2024)
            XCTAssertEqual(nextYear?.month, 2)
            XCTAssertEqual(nextYear?.isLeap, false)
        }
    }

    func testSubscriptionDraftCloneRulesLunarAndValidation() {
        let source = Subscription(
            id: "orig-1",
            name: "iCloud+",
            subscriptionMode: "cycle",
            customType: "云存储",
            category: "云服务",
            expiryDate: "2027-01-15T00:00:00Z",
            periodValue: 1,
            periodUnit: "month",
            endOfMonth: true,
            notes: "家庭",
            amount: 21.0,
            currency: "CNY",
            paymentHistory: [PaymentRecord(id: "p1", date: "2026-12-15", amount: 21, currency: "CNY")],
            isActive: true,
            autoRenew: true,
            useLunar: false,
            reminderRules: [
                ReminderRule(id: "old-rule-1", type: "before_expiry", value: 3, unit: "days", isEnabled: false, acknowledgedAt: "2026-12-10T00:00:00Z")
            ]
        )

        let cloned = SubscriptionDraft(cloneFrom: source, timezone: "Asia/Shanghai")
        XCTAssertEqual(cloned.mode, .clone)
        XCTAssertNil(cloned.editingID)
        XCTAssertEqual(cloned.name, "iCloud+ 副本")
        XCTAssertEqual(cloned.rules.count, 1)
        XCTAssertNotEqual(cloned.rules[0].id, "old-rule-1")
        XCTAssertTrue(cloned.rules[0].id.hasPrefix("rule-"))
        XCTAssertNil(cloned.rules[0].acknowledgedAt)
        XCTAssertFalse(cloned.rules[0].isEnabled, "Clone must preserve muted rule switch state")

        // Blank amount stays nil (never forced to 0)
        var draft = SubscriptionDraft(timezone: "Asia/Shanghai")
        draft.name = "免费服务"
        draft.amountText = ""
        XCTAssertTrue(draft.validate().isEmpty)
        XCTAssertNil(draft.toPayload().amount)

        // Negative & invalid math & bad period rejected
        draft.amountText = "-1"
        XCTAssertNotNil(draft.validate()["amount"])
        draft.amountText = "10/0"
        XCTAssertNotNil(draft.validate()["amount"])
        draft.amountText = "12+8"
        XCTAssertNil(draft.validate()["amount"])
        XCTAssertEqual(draft.toPayload().amount, 20.0)
        draft.periodValueText = "1001"
        XCTAssertNotNil(draft.validate()["period"])
        draft.periodValueText = "0"
        XCTAssertNotNil(draft.validate()["period"])

        // Lunar forces endOfMonth = false in payload
        draft.periodValueText = "1"
        draft.useLunar = true
        draft.endOfMonth = true
        XCTAssertFalse(draft.toPayload().endOfMonth)

        // Dirty fingerprint detects edits
        let fp1 = draft.fingerprint()
        draft.notes = "changed"
        XCTAssertNotEqual(fp1, draft.fingerprint())
    }

    func testRepositoryWriteOperationsAndBusinessFailures() async throws {
        let store = InMemoryCredentialStore(initial: [
            "srv-a": AuthSession(token: "tok", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30)
        ])

        final class Capture: @unchecked Sendable {
            var lastMethod = ""
            var lastPath = ""
            var lastBody: String = ""
        }
        let cap = Capture()

        StubURLProtocol.setHandler { request in
            cap.lastMethod = request.httpMethod ?? ""
            cap.lastPath = request.url?.path ?? ""
            if let body = request.httpBody {
                cap.lastBody = String(data: body, encoding: .utf8) ?? ""
            }
            if cap.lastPath.hasSuffix("/fail") {
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"success":false,"message":"业务拒绝"}"#.utf8))
            }
            if cap.lastPath.hasSuffix("/test-notify") {
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"success":true,"message":"已发送"}"#.utf8))
            }
            if cap.lastMethod == "DELETE" || cap.lastPath == "/api/categories" || cap.lastPath.hasSuffix("/toggle-status") || cap.lastPath.contains("/payments/") {
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"success":true}"#.utf8))
            }
            let subJSON = #"{"success":true,"subscription":{"id":"new-1","name":"Created","expiryDate":"2027-02-01T00:00:00Z","periodValue":1,"periodUnit":"month","currency":"CNY","amount":20,"isActive":true,"autoRenew":true,"useLunar":false,"reminderRules":[],"paymentHistory":[]}}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(subJSON.utf8))
        }

        let client = APIClient(serverID: "srv-a", baseURL: "https://a.fixture.invalid", tokenStore: store, session: StubURLProtocol.makeSession())
        let repo = SubscriptionRepository(client: client)

        var draft = SubscriptionDraft(timezone: "Asia/Shanghai")
        draft.name = "Created"
        draft.amountText = "20"
        let created = try await repo.create(draft.toPayload())
        XCTAssertEqual(created.id, "new-1")
        XCTAssertEqual(cap.lastMethod, "POST")
        XCTAssertEqual(cap.lastPath, "/api/subscriptions")

        _ = try await repo.renew(id: "new-1", paymentDate: "2026-12-28", amount: 20, periodMultiplier: 2, note: "双月")
        XCTAssertEqual(cap.lastPath, "/api/subscriptions/new-1/renew")

        try await repo.toggleStatus(id: "new-1", isActive: false)
        XCTAssertEqual(cap.lastPath, "/api/subscriptions/new-1/toggle-status")

        let msg = try await repo.testNotify(id: "new-1")
        XCTAssertEqual(msg, "已发送")

        try await repo.createCategory(name: " 效率工具 ")
        XCTAssertEqual(cap.lastPath, "/api/categories")

        try await repo.updatePayment(subID: "new-1", paymentID: "p-1", payload: PaymentUpdatePayload(date: "2026-12-28", amount: 25, currency: "CNY", note: "改价"))
        XCTAssertEqual(cap.lastMethod, "PUT")
        XCTAssertEqual(cap.lastPath, "/api/subscriptions/new-1/payments/p-1")

        try await repo.deletePayment(subID: "new-1", paymentID: "p-1")
        XCTAssertEqual(cap.lastMethod, "DELETE")
        XCTAssertEqual(cap.lastPath, "/api/subscriptions/new-1/payments/p-1")

        // HTTP 200 with success: false must throw APIError
        do {
            try await repo.delete(id: "fail")
            XCTFail("Expected HTTP 200 success:false to throw")
        } catch let err as APIError {
            XCTAssertEqual(err.message, "业务拒绝")
        }
    }
}
