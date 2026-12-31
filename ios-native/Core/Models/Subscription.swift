import Foundation

public struct Subscription: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let subscriptionMode: String
    public let customType: String
    public let category: String
    public let startDate: String?
    public let expiryDate: String
    public let periodValue: Int
    public let periodUnit: String
    public let endOfMonth: Bool
    public let notes: String
    public let amount: Double?
    public let currency: String
    public let lastPaymentDate: String?
    public let paymentHistory: [PaymentRecord]
    public let isActive: Bool
    public let autoRenew: Bool
    public let useLunar: Bool
    public let reminderRules: [ReminderRule]
    public let reminderRulesSummary: String?
    public let reminderUnit: String?
    public let reminderValue: Int?
    public let iconState: SubscriptionIconState?

    public init(
        id: String,
        name: String,
        subscriptionMode: String = "cycle",
        customType: String = "",
        category: String = "",
        startDate: String? = nil,
        expiryDate: String,
        periodValue: Int = 1,
        periodUnit: String = "month",
        endOfMonth: Bool = false,
        notes: String = "",
        amount: Double? = nil,
        currency: String = "CNY",
        lastPaymentDate: String? = nil,
        paymentHistory: [PaymentRecord] = [],
        isActive: Bool = true,
        autoRenew: Bool = true,
        useLunar: Bool = false,
        reminderRules: [ReminderRule] = [],
        reminderRulesSummary: String? = nil,
        reminderUnit: String? = nil,
        reminderValue: Int? = nil,
        iconState: SubscriptionIconState? = nil
    ) {
        self.id = id
        self.name = name
        self.subscriptionMode = subscriptionMode
        self.customType = customType
        self.category = category
        self.startDate = startDate
        self.expiryDate = expiryDate
        self.periodValue = periodValue
        self.periodUnit = periodUnit
        self.endOfMonth = endOfMonth
        self.notes = notes
        self.amount = amount
        self.currency = currency.uppercased()
        self.lastPaymentDate = lastPaymentDate
        self.paymentHistory = paymentHistory
        self.isActive = isActive
        self.autoRenew = autoRenew
        self.useLunar = useLunar
        self.reminderRules = reminderRules
        self.reminderRulesSummary = reminderRulesSummary
        self.reminderUnit = reminderUnit
        self.reminderValue = reminderValue
        self.iconState = iconState
    }

    enum CodingKeys: String, CodingKey {
        case id, name, subscriptionMode, customType, category, startDate, expiryDate
        case periodValue, periodUnit, endOfMonth, notes, amount, currency, lastPaymentDate
        case paymentHistory, isActive, autoRenew, useLunar, reminderRules
        case reminderRulesSummary, reminderUnit, reminderValue, iconState
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        subscriptionMode = try c.decodeIfPresent(String.self, forKey: .subscriptionMode) ?? "cycle"
        customType = try c.decodeIfPresent(String.self, forKey: .customType) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
        expiryDate = try c.decodeIfPresent(String.self, forKey: .expiryDate) ?? ""
        periodValue = try c.decodeIfPresent(Int.self, forKey: .periodValue) ?? 1
        periodUnit = try c.decodeIfPresent(String.self, forKey: .periodUnit) ?? "month"
        endOfMonth = try c.decodeIfPresent(Bool.self, forKey: .endOfMonth) ?? false
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        amount = try c.decodeIfPresent(Double.self, forKey: .amount)
        currency = (try c.decodeIfPresent(String.self, forKey: .currency) ?? "CNY").uppercased()
        lastPaymentDate = try c.decodeIfPresent(String.self, forKey: .lastPaymentDate)
        paymentHistory = try c.decodeIfPresent([PaymentRecord].self, forKey: .paymentHistory) ?? []
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        autoRenew = try c.decodeIfPresent(Bool.self, forKey: .autoRenew) ?? true
        useLunar = try c.decodeIfPresent(Bool.self, forKey: .useLunar) ?? false
        reminderRules = try c.decodeIfPresent([ReminderRule].self, forKey: .reminderRules) ?? []
        reminderRulesSummary = try c.decodeIfPresent(String.self, forKey: .reminderRulesSummary)
        reminderUnit = try c.decodeIfPresent(String.self, forKey: .reminderUnit)
        reminderValue = try c.decodeIfPresent(Int.self, forKey: .reminderValue)
        iconState = try c.decodeIfPresent(SubscriptionIconState.self, forKey: .iconState)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(subscriptionMode, forKey: .subscriptionMode)
        try c.encode(customType, forKey: .customType)
        try c.encode(category, forKey: .category)
        try c.encodeIfPresent(startDate, forKey: .startDate)
        try c.encode(expiryDate, forKey: .expiryDate)
        try c.encode(periodValue, forKey: .periodValue)
        try c.encode(periodUnit, forKey: .periodUnit)
        try c.encode(endOfMonth, forKey: .endOfMonth)
        try c.encode(notes, forKey: .notes)
        try c.encodeIfPresent(amount, forKey: .amount)
        try c.encode(currency, forKey: .currency)
        try c.encodeIfPresent(lastPaymentDate, forKey: .lastPaymentDate)
        try c.encode(paymentHistory, forKey: .paymentHistory)
        try c.encode(isActive, forKey: .isActive)
        try c.encode(autoRenew, forKey: .autoRenew)
        try c.encode(useLunar, forKey: .useLunar)
        try c.encode(reminderRules, forKey: .reminderRules)
        try c.encodeIfPresent(reminderRulesSummary, forKey: .reminderRulesSummary)
        try c.encodeIfPresent(reminderUnit, forKey: .reminderUnit)
        try c.encodeIfPresent(reminderValue, forKey: .reminderValue)
        // Deliberately omit `iconState` from business writes; icons sync via standalone endpoint.
    }

    public var parsedExpiryDate: Date? {
        DateParsing.parseISO8601OrCalendarDay(expiryDate)
    }

    public var periodLabel: String {
        if periodValue == 1 && periodUnit == "month" { return "每月" }
        if periodValue == 3 && periodUnit == "month" { return "每季" }
        if periodValue == 6 && periodUnit == "month" { return "每半年" }
        if periodValue == 1 && periodUnit == "year" { return "每年" }
        let unitText: String
        switch periodUnit {
        case "day": unitText = "天"
        case "year": unitText = "年"
        default: unitText = "个月"
        }
        return "每 \(periodValue) \(unitText)"
    }
}
