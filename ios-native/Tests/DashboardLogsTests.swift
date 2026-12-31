import XCTest
import Foundation
@testable import SubsTrackerCore

final class DashboardLogsTests: XCTestCase {
    private let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!

    func testLogRedactorMasksTokensSecretsAndQueryParams() {
        let raw = #"GET https://api.example.com/hook?token=ABC123&key=XYZ999 Authorization: Bearer eyJhbGciOiJIUzI1NiJ9 bot123456:ABCDEFGH_SECRET_TOKEN {"password":"my-secret","apiKey":"sk-123"}"#
        let redacted = LogRedactor.redact(raw)

        XCTAssertFalse(redacted.contains("ABC123"))
        XCTAssertFalse(redacted.contains("XYZ999"))
        XCTAssertFalse(redacted.contains("eyJhbGciOiJIUzI1NiJ9"))
        XCTAssertFalse(redacted.contains("ABCDEFGH_SECRET_TOKEN"))
        XCTAssertFalse(redacted.contains("my-secret"))
        XCTAssertFalse(redacted.contains("sk-123"))
        XCTAssertTrue(redacted.contains("token=***"))
        XCTAssertTrue(redacted.contains("key=***"))
        XCTAssertTrue(redacted.contains("Bearer ***"))
        XCTAssertTrue(redacted.contains("bot***"))
    }

    func testDashboardStatsDecodeFullPayload() throws {
        let json = """
        {"monthlyExpense":{"amount":123.4,"trend":10.0,"trendDirection":"up"},"yearlyExpense":{"amount":1200,"monthlyAverage":100},"recurringExpense":{"monthly":80,"yearly":960,"pricedCount":4},"exchangeRatesMeta":{"source":"remote","provider":"ECB","date":"2026-12-28"},"activeSubscriptions":{"active":5,"total":6,"expiringSoon":2},"recentPayments":[{"id":"rp1","subId":"s1","name":"测试","date":"2026-12-28","amount":20,"currency":"CNY","note":"续订"}],"upcomingRenewals":[{"id":"up1","subId":"s1","name":"测试","expiryDate":"2026-12-30","daysRemaining":2,"amount":20,"currency":"CNY","category":"云服务"}],"expenseByCategory":[{"category":"云服务","amount":80,"percentage":100}],"expenseByType":[{"type":"存储","amount":80,"percentage":100}],"schedulerStatus":{"status":"ok","lastRunAt":"2026-12-28T05:00:00Z","checkedCount":5,"sentCount":1},"timezone":"Asia/Shanghai"}
        """
        let stats = try JSONDecoder().decode(DashboardStats.self, from: Data(json.utf8))
        XCTAssertEqual(stats.monthlyExpense.amount, 123.4)
        XCTAssertEqual(stats.expenseByCategory.first?.label, "云服务")
        XCTAssertEqual(stats.expenseByType.first?.label, "存储")
        XCTAssertEqual(stats.upcomingRenewals.first?.subID, "s1")
        XCTAssertEqual(stats.recentPayments.first?.amount, 20)
        XCTAssertEqual(stats.schedulerStatus?.status, "ok")
    }

    func testDashboardSerializedCommitRejectsStaleRequestSeq() async throws {
        let suite = "dev.sqdevs.test.dash.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let profiles = ProfileStore(defaults: defaults, namespace: suite)
        let creds = InMemoryCredentialStore()
        let snapshots = SnapshotStore(defaults: defaults, namespace: suite)
        let p = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        profiles.saveProfiles([p])
        profiles.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(3600), expiresInSeconds: 3600))

        let stubSession = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(profileStore: profiles, credentialStore: creds, snapshotStore: snapshots, authRepository: AuthRepository(session: stubSession), urlSession: stubSession, nowProvider: { self.fixedNow })
        await coord.restoreSession()
        guard case .authenticated(_, let stamp) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated")
        }

        let s2 = DashboardStats(monthlyExpense: .init(amount: 200))
        let s1 = DashboardStats(monthlyExpense: .init(amount: 100))
        let ok2 = await coord.commitDashboard(s2, for: stamp, requestSeq: 2, now: fixedNow)
        let ok1 = await coord.commitDashboard(s1, for: stamp, requestSeq: 1, now: fixedNow)
        XCTAssertTrue(ok2)
        XCTAssertFalse(ok1)
        XCTAssertEqual(snapshots.loadDashboard(serverID: "srv-a")?.data.monthlyExpense.amount, 200)
    }

    @MainActor
    func testLogsStorePaginationDedupRepeatCursorStopAndAppendFailurePreservesRows() async throws {
        let suite = "dev.sqdevs.test.logs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let profiles = ProfileStore(defaults: defaults, namespace: suite)
        let creds = InMemoryCredentialStore()
        let snapshots = SnapshotStore(defaults: defaults, namespace: suite)
        let p = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        profiles.saveProfiles([p])
        profiles.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(3600), expiresInSeconds: 3600))
        let stubSession = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(profileStore: profiles, credentialStore: creds, snapshotStore: snapshots, authRepository: AuthRepository(session: stubSession), urlSession: stubSession, nowProvider: { self.fixedNow })
        await coord.restoreSession()
        guard case .authenticated(_, let stamp) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated")
        }

        let fake = FakeLogsFetcher()
        let store = LogsStore(fetcher: fake)
        store.bind(stamp: stamp)
        store.reloadNotifyLogs(coordinator: coord)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(store.notifyLogs.count, 1)
        XCTAssertEqual(store.notifyCursor, "c2")
        XCTAssertTrue(store.notifyHasMore)

        // Append failure keeps existing page 1
        fake.setFailNext(true)
        store.loadMoreNotifyLogs(coordinator: coord)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(store.notifyLogs.count, 1)
        XCTAssertNotNil(store.notifyAppendError)

        // Append retry succeeds, deduplicates k1, stops on repeated cursor "c2"
        fake.setFailNext(false)
        store.loadMoreNotifyLogs(coordinator: coord)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(store.notifyLogs.map(\.key), ["k1", "k2"])
        XCTAssertFalse(store.notifyHasMore)
    }

    func testDashboardAndLogsRepositories() async throws {
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://a.fixture.invalid")!
            func resp(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, Data(body.utf8))
            }
            if url.path == "/api/dashboard/stats" {
                return resp(200, #"{"success":true,"data":{"monthlyExpense":{"amount":50},"timezone":"UTC"}}"#)
            }
            if url.path == "/api/notification-logs" {
                return resp(200, #"{"logs":[{"key":"n1","timestamp":"2026-12-28T05:00:00Z","subId":"s1","channel":"bark","status":"success"}],"hasMore":false}"#)
            }
            if url.path == "/api/scheduler-logs" {
                return resp(200, #"{"logs":[{"key":"sch1","startedAt":"2026-12-28T05:00:00Z","finishedAt":"2026-12-28T05:00:02Z","status":"ok","checkedCount":3,"matchedCount":1,"sentCount":1,"sendResult":{"attempted":1,"successCount":1,"failedCount":0}}]}"#)
            }
            return resp(404, #"{"success":false}"#)
        }

        let creds = InMemoryCredentialStore()
        try creds.saveSession(serverID: "srv-a", session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(3600), expiresInSeconds: 3600))
        let client = APIClient(serverID: "srv-a", baseURL: "https://a.fixture.invalid", tokenStore: creds, session: StubURLProtocol.makeSession(), epoch: 1, nowProvider: { self.fixedNow })

        let stats = try await DashboardRepository(client: client).fetchStats()
        XCTAssertEqual(stats.monthlyExpense.amount, 50)
        let page = try await LogsRepository(client: client).fetchNotifyLogs()
        XCTAssertEqual(page.logs.first?.key, "n1")
        let sch = try await LogsRepository(client: client).fetchSchedulerLogs()
        XCTAssertEqual(sch.first?.attempted, 1)
    }

    @MainActor
    func testLogsStoreFixtureCursorPaginationAppendsPage2AndClearsAppendingFlag() async throws {
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://a.fixture.invalid")!
            func resp(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!, Data(body.utf8))
            }
            if url.path == "/api/notification-logs" {
                let cursor = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "cursor" })?.value ?? ""
                if cursor == "page2" {
                    return resp(200, #"{"logs":[{"key":"A-log-p2-1","timestamp":"2026-12-26T09:00:00Z","subId":"sub-2","channel":"telegram","status":"success","title":"A 历史通知（第2页）","content":"Telegram 投递成功","raw":"OK"}],"cursor":null,"hasMore":false,"truncated":false}"#)
                }
                return resp(200, #"{"logs":[{"key":"A-log-fail-1","timestamp":"2026-12-28T03:00:00Z","subId":"sub-3","channel":"webhook","status":"failed","title":"A 逾期提醒失败","content":"hook","error":"HTTP 502","raw":"{}"},{"key":"A-log-ok-1","timestamp":"2026-12-27T09:00:00Z","subId":"sub-shared-1","channel":"bark","status":"success","title":"A 到期提醒已发送","content":"iCloud+","raw":"200 OK"}],"cursor":"page2","hasMore":true,"truncated":false}"#)
            }
            return resp(404, #"{"success":false}"#)
        }

        let suite = "dev.sqdevs.test.logs.fixture.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let profiles = ProfileStore(defaults: defaults, namespace: suite)
        let creds = InMemoryCredentialStore()
        let snapshots = SnapshotStore(defaults: defaults, namespace: suite)
        let p = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        profiles.saveProfiles([p])
        profiles.setActiveServerID(p.id)
        try creds.saveSession(serverID: p.id, session: AuthSession(token: "t", expiresAt: fixedNow.addingTimeInterval(3600), expiresInSeconds: 3600))
        let stubSession = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(profileStore: profiles, credentialStore: creds, snapshotStore: snapshots, authRepository: AuthRepository(session: stubSession), urlSession: stubSession, nowProvider: { self.fixedNow })
        await coord.restoreSession()
        guard case .authenticated(_, let stamp) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated")
        }

        let store = LogsStore(fetcher: DefaultLogsFetcher())
        store.bind(stamp: stamp)
        store.reloadNotifyLogs(coordinator: coord)

        var waited = 0
        while (store.isLoadingNotify || store.notifyLogs.isEmpty) && waited < 40 {
            try await Task.sleep(nanoseconds: 50_000_000)
            waited += 1
        }
        XCTAssertEqual(store.notifyLogs.map(\.key), ["A-log-fail-1", "A-log-ok-1"])
        XCTAssertTrue(store.notifyHasMore)

        store.loadMoreNotifyLogs(coordinator: coord)
        waited = 0
        while (store.isAppendingNotify || store.notifyLogs.count < 3) && waited < 40 {
            try await Task.sleep(nanoseconds: 50_000_000)
            waited += 1
        }
        XCTAssertEqual(store.notifyLogs.map(\.key), ["A-log-fail-1", "A-log-ok-1", "A-log-p2-1"])
        XCTAssertFalse(store.isAppendingNotify)
        XCTAssertFalse(store.notifyHasMore)
    }

    func testWorkerDashboardWireDatesAndCountdown() throws {
        let body = #"{"timezone":"Asia/Shanghai","asOf":"2026-12-31T04:00:00.000Z","upcomingRenewals":[{"subscriptionId":"sub-3","name":"Demo-3","renewalDate":"2027-01-04T16:00:00.000Z","daysUntilRenewal":5,"currency":"CNY","amount":0,"priceState":"unpriced"}],"recentPayments":[{"paymentId":"pay-1","subscriptionId":"sub-1","name":"Demo-1","paymentDate":"2026-12-31T04:00:00.000Z","amount":12,"currency":"CNY"}]}"#
        let stats = try JSONDecoder().decode(DashboardStats.self, from: Data(body.utf8))
        let upcoming = try XCTUnwrap(stats.upcomingRenewals.first)
        XCTAssertEqual(upcoming.subID, "sub-3")
        XCTAssertEqual(upcoming.expiryDate, "2027-01-04T16:00:00.000Z")
        XCTAssertEqual(upcoming.daysRemaining, 5)
        XCTAssertEqual(upcoming.priceState, .unpriced)
        XCTAssertEqual(CalendarDay.displayDate(upcoming.expiryDate, timezone: "Asia/Shanghai"), "2027-01-05")
        XCTAssertEqual(stats.recentPayments.first?.date, "2026-12-31T04:00:00.000Z")
        XCTAssertEqual(stats.recentPayments.first?.paymentID, "pay-1")
        XCTAssertEqual(stats.recentPayments.first?.subID, "sub-1")
        let cached = try JSONDecoder().decode(DashboardStats.self, from: JSONEncoder().encode(stats))
        XCTAssertEqual(cached.upcomingRenewals.first?.daysRemaining, 5)
        XCTAssertEqual(cached.upcomingRenewals.first?.priceState, .unpriced)
        XCTAssertEqual(cached.recentPayments.first?.date, stats.recentPayments.first?.date)
    }

    func testDashboardMissingFieldsAndContradictoryDateRecomputation() throws {
        let missing = #"{"timezone":"Asia/Shanghai","upcomingRenewals":[{"name":"NoDate","daysUntilRenewal":""},{"name":"BoolDays","daysUntilRenewal":true},{"name":"NullDays","daysUntilRenewal":null}]}"#
        let stats = try JSONDecoder().decode(DashboardStats.self, from: Data(missing.utf8))
        for item in stats.upcomingRenewals {
            XCTAssertEqual(item.expiryDate, "")
            XCTAssertNil(item.daysRemaining)
            let display = CalendarDay.upcomingDisplay(rawDate: item.expiryDate, fallbackDays: item.daysRemaining, timezone: "Asia/Shanghai", now: fixedNow)
            XCTAssertEqual(display.subtitle, "到期日待确认")
            XCTAssertFalse(display.subtitle.contains("— ·"))
            XCTAssertFalse(display.subtitle.contains("今天到期"))
        }

        // Valid renewalDate overrides contradictory server daysUntilRenewal using NY DST & plain YYYY-MM-DD
        let nyNow = DateParsing.parseISO8601("2026-11-01T06:30:00Z")! // NY DST fall-back day 01:30 EST
        let nyDisplay = CalendarDay.upcomingDisplay(rawDate: "2026-11-02", fallbackDays: 0, timezone: "America/New_York", now: nyNow)
        XCTAssertEqual(nyDisplay.dateText, "2026-11-02")
        XCTAssertEqual(nyDisplay.days, 1)
        XCTAssertEqual(nyDisplay.subtitle, "2026-11-02 · 明天到期")

        // Upgrade discards legacy v1 cached dashboard snapshot without touching subscriptions
        let suite = "dev.sqdevs.test.dash.v2.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(#"{"upcomingRenewals":[{"name":"Stale","expiryDate":"","daysRemaining":0}]}"#.utf8), forKey: "\(suite).cache.dashboard.srv-a")
        let store = SnapshotStore(defaults: defaults, namespace: suite)
        XCTAssertNil(store.loadDashboard(serverID: "srv-a"))
    }
}

private final class FakeLogsFetcher: LogsFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var failNext = false

    func setFailNext(_ value: Bool) {
        lock.lock()
        failNext = value
        lock.unlock()
    }

    func fetchNotifyLogs(client: APIClient, subID: String?, channel: String?, status: String?, limit: Int, cursor: String?) async throws -> NotifyLogsPage {
        lock.lock()
        let shouldFail = failNext
        failNext = false
        lock.unlock()
        if shouldFail { throw APIError(message: "网络波动") }
        if cursor == nil {
            return NotifyLogsPage(logs: [NotifyLogEntry(key: "k1", timestamp: "2026-12-28T05:00:00Z", subId: "s1", channel: "bark", status: "success")], cursor: "c2", hasMore: true)
        }
        return NotifyLogsPage(logs: [
            NotifyLogEntry(key: "k1", timestamp: "2026-12-28T05:00:00Z", subId: "s1", channel: "bark", status: "success"),
            NotifyLogEntry(key: "k2", timestamp: "2026-12-27T05:00:00Z", subId: "s2", channel: "webhook", status: "failed")
        ], cursor: "c2", hasMore: true)
    }

    func fetchSchedulerLogs(client: APIClient, limit: Int) async throws -> [SchedulerLogEntry] { [] }
}
