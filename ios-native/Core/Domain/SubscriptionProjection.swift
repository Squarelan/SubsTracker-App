import Foundation

public enum SubscriptionQuickTab: String, CaseIterable, Identifiable, Sendable {
    case allActive
    case dueSoon
    case overdue
    case inactive

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allActive: return "活跃"
        case .dueSoon: return "7 天内"
        case .overdue: return "已逾期"
        case .inactive: return "已停用"
        }
    }
}

public enum SubscriptionSortOrder: String, CaseIterable, Identifiable, Sendable {
    case expiryAsc
    case nameAsc
    case amountDesc

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .expiryAsc: return "到期日最近"
        case .nameAsc: return "名称 A–Z"
        case .amountDesc: return "金额高到低"
        }
    }
}

public struct SubscriptionFilterState: Equatable, Sendable {
    public var tab: SubscriptionQuickTab
    public var category: String?
    public var mode: String? // nil | "cycle" | "reset"
    public var sortOrder: SubscriptionSortOrder

    public init(
        tab: SubscriptionQuickTab = .allActive,
        category: String? = nil,
        mode: String? = nil,
        sortOrder: SubscriptionSortOrder = .expiryAsc
    ) {
        self.tab = tab
        self.category = category
        self.mode = mode
        self.sortOrder = sortOrder
    }

    public var activeExtraCount: Int {
        (category != nil ? 1 : 0) +
            (mode != nil ? 1 : 0) +
            (sortOrder != .expiryAsc ? 1 : 0)
    }
}

public struct SubscriptionListItem: Identifiable, Equatable, Sendable {
    public var id: String { subscription.id }
    public let subscription: Subscription
    public let daysLeft: Int?

    public var isOverdue: Bool { subscription.isActive && (daysLeft.map { $0 < 0 } ?? false) }
    public var isDueSoon: Bool { subscription.isActive && (daysLeft.map { $0 >= 0 && $0 <= 7 } ?? false) }
}

public struct SubscriptionListSnapshot: Equatable, Sendable {
    public let allItems: [SubscriptionListItem]
    public let activeCount: Int
    public let dueSoonCount: Int
    public let overdueCount: Int
    public let inactiveCount: Int
    public let categories: [String]
    public let canSortByAmount: Bool
    public let singleCurrencyCode: String?

    public static func build(
        subscriptions: [Subscription],
        serverCategories: [String],
        timezone: String,
        now: Date = Date()
    ) -> SubscriptionListSnapshot {
        var items: [SubscriptionListItem] = []
        items.reserveCapacity(subscriptions.count)
        var catSet = Set(serverCategories.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        var pricedCurrencies = Set<String>()
        var activeCount = 0
        var dueSoonCount = 0
        var overdueCount = 0
        var inactiveCount = 0

        for sub in subscriptions {
            let daysLeft = sub.parsedExpiryDate.map { CalendarDay.daysBetween(from: now, to: $0, timezone: timezone) }
            let item = SubscriptionListItem(subscription: sub, daysLeft: daysLeft)
            items.append(item)

            let cat = sub.category.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cat.isEmpty { catSet.insert(cat) }
            if sub.amount != nil { pricedCurrencies.insert(sub.currency.uppercased()) }

            if sub.isActive {
                activeCount += 1
                if item.isOverdue { overdueCount += 1 }
                if item.isDueSoon { dueSoonCount += 1 }
            } else {
                inactiveCount += 1
            }
        }

        return SubscriptionListSnapshot(
            allItems: items,
            activeCount: activeCount,
            dueSoonCount: dueSoonCount,
            overdueCount: overdueCount,
            inactiveCount: inactiveCount,
            categories: catSet.sorted(),
            canSortByAmount: pricedCurrencies.count <= 1,
            singleCurrencyCode: pricedCurrencies.count == 1 ? pricedCurrencies.first : nil
        )
    }

    public func filterAndSort(filter: SubscriptionFilterState, query: String) -> [SubscriptionListItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result = allItems.filter { item in
            let s = item.subscription
            switch filter.tab {
            case .allActive: if !s.isActive { return false }
            case .dueSoon: if !item.isDueSoon { return false }
            case .overdue: if !item.isOverdue { return false }
            case .inactive: if s.isActive { return false }
            }
            if let cat = filter.category, s.category != cat { return false }
            if let mode = filter.mode, s.subscriptionMode != mode { return false }
            if !q.isEmpty {
                let hay = "\(s.name) \(s.category) \(s.customType) \(s.notes)".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }

        let effectiveSort = (filter.sortOrder == .amountDesc && !canSortByAmount) ? .expiryAsc : filter.sortOrder
        result.sort { a, b in
            let cmp: Int
            switch effectiveSort {
            case .expiryAsc:
                switch (a.daysLeft, b.daysLeft) {
                case (nil, nil): cmp = 0
                case (nil, _): cmp = 1
                case (_, nil): cmp = -1
                case let (l?, r?): cmp = l == r ? 0 : (l < r ? -1 : 1)
                }
            case .nameAsc:
                let lhs = a.subscription.name.lowercased()
                let rhs = b.subscription.name.lowercased()
                cmp = lhs == rhs ? 0 : (lhs < rhs ? -1 : 1)
            case .amountDesc:
                switch (a.subscription.amount, b.subscription.amount) {
                case (nil, nil): cmp = 0
                case (nil, _): cmp = 1
                case (_, nil): cmp = -1
                case let (l?, r?): cmp = l == r ? 0 : (r < l ? -1 : 1)
                }
            }
            if cmp != 0 { return cmp < 0 }
            return a.subscription.id < b.subscription.id
        }
        return result
    }
}

@MainActor
public final class ListProjectionCache: ObservableObject {
    public private(set) var recomputeCount: Int = 0
    public private(set) var snapshot: SubscriptionListSnapshot = .build(subscriptions: [], serverCategories: [], timezone: "Asia/Shanghai")
    public private(set) var filteredItems: [SubscriptionListItem] = []

    private var lastDataVersion: Int = -1
    private var lastDayKey: String = ""
    private var lastTimezone: String = ""
    private var lastFilter: SubscriptionFilterState?
    private var lastQuery: String = ""

    public init() {}

    public func updateIfNeeded(
        dataVersion: Int,
        subscriptions: [Subscription],
        serverCategories: [String],
        timezone: String,
        filter: SubscriptionFilterState,
        query: String,
        now: Date = Date()
    ) {
        let dayKey = CalendarDay.calendarDayKey(for: now, timezone: timezone)
        let dataChanged = (dataVersion != lastDataVersion || dayKey != lastDayKey || timezone != lastTimezone)
        let filterChanged = (filter != lastFilter || query != lastQuery)

        guard dataChanged || filterChanged else { return }

        if dataChanged {
            snapshot = SubscriptionListSnapshot.build(
                subscriptions: subscriptions,
                serverCategories: serverCategories,
                timezone: timezone,
                now: now
            )
            lastDataVersion = dataVersion
            lastDayKey = dayKey
            lastTimezone = timezone
            recomputeCount += 1
        }
        filteredItems = snapshot.filterAndSort(filter: filter, query: query)
        lastFilter = filter
        lastQuery = query
    }
}
