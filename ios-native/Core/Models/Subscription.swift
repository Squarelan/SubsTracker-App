import Foundation

public struct Subscription: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let subscriptionMode: String
    public let customType: String
    public let category: String
    public let startDate: String?
    public let expiryDate: String // "" when lifetime (encoded as null)
    public let expiryDay: String?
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
    public let expiryAction: String?
    public let retentionDays: Int?
    public let lifecycleState: String
    public let revision: Int
    public let processedAt: String?
    public let purgeAt: String?
    public private(set) var reminderRules: [ReminderRule]

    public func withReminderRules(_ rules: [ReminderRule]) -> Self {
        var copy = self
        copy.reminderRules = rules
        return copy
    }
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
        expiryDate: String = "",
        expiryDay: String? = nil,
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
        expiryAction: String? = nil,
        retentionDays: Int? = nil,
        lifecycleState: String = "normal",
        revision: Int = 0,
        processedAt: String? = nil,
        purgeAt: String? = nil,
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
        self.expiryDay = expiryDay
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
        self.expiryAction = expiryAction
        self.retentionDays = retentionDays
        self.lifecycleState = lifecycleState
        self.revision = revision
        self.processedAt = processedAt
        self.purgeAt = purgeAt
        self.reminderRules = reminderRules
        self.reminderRulesSummary = reminderRulesSummary
        self.reminderUnit = reminderUnit
        self.reminderValue = reminderValue
        self.iconState = iconState
    }

    enum CodingKeys: String, CodingKey {
        case id, name, subscriptionMode, customType, category, startDate, expiryDate, expiryDay
        case periodValue, periodUnit, endOfMonth, notes, amount, currency, lastPaymentDate
        case paymentHistory, isActive, autoRenew, useLunar
        case expiryAction, retentionDays, lifecycleState, revision, processedAt, purgeAt
        case reminderRules, reminderRulesSummary, reminderUnit, reminderValue, iconState
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        subscriptionMode = (try? c.decodeIfPresent(String.self, forKey: .subscriptionMode)) ?? "cycle"
        customType = (try? c.decodeIfPresent(String.self, forKey: .customType)) ?? ""
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? ""
        startDate = try? c.decodeIfPresent(String.self, forKey: .startDate)
        expiryDate = (try? c.decodeIfPresent(String.self, forKey: .expiryDate)) ?? ""
        expiryDay = try? c.decodeIfPresent(String.self, forKey: .expiryDay)
        periodValue = (try? c.decodeIfPresent(Int.self, forKey: .periodValue)) ?? 1
        periodUnit = (try? c.decodeIfPresent(String.self, forKey: .periodUnit)) ?? "month"
        endOfMonth = (try? c.decodeIfPresent(Bool.self, forKey: .endOfMonth)) ?? false
        notes = (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? ""
        amount = try? c.decodeIfPresent(Double.self, forKey: .amount)
        currency = ((try? c.decodeIfPresent(String.self, forKey: .currency)) ?? "CNY").uppercased()
        lastPaymentDate = try? c.decodeIfPresent(String.self, forKey: .lastPaymentDate)
        paymentHistory = (try? c.decodeIfPresent([PaymentRecord].self, forKey: .paymentHistory)) ?? []
        isActive = (try? c.decodeIfPresent(Bool.self, forKey: .isActive)) ?? true
        autoRenew = (try? c.decodeIfPresent(Bool.self, forKey: .autoRenew)) ?? (subscriptionMode == "cycle" || subscriptionMode == "reset")
        useLunar = (try? c.decodeIfPresent(Bool.self, forKey: .useLunar)) ?? false
        expiryAction = try? c.decodeIfPresent(String.self, forKey: .expiryAction)
        retentionDays = try? c.decodeIfPresent(Int.self, forKey: .retentionDays)
        lifecycleState = (try? c.decodeIfPresent(String.self, forKey: .lifecycleState)) ?? "normal"
        revision = (try? c.decodeIfPresent(Int.self, forKey: .revision)) ?? 0
        processedAt = try? c.decodeIfPresent(String.self, forKey: .processedAt)
        purgeAt = try? c.decodeIfPresent(String.self, forKey: .purgeAt)
        reminderRules = (try? c.decodeIfPresent([ReminderRule].self, forKey: .reminderRules)) ?? []
        reminderRulesSummary = try? c.decodeIfPresent(String.self, forKey: .reminderRulesSummary)
        reminderUnit = try? c.decodeIfPresent(String.self, forKey: .reminderUnit)
        reminderValue = try? c.decodeIfPresent(Int.self, forKey: .reminderValue)
        iconState = try? c.decodeIfPresent(SubscriptionIconState.self, forKey: .iconState)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(subscriptionMode, forKey: .subscriptionMode)
        try c.encode(customType, forKey: .customType)
        try c.encode(category, forKey: .category)
        try c.encodeIfPresent(startDate, forKey: .startDate)
        if isLifetime || expiryDate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try c.encodeNil(forKey: .expiryDate)
        } else {
            try c.encode(expiryDate, forKey: .expiryDate)
        }
        try c.encodeIfPresent(expiryDay, forKey: .expiryDay)
        if isOnce || isLifetime {
            try c.encodeNil(forKey: .periodValue)
            try c.encodeNil(forKey: .periodUnit)
        } else {
            try c.encode(periodValue, forKey: .periodValue)
            try c.encode(periodUnit, forKey: .periodUnit)
        }
        try c.encode(endOfMonth, forKey: .endOfMonth)
        try c.encode(notes, forKey: .notes)
        try c.encodeIfPresent(amount, forKey: .amount)
        try c.encode(currency, forKey: .currency)
        try c.encodeIfPresent(lastPaymentDate, forKey: .lastPaymentDate)
        try c.encode(paymentHistory, forKey: .paymentHistory)
        try c.encode(isActive, forKey: .isActive)
        try c.encode(autoRenew, forKey: .autoRenew)
        try c.encode(useLunar, forKey: .useLunar)
        try c.encodeIfPresent(expiryAction, forKey: .expiryAction)
        try c.encodeIfPresent(retentionDays, forKey: .retentionDays)
        try c.encode(lifecycleState, forKey: .lifecycleState)
        try c.encode(revision, forKey: .revision)
        try c.encodeIfPresent(processedAt, forKey: .processedAt)
        try c.encodeIfPresent(purgeAt, forKey: .purgeAt)
        try c.encode(reminderRules, forKey: .reminderRules)
        try c.encodeIfPresent(reminderRulesSummary, forKey: .reminderRulesSummary)
        try c.encodeIfPresent(reminderUnit, forKey: .reminderUnit)
        try c.encodeIfPresent(reminderValue, forKey: .reminderValue)
        // Deliberately omit `iconState` from business writes; icons sync via standalone endpoint.
    }

    public var mode: SubscriptionMode { SubscriptionMode.parse(subscriptionMode) }
    public var isUnknownMode: Bool { mode == .unknown }
    public var isOnce: Bool { mode == .once }
    public var isLifetime: Bool { mode == .lifetime }
    public var isRecurring: Bool { lifecycleState == "normal" && (mode == .cycle || mode == .reset) }
    public var canRenew: Bool { isRecurring }
    public var canScheduleExpiry: Bool {
        lifecycleState == "normal" && isActive && !isLifetime && !isUnknownMode && parsedExpiryDate != nil
    }
    public var canRestore: Bool { lifecycleState == "archived" || lifecycleState == "trashed" }

    public var parsedExpiryDate: Date? {
        guard !isLifetime else { return nil }
        let trimmed = expiryDate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return DateParsing.parseISO8601OrCalendarDay(trimmed)
    }

    public var expiryLabel: String {
        if isLifetime { return "永久有效" }
        if isUnknownMode { return "暂不支持" }
        if let expiryDay, !expiryDay.isEmpty { return expiryDay }
        if !expiryDate.isEmpty { return String(expiryDate.split(separator: "T").first ?? Substring(expiryDate)) }
        return "日期待确认"
    }

    public var periodLabel: String {
        if isLifetime { return "永久" }
        if isOnce { return "一次性" }
        if isUnknownMode { return "暂不支持" }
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
