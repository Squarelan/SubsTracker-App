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

public enum DashboardPriceState: String, Codable, Equatable, Sendable {
    case unpriced
    case zero
    case priced
}

private enum DashboardJSONValueHelper {
    static func strictInt<K: CodingKey>(in container: KeyedDecodingContainer<K>, forKey key: K) -> Int? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        if let boolValue = try? container.decode(Bool.self, forKey: key) {
            _ = boolValue
            return nil
        }
        if let intValue = try? container.decode(Int.self, forKey: key) {
            return intValue
        }
        if let doubleValue = try? container.decode(Double.self, forKey: key) {
            guard doubleValue.isFinite, doubleValue.rounded(.towardZero) == doubleValue,
                  doubleValue >= Double(Int.min), doubleValue <= Double(Int.max) else {
                return nil
            }
            return Int(doubleValue)
        }
        if let strValue = try? container.decode(String.self, forKey: key) {
            let trimmed = strValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.range(of: #"^-?\d+$"#, options: .regularExpression) != nil else {
                return nil
            }
            return Int(trimmed)
        }
        return nil
    }

    static func optionalAmount<K: CodingKey>(in container: KeyedDecodingContainer<K>, forKey key: K) -> Double? {
        guard container.contains(key) else { return nil }
        if (try? container.decodeNil(forKey: key)) == true { return nil }
        if (try? container.decode(Bool.self, forKey: key)) != nil { return nil }
        if let d = try? container.decode(Double.self, forKey: key) {
            return d.isFinite ? d : nil
        }
        if let s = try? container.decode(String.self, forKey: key) {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let d = Double(trimmed), d.isFinite else { return nil }
            return d
        }
        return nil
    }

    static func nonEmptyString<K: CodingKey>(in container: KeyedDecodingContainer<K>, forKey key: K) -> String? {
        guard let raw = try? container.decodeIfPresent(String.self, forKey: key) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

public struct DashboardPaymentItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let paymentID: String?
    public let subID: String?
    public let name: String
    public let date: String
    public let amount: Double
    public let currency: String
    public let note: String
    public let subscriptionPurged: Bool

    public init(id: String, paymentID: String? = nil, subID: String? = nil, name: String, date: String, amount: Double, currency: String = "CNY", note: String = "", subscriptionPurged: Bool = false) {
        self.id = id
        self.paymentID = paymentID
        self.subID = subID
        self.name = name
        self.date = date
        self.amount = amount
        self.currency = currency.uppercased()
        self.note = note
        self.subscriptionPurged = subscriptionPurged
    }

    enum CodingKeys: String, CodingKey {
        case id, paymentId, subId, subID, subscriptionId, name, subscriptionName, paymentDate, date, amount, currency, note, subscriptionPurged
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        paymentID = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .paymentId)
        subID = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subscriptionId)
            ?? DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subId)
            ?? DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subID)
        let decodedName = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .name)
            ?? DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subscriptionName)
            ?? "未命名订阅"
        let decodedDate = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .paymentDate)
            ?? DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .date)
            ?? ""
        let explicitID = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .id)
        id = paymentID ?? explicitID ?? "\(subID ?? decodedName)-\(decodedDate)"
        name = decodedName
        date = decodedDate
        amount = DashboardJSONValueHelper.optionalAmount(in: c, forKey: .amount) ?? 0
        currency = (DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .currency) ?? "CNY").uppercased()
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        subscriptionPurged = (try? c.decodeIfPresent(Bool.self, forKey: .subscriptionPurged)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(paymentID, forKey: .paymentId)
        try c.encodeIfPresent(subID, forKey: .subscriptionId)
        try c.encodeIfPresent(subID, forKey: .subId)
        try c.encode(name, forKey: .name)
        try c.encode(date, forKey: .paymentDate)
        try c.encode(date, forKey: .date)
        try c.encode(amount, forKey: .amount)
        try c.encode(currency, forKey: .currency)
        try c.encode(note, forKey: .note)
        if subscriptionPurged {
            try c.encode(subscriptionPurged, forKey: .subscriptionPurged)
        }
    }
}

public struct DashboardUpcomingItem: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let subID: String?
    public let name: String
    public let expiryDate: String
    public let daysRemaining: Int?
    public let amount: Double?
    public let priceState: DashboardPriceState?
    public let currency: String
    public let category: String
    public let subscriptionMode: String
    public let canRenew: Bool?

    public var isOnce: Bool { subscriptionMode == "once" }

    public init(id: String, subID: String? = nil, name: String, expiryDate: String, daysRemaining: Int?, amount: Double? = nil, priceState: DashboardPriceState? = nil, currency: String = "CNY", category: String = "", subscriptionMode: String = "cycle", canRenew: Bool? = nil) {
        self.id = id
        self.subID = subID
        self.name = name
        self.expiryDate = expiryDate
        self.daysRemaining = daysRemaining
        self.amount = amount
        self.priceState = priceState
        self.currency = currency.uppercased()
        self.category = category
        self.subscriptionMode = subscriptionMode
        self.canRenew = canRenew
    }

    enum CodingKeys: String, CodingKey {
        case id, subId, subID, subscriptionId, name, renewalDate, expiryDate, daysUntilRenewal, daysRemaining, amount, priceState, currency, category, subscriptionMode, canRenew
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subID = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subscriptionId)
            ?? DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subId)
            ?? DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subID)
        let decodedName = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .name) ?? "未命名订阅"
        let decodedExpiry = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .renewalDate)
            ?? DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .expiryDate)
            ?? ""
        let explicitID = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .id)
        id = explicitID ?? subID ?? "\(decodedName)-\(decodedExpiry)"
        name = decodedName
        expiryDate = decodedExpiry
        daysRemaining = DashboardJSONValueHelper.strictInt(in: c, forKey: .daysUntilRenewal)
            ?? DashboardJSONValueHelper.strictInt(in: c, forKey: .daysRemaining)
        amount = DashboardJSONValueHelper.optionalAmount(in: c, forKey: .amount)
        if let rawState = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .priceState) {
            priceState = DashboardPriceState(rawValue: rawState.lowercased())
        } else {
            priceState = nil
        }
        currency = (DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .currency) ?? "CNY").uppercased()
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? ""
        subscriptionMode = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .subscriptionMode) ?? "cycle"
        canRenew = try? c.decodeIfPresent(Bool.self, forKey: .canRenew)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(subID, forKey: .subscriptionId)
        try c.encodeIfPresent(subID, forKey: .subId)
        try c.encode(name, forKey: .name)
        try c.encode(expiryDate, forKey: .renewalDate)
        try c.encode(expiryDate, forKey: .expiryDate)
        try c.encodeIfPresent(daysRemaining, forKey: .daysUntilRenewal)
        try c.encodeIfPresent(daysRemaining, forKey: .daysRemaining)
        try c.encodeIfPresent(amount, forKey: .amount)
        try c.encodeIfPresent(priceState, forKey: .priceState)
        try c.encode(currency, forKey: .currency)
        try c.encode(category, forKey: .category)
        try c.encode(subscriptionMode, forKey: .subscriptionMode)
        try c.encodeIfPresent(canRenew, forKey: .canRenew)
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
    public let asOf: String?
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
        asOf: String? = nil,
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
        self.asOf = asOf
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
        case asOf, monthlyExpense, yearlyExpense, recurringExpense, exchangeRatesMeta
        case activeSubscriptions, recentPayments, upcomingRenewals
        case expenseByType, expenseByCategory, schedulerStatus, timezone
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        asOf = DashboardJSONValueHelper.nonEmptyString(in: c, forKey: .asOf)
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
