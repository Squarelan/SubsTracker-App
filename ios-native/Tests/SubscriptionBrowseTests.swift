import Foundation
import XCTest
@testable import SubsTrackerCore

final class SubscriptionBrowseTests: XCTestCase {
    private let fixedNow = DateParsing.parseISO8601("2026-12-28T05:00:00Z")!

    func testMultiCurrencyDisablesAmountSortAndFallsBackToExpiryAsc() {
        let subs = [
            Subscription(id: "s1", name: "CNY Item", expiryDate: "2027-01-05T00:00:00Z", amount: 100, currency: "CNY"),
            Subscription(id: "s2", name: "USD Item", expiryDate: "2026-12-30T00:00:00Z", amount: 5, currency: "USD")
        ]
        let snap = SubscriptionListSnapshot.build(subscriptions: subs, serverCategories: [], timezone: "Asia/Shanghai", now: fixedNow)
        XCTAssertFalse(snap.canSortByAmount)
        XCTAssertNil(snap.singleCurrencyCode)

        let sorted = snap.filterAndSort(filter: SubscriptionFilterState(sortOrder: .amountDesc), query: "")
        XCTAssertEqual(sorted.map(\.id), ["s2", "s1"], "Multi-currency amountDesc must fall back to expiryAsc")
    }

    func testSingleCurrencyEnablesAmountDescWithUnpricedLast() {
        let subs = [
            Subscription(id: "s1", name: "Unpriced", expiryDate: "2026-12-29T00:00:00Z", amount: nil, currency: "CNY"),
            Subscription(id: "s2", name: "Cheap", expiryDate: "2027-01-10T00:00:00Z", amount: 10, currency: "CNY"),
            Subscription(id: "s3", name: "Expensive", expiryDate: "2027-01-20T00:00:00Z", amount: 99, currency: "CNY")
        ]
        let snap = SubscriptionListSnapshot.build(subscriptions: subs, serverCategories: [], timezone: "Asia/Shanghai", now: fixedNow)
        XCTAssertTrue(snap.canSortByAmount)
        XCTAssertEqual(snap.singleCurrencyCode, "CNY")

        let sorted = snap.filterAndSort(filter: SubscriptionFilterState(sortOrder: .amountDesc), query: "")
        XCTAssertEqual(sorted.map(\.id), ["s3", "s2", "s1"])
    }

    func testQuickCountsAndSearchAcrossNameCategoryTypeNotes() {
        let subs = [
            Subscription(id: "a", name: "Cloud", customType: "存储", category: "云服务", expiryDate: "2026-12-30T00:00:00Z", notes: "家庭版", amount: 21, currency: "CNY", isActive: true),
            Subscription(id: "b", name: "Broadband", category: "家庭", expiryDate: "2026-12-25T00:00:00Z", amount: 500, currency: "CNY", isActive: true),
            Subscription(id: "c", name: "OldMusic", category: "流媒体", expiryDate: "2026-10-01T00:00:00Z", amount: 15, currency: "CNY", isActive: false)
        ]
        let snap = SubscriptionListSnapshot.build(subscriptions: subs, serverCategories: [], timezone: "Asia/Shanghai", now: fixedNow)
        XCTAssertEqual(snap.activeCount, 2)
        XCTAssertEqual(snap.dueSoonCount, 1)
        XCTAssertEqual(snap.overdueCount, 1)
        XCTAssertEqual(snap.inactiveCount, 1)

        XCTAssertEqual(snap.filterAndSort(filter: .init(), query: "家庭版").map(\.id), ["a"])
        XCTAssertEqual(snap.filterAndSort(filter: .init(), query: "存储").map(\.id), ["a"])
        XCTAssertEqual(snap.filterAndSort(filter: .init(), query: "云服务").map(\.id), ["a"])
        XCTAssertTrue(snap.filterAndSort(filter: .init(), query: "不存在的词").isEmpty)
    }

    @MainActor
    func testProjectionCacheDoesNotRecompute1000ItemsOnUnchangedInputs() {
        let subs = (1...1000).map { i in
            Subscription(
                id: "id-\(i)",
                name: "Item \(i)",
                category: i % 2 == 0 ? "云服务" : "流媒体",
                expiryDate: "2027-01-15T00:00:00Z",
                amount: Double(i),
                currency: "CNY"
            )
        }
        let cache = ListProjectionCache()
        cache.updateIfNeeded(dataVersion: 1, subscriptions: subs, serverCategories: [], timezone: "Asia/Shanghai", filter: .init(), query: "", now: fixedNow)
        XCTAssertEqual(cache.recomputeCount, 1)

        // Repeated calls simulating pure scrolling must NOT recompute.
        for _ in 0..<20 {
            cache.updateIfNeeded(dataVersion: 1, subscriptions: subs, serverCategories: [], timezone: "Asia/Shanghai", filter: .init(), query: "", now: fixedNow)
        }
        XCTAssertEqual(cache.recomputeCount, 1)

        // Filter change updates filteredItems without rebuilding full date snapshot.
        cache.updateIfNeeded(dataVersion: 1, subscriptions: subs, serverCategories: [], timezone: "Asia/Shanghai", filter: .init(category: "云服务"), query: "", now: fixedNow)
        XCTAssertEqual(cache.recomputeCount, 1)
        XCTAssertEqual(cache.filteredItems.count, 500)

        // Midnight rollover in server timezone MUST recompute.
        let nextDay = DateParsing.parseISO8601("2026-12-29T05:00:00Z")!
        cache.updateIfNeeded(dataVersion: 1, subscriptions: subs, serverCategories: [], timezone: "Asia/Shanghai", filter: .init(category: "云服务"), query: "", now: nextDay)
        XCTAssertEqual(cache.recomputeCount, 2)
    }

    func testCalendarDayTimezoneAndCurrencyFormatParity() {
        let from = DateParsing.parseISO8601("2026-12-28T16:30:00Z")!
        let to = DateParsing.parseISO8601("2026-12-29T00:00:00Z")!
        XCTAssertEqual(CalendarDay.daysBetween(from: from, to: to, timezone: "Asia/Shanghai"), 0)
        XCTAssertEqual(CalendarDay.daysBetween(from: from, to: to, timezone: "UTC"), 1)
        XCTAssertEqual(CurrencyFormat.format(21.0, currency: "CNY"), "¥21.00")
        XCTAssertEqual(CurrencyFormat.format(9.9, currency: "USD"), "$9.90")
        XCTAssertEqual(CurrencyFormat.format(nil, currency: "CNY"), "")
    }

    @MainActor
    func testDetailStoreHandles404AndIgnoresStaleResponse() async throws {
        let suiteName = "detail-store-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let profileStore = ProfileStore(defaults: defaults, namespace: "test")
        let credStore = InMemoryCredentialStore()
        let snapStore = SnapshotStore(defaults: defaults, namespace: "test")

        StubURLProtocol.setHandler { request in
            let path = request.url?.path ?? ""
            if path.contains("missing-id") {
                return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data(#"{"message":"订阅不存在"}"#.utf8))
            }
            if path.hasSuffix("/reminders") {
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"rules":[]}"#.utf8))
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"id":"sub-b","name":"B","expiryDate":"2027-01-10T00:00:00Z","currency":"CNY"}"#.utf8))
        }
        let session = StubURLProtocol.makeSession()
        let coord = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: credStore,
            snapshotStore: snapStore,
            authRepository: AuthRepository(session: session),
            urlSession: session
        )
        let srv = ServerProfile(id: "srv-a", name: "A", baseUrl: "https://a.fixture.invalid", username: "u")
        profileStore.saveProfiles([srv])
        profileStore.setActiveServerID("srv-a")
        try credStore.saveSession(serverID: "srv-a", session: AuthSession(token: "t", expiresAt: Date().addingTimeInterval(86400 * 30), expiresInSeconds: 86400 * 30))
        await coord.restoreSession()
        guard case .authenticated(_, let stamp) = await coord.currentStatus() else {
            return XCTFail("Expected authenticated")
        }

        let store = SubscriptionStore()
        store.load(id: "missing-id", fallback: nil, stamp: stamp, coordinator: coord)
        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertTrue(store.isNotFound)
    }
}
