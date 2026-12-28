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
}

public struct YearlyExpense: Codable, Equatable, Sendable {
    public let amount: Double
    public let monthlyAverage: Double

    public init(amount: Double = 0, monthlyAverage: Double = 0) {
        self.amount = amount
        self.monthlyAverage = monthlyAverage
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
}

public struct DashboardStats: Codable, Equatable, Sendable {
    public let monthlyExpense: MonthlyExpense
    public let yearlyExpense: YearlyExpense
    public let recurringExpense: RecurringExpense
    public let exchangeRatesMeta: ExchangeRatesMeta
    public let activeSubscriptions: ActiveSubscriptionsSummary
    public let timezone: String

    public init(
        monthlyExpense: MonthlyExpense = .init(),
        yearlyExpense: YearlyExpense = .init(),
        recurringExpense: RecurringExpense = .init(),
        exchangeRatesMeta: ExchangeRatesMeta = .init(),
        activeSubscriptions: ActiveSubscriptionsSummary = .init(),
        timezone: String = "Asia/Shanghai"
    ) {
        self.monthlyExpense = monthlyExpense
        self.yearlyExpense = yearlyExpense
        self.recurringExpense = recurringExpense
        self.exchangeRatesMeta = exchangeRatesMeta
        self.activeSubscriptions = activeSubscriptions
        self.timezone = timezone
    }
}
