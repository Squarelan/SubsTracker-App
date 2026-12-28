import Foundation

public struct MonthlyExpense: Codable, Equatable, Sendable {
    public let amount: Double
    public let trend: Double
    public let trendDirection: String

    public init(amount: Double = 0, trend: Double = 0, trendDirection: String = "flat") {
        self.amount = amount
        self.trend = trend
        self.trendDirection = trendDirection
    }

    enum CodingKeys: String, CodingKey { case amount, trend, trendDirection }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
        trend = (try? c.decodeIfPresent(Double.self, forKey: .trend)) ?? 0
        trendDirection = (try? c.decodeIfPresent(String.self, forKey: .trendDirection)) ?? "flat"
    }
}

public struct YearlyExpense: Codable, Equatable, Sendable {
    public let amount: Double
    public let monthlyAverage: Double

    public init(amount: Double = 0, monthlyAverage: Double = 0) {
        self.amount = amount
        self.monthlyAverage = monthlyAverage
    }

    enum CodingKeys: String, CodingKey { case amount, monthlyAverage }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
        monthlyAverage = (try? c.decodeIfPresent(Double.self, forKey: .monthlyAverage)) ?? 0
    }
}

public struct RecurringExpense: Codable, Equatable, Sendable {
    public let monthly: Double
    public let yearly: Double
    public let pricedCount: Int

    public init(monthly: Double = 0, yearly: Double = 0, pricedCount: Int = 0) {
        self.monthly = monthly
        self.yearly = yearly
        self.pricedCount = pricedCount
    }

    enum CodingKeys: String, CodingKey { case monthly, yearly, pricedCount }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monthly = (try? c.decodeIfPresent(Double.self, forKey: .monthly)) ?? 0
        yearly = (try? c.decodeIfPresent(Double.self, forKey: .yearly)) ?? 0
        pricedCount = (try? c.decodeIfPresent(Int.self, forKey: .pricedCount)) ?? 0
    }
}

public struct ExchangeRatesMeta: Codable, Equatable, Sendable {
    public let source: String
    public let provider: String?
    public let date: String?
    public let updatedAt: Int?

    public init(source: String = "", provider: String? = nil, date: String? = nil, updatedAt: Int? = nil) {
        self.source = source
        self.provider = provider
        self.date = date
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey { case source, provider, date, updatedAt }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = (try? c.decodeIfPresent(String.self, forKey: .source)) ?? ""
        provider = try? c.decodeIfPresent(String.self, forKey: .provider)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        updatedAt = try? c.decodeIfPresent(Int.self, forKey: .updatedAt)
    }
}

public struct ActiveSubscriptionsSummary: Codable, Equatable, Sendable {
    public let active: Int
    public let total: Int
    public let expiringSoon: Int

    public init(active: Int = 0, total: Int = 0, expiringSoon: Int = 0) {
        self.active = active
        self.total = total
        self.expiringSoon = expiringSoon
    }

    enum CodingKeys: String, CodingKey { case active, total, expiringSoon }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        active = (try? c.decodeIfPresent(Int.self, forKey: .active)) ?? 0
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? 0
        expiringSoon = (try? c.decodeIfPresent(Int.self, forKey: .expiringSoon)) ?? 0
    }
}

public struct ExpenseSlice: Codable, Identifiable, Equatable, Sendable {
    public var id: String { label }
    public let label: String
    public let amount: Double
    public let percentage: Int

    public init(label: String, amount: Double = 0, percentage: Int = 0) {
        self.label = label
        self.amount = amount
        self.percentage = percentage
    }

    enum CodingKeys: String, CodingKey {
        case label, type, category, amount, percentage
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? c.decodeIfPresent(String.self, forKey: .category))
            ?? (try? c.decodeIfPresent(String.self, forKey: .type))
            ?? (try? c.decodeIfPresent(String.self, forKey: .label))
            ?? "未分类"
        amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
        percentage = (try? c.decodeIfPresent(Int.self, forKey: .percentage)) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(label, forKey: .label)
        try c.encode(amount, forKey: .amount)
        try c.encode(percentage, forKey: .percentage)
    }
}

public struct DashboardPaymentItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let subID: String?
    public let name: String
    public let date: String
    public let amount: Double
    public let currency: String
    public let note: String

    public init(id: String, subID: String? = nil, name: String, date: String, amount: Double, currency: String = "CNY", note: String = "") {
        self.id = id
        self.subID = subID
        self.name = name
        self.date = date
        self.amount = amount
        self.currency = currency.uppercased()
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case id, subId, subID, subscriptionId, name, subscriptionName, date, amount, currency, note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subID = (try? c.decodeIfPresent(String.self, forKey: .subId))
            ?? (try? c.decodeIfPresent(String.self, forKey: .subID))
            ?? (try? c.decodeIfPresent(String.self, forKey: .subscriptionId))
        let decodedName = (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? (try? c.decodeIfPresent(String.self, forKey: .subscriptionName))
            ?? "未命名订阅"
        let decodedDate = (try? c.decodeIfPresent(String.self, forKey: .date)) ?? ""
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? "\(subID ?? decodedName)-\(decodedDate)"
        name = decodedName
        date = decodedDate
        amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
        currency = ((try? c.decodeIfPresent(String.self, forKey: .currency)) ?? "CNY").uppercased()
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(subID, forKey: .subId)
        try c.encode(name, forKey: .name)
        try c.encode(date, forKey: .date)
        try c.encode(amount, forKey: .amount)
        try c.encode(currency, forKey: .currency)
        try c.encode(note, forKey: .note)
    }
}

public struct DashboardUpcomingItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let subID: String?
    public let name: String
    public let expiryDate: String
    public let daysRemaining: Int
    public let amount: Double?
    public let currency: String
    public let category: String

    public init(id: String, subID: String? = nil, name: String, expiryDate: String, daysRemaining: Int, amount: Double? = nil, currency: String = "CNY", category: String = "") {
        self.id = id
        self.subID = subID
        self.name = name
        self.expiryDate = expiryDate
        self.daysRemaining = daysRemaining
        self.amount = amount
        self.currency = currency.uppercased()
        self.category = category
    }

    enum CodingKeys: String, CodingKey {
        case id, subId, subID, subscriptionId, name, expiryDate, daysRemaining, amount, currency, category
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subID = (try? c.decodeIfPresent(String.self, forKey: .subId))
            ?? (try? c.decodeIfPresent(String.self, forKey: .subID))
            ?? (try? c.decodeIfPresent(String.self, forKey: .subscriptionId))
        let decodedName = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "未命名订阅"
        let decodedExpiry = (try? c.decodeIfPresent(String.self, forKey: .expiryDate)) ?? ""
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? subID ?? "\(decodedName)-\(decodedExpiry)"
        name = decodedName
        expiryDate = decodedExpiry
        daysRemaining = (try? c.decodeIfPresent(Int.self, forKey: .daysRemaining)) ?? 0
        amount = try? c.decodeIfPresent(Double.self, forKey: .amount)
        currency = ((try? c.decodeIfPresent(String.self, forKey: .currency)) ?? "CNY").uppercased()
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(subID, forKey: .subId)
        try c.encode(name, forKey: .name)
        try c.encode(expiryDate, forKey: .expiryDate)
        try c.encode(daysRemaining, forKey: .daysRemaining)
        try c.encodeIfPresent(amount, forKey: .amount)
        try c.encode(currency, forKey: .currency)
        try c.encode(category, forKey: .category)
    }
}

public struct SchedulerHealthStatus: Codable, Equatable, Sendable {
    public let status: String
    public let lastRunAt: String?
    public let reason: String?
    public let checkedCount: Int
    public let sentCount: Int

    public init(status: String = "ok", lastRunAt: String? = nil, reason: String? = nil, checkedCount: Int = 0, sentCount: Int = 0) {
        self.status = status
        self.lastRunAt = lastRunAt
        self.reason = reason
        self.checkedCount = checkedCount
        self.sentCount = sentCount
    }

    enum CodingKeys: String, CodingKey {
        case status, lastRunAt, finishedAt, startedAt, reason, checkedCount, sentCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "ok"
        lastRunAt = (try? c.decodeIfPresent(String.self, forKey: .lastRunAt))
            ?? (try? c.decodeIfPresent(String.self, forKey: .finishedAt))
            ?? (try? c.decodeIfPresent(String.self, forKey: .startedAt))
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
        checkedCount = (try? c.decodeIfPresent(Int.self, forKey: .checkedCount)) ?? 0
        sentCount = (try? c.decodeIfPresent(Int.self, forKey: .sentCount)) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(lastRunAt, forKey: .lastRunAt)
        try c.encodeIfPresent(reason, forKey: .reason)
        try c.encode(checkedCount, forKey: .checkedCount)
        try c.encode(sentCount, forKey: .sentCount)
    }
}

public struct DashboardStats: Codable, Equatable, Sendable {
    public let monthlyExpense: MonthlyExpense
    public let yearlyExpense: YearlyExpense
    public let recurringExpense: RecurringExpense
    public let exchangeRatesMeta: ExchangeRatesMeta
    public let activeSubscriptions: ActiveSubscriptionsSummary
    public let recentPayments: [DashboardPaymentItem]
    public let upcomingRenewals: [DashboardUpcomingItem]
    public let expenseByType: [ExpenseSlice]
    public let expenseByCategory: [ExpenseSlice]
    public let schedulerStatus: SchedulerHealthStatus?
    public let timezone: String

    public init(
        monthlyExpense: MonthlyExpense = .init(),
        yearlyExpense: YearlyExpense = .init(),
        recurringExpense: RecurringExpense = .init(),
        exchangeRatesMeta: ExchangeRatesMeta = .init(),
        activeSubscriptions: ActiveSubscriptionsSummary = .init(),
        recentPayments: [DashboardPaymentItem] = [],
        upcomingRenewals: [DashboardUpcomingItem] = [],
        expenseByType: [ExpenseSlice] = [],
        expenseByCategory: [ExpenseSlice] = [],
        schedulerStatus: SchedulerHealthStatus? = nil,
        timezone: String = "Asia/Shanghai"
    ) {
        self.monthlyExpense = monthlyExpense
        self.yearlyExpense = yearlyExpense
        self.recurringExpense = recurringExpense
        self.exchangeRatesMeta = exchangeRatesMeta
        self.activeSubscriptions = activeSubscriptions
        self.recentPayments = recentPayments
        self.upcomingRenewals = upcomingRenewals
        self.expenseByType = expenseByType
        self.expenseByCategory = expenseByCategory
        self.schedulerStatus = schedulerStatus
        self.timezone = timezone
    }

    enum CodingKeys: String, CodingKey {
        case monthlyExpense, yearlyExpense, recurringExpense, exchangeRatesMeta
        case activeSubscriptions, recentPayments, upcomingRenewals
        case expenseByType, expenseByCategory, schedulerStatus, timezone
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        monthlyExpense = (try? c.decodeIfPresent(MonthlyExpense.self, forKey: .monthlyExpense)) ?? .init()
        yearlyExpense = (try? c.decodeIfPresent(YearlyExpense.self, forKey: .yearlyExpense)) ?? .init()
        recurringExpense = (try? c.decodeIfPresent(RecurringExpense.self, forKey: .recurringExpense)) ?? .init()
        exchangeRatesMeta = (try? c.decodeIfPresent(ExchangeRatesMeta.self, forKey: .exchangeRatesMeta)) ?? .init()
        activeSubscriptions = (try? c.decodeIfPresent(ActiveSubscriptionsSummary.self, forKey: .activeSubscriptions)) ?? .init()
        recentPayments = (try? c.decodeIfPresent([DashboardPaymentItem].self, forKey: .recentPayments)) ?? []
        upcomingRenewals = (try? c.decodeIfPresent([DashboardUpcomingItem].self, forKey: .upcomingRenewals)) ?? []
        expenseByType = (try? c.decodeIfPresent([ExpenseSlice].self, forKey: .expenseByType)) ?? []
        expenseByCategory = (try? c.decodeIfPresent([ExpenseSlice].self, forKey: .expenseByCategory)) ?? []
        schedulerStatus = try? c.decodeIfPresent(SchedulerHealthStatus.self, forKey: .schedulerStatus)
        timezone = (try? c.decodeIfPresent(String.self, forKey: .timezone)) ?? "Asia/Shanghai"
    }
}
