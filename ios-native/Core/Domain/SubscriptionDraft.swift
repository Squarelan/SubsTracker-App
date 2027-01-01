import Foundation

public enum SubscriptionFormMode: Equatable, Sendable {
    case create
    case clone
    case edit
}

public struct SubscriptionWritePayload: Encodable, Equatable, Sendable {
    public let name: String
    public let subscriptionMode: String
    public let customType: String
    public let category: String
    public let startDate: String?
    public let expiryDate: String?
    public let periodValue: Int?
    public let periodUnit: String?
    public let endOfMonth: Bool
    public let notes: String
    public let amount: Double?
    public let currency: String
    public let isActive: Bool
    public let autoRenew: Bool
    public let useLunar: Bool
    public let expiryAction: String?
    public let retentionDays: Int?
    public let deleteConfirmed: Bool?
    public let expectedRevision: Int?
    public let reminderRules: [ReminderRule]

    enum CodingKeys: String, CodingKey {
        case name, subscriptionMode, customType, category, startDate, expiryDate
        case periodValue, periodUnit, endOfMonth, notes, amount, currency
        case isActive, autoRenew, useLunar, expiryAction, retentionDays
        case deleteConfirmed, expectedRevision, reminderRules
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        let isOnce = subscriptionMode == "once"
        let isLifetime = subscriptionMode == "lifetime"
        let isRecurring = !isOnce && !isLifetime
        try c.encode(name, forKey: .name)
        try c.encode(subscriptionMode, forKey: .subscriptionMode)
        try c.encode(customType, forKey: .customType)
        try c.encode(category, forKey: .category)
        if let startDate, !startDate.isEmpty {
            try c.encode(startDate, forKey: .startDate)
        }
        if isLifetime || expiryDate == nil || expiryDate?.isEmpty == true {
            try c.encodeNil(forKey: .expiryDate)
        } else {
            try c.encode(expiryDate, forKey: .expiryDate)
        }
        if isRecurring, let periodValue, let periodUnit {
            try c.encode(periodValue, forKey: .periodValue)
            try c.encode(periodUnit, forKey: .periodUnit)
        } else {
            try c.encodeNil(forKey: .periodValue)
            try c.encodeNil(forKey: .periodUnit)
        }
        try c.encode((isRecurring && !useLunar) ? endOfMonth : false, forKey: .endOfMonth)
        try c.encode(notes, forKey: .notes)
        if let amount {
            try c.encode(amount, forKey: .amount)
        } else {
            try c.encodeNil(forKey: .amount)
        }
        try c.encode(currency, forKey: .currency)
        try c.encode(isActive, forKey: .isActive)
        try c.encode(isRecurring ? autoRenew : false, forKey: .autoRenew)
        try c.encode(isRecurring ? useLunar : false, forKey: .useLunar)
        if isOnce {
            try c.encode(expiryAction ?? "keep", forKey: .expiryAction)
            if (expiryAction ?? "keep") == "delete" {
                try c.encode(retentionDays ?? 7, forKey: .retentionDays)
            } else {
                try c.encodeNil(forKey: .retentionDays)
            }
            if deleteConfirmed == true {
                try c.encode(true, forKey: .deleteConfirmed)
            }
        } else {
            try c.encodeNil(forKey: .expiryAction)
            try c.encodeNil(forKey: .retentionDays)
        }
        if let expectedRevision {
            try c.encode(expectedRevision, forKey: .expectedRevision)
        }
        try c.encode(isLifetime ? [] : reminderRules, forKey: .reminderRules)
    }
}

public struct PaymentUpdatePayload: Encodable, Equatable, Sendable {
    public let date: String
    public let amount: Double
    public let currency: String
    public let note: String

    public init(date: String, amount: Double, currency: String, note: String) {
        self.date = date
        self.amount = amount
        self.currency = currency.uppercased()
        self.note = note
    }
}

public enum OnceAutoDeleteReason: Equatable, Sendable {
    case create
    case switchedMode
    case switchedToDelete
    case advancedExpiry
    case reactivatedExpired
}

public enum OnceAutoDeleteConfirmation: Equatable, Sendable {
    case none
    case required(isAlreadyExpired: Bool, reason: OnceAutoDeleteReason)
}

public struct SubscriptionDraft: Equatable, Sendable {
    public let mode: SubscriptionFormMode
    public let editingID: String?

    public var name: String
    public var customType: String
    public var category: String
    public var amountText: String
    public var currency: String
    public var subscriptionMode: String
    public var expiryAction: String?
    public var deleteConfirmed: Bool
    public var expectedRevision: Int?
    public var periodValueText: String
    public var periodUnit: String
    public var useLunar: Bool
    public var endOfMonth: Bool
    public var autoRenew: Bool
    public var isActive: Bool
    public var startDateString: String?
    public var expiryDateString: String
    public var notes: String
    public var rules: [ReminderRule]

    public static func freshRuleID() -> String {
        let hex = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        return "rule-\(hex)"
    }

    /// Deep-clone reminder rules with fresh IDs and cleared `acknowledgedAt`, preserving `isEnabled`.
    public static func cloneReminderRulesFresh(_ source: [ReminderRule], now: Date = Date()) -> [ReminderRule] {
        let iso = ISO8601DateFormatter().string(from: now)
        return source.map { r in
            ReminderRule(
                id: freshRuleID(),
                type: r.type,
                value: r.value,
                unit: r.unit,
                matchMode: r.matchMode,
                repeatInWindow: r.repeatInWindow,
                repeatInterval: r.repeatInterval,
                repeatUntil: r.repeatUntil,
                isEnabled: r.isEnabled,
                createdAt: iso,
                acknowledgedAt: nil
            )
        }
    }

    public init(
        editingSubscription: Subscription? = nil,
        cloneFrom: Subscription? = nil,
        timezone: String = "Asia/Shanghai",
        defaultRules: [ReminderRule] = [],
        now: Date = Date()
    ) {
        let isEdit = editingSubscription != nil
        let isClone = !isEdit && cloneFrom != nil
        let src = editingSubscription ?? cloneFrom

        self.mode = isEdit ? .edit : (isClone ? .clone : .create)
        self.editingID = isEdit ? editingSubscription?.id : nil

        let rawCurrency = (src?.currency ?? "CNY").uppercased()
        self.currency = CurrencyFormat.symbols.keys.contains(rawCurrency) ? rawCurrency : "CNY"

        if let s = src?.startDate, let parsed = DateParsing.parseISO8601OrCalendarDay(s, defaultTimeZoneID: timezone) {
            self.startDateString = CalendarDay.formatYYYYMMDD(parsed, timezone: timezone)
        } else {
            self.startDateString = nil
        }

        if let parsedExp = src?.parsedExpiryDate {
            self.expiryDateString = CalendarDay.formatYYYYMMDD(parsedExp, timezone: timezone)
        } else if (src?.subscriptionMode ?? "cycle") == "lifetime" {
            self.expiryDateString = ""
        } else {
            let plus30 = Calendar(identifier: .gregorian).date(byAdding: .day, value: 30, to: now) ?? now
            self.expiryDateString = CalendarDay.formatYYYYMMDD(plus30, timezone: timezone)
        }

        let isLifetimeSrc = (src?.subscriptionMode ?? "cycle") == "lifetime"
        let isOnceSrc = (src?.subscriptionMode ?? "cycle") == "once"
        let lunar = (isLifetimeSrc || isOnceSrc) ? false : (src?.useLunar ?? false)
        self.useLunar = lunar
        self.endOfMonth = (lunar || isLifetimeSrc || isOnceSrc) ? false : (src?.endOfMonth ?? false)

        if isLifetimeSrc {
            self.rules = []
        } else if isClone, let cloneFrom {
            self.rules = cloneFrom.reminderRules.isEmpty
                ? []
                : Self.cloneReminderRulesFresh(cloneFrom.reminderRules, now: now)
        } else if isEdit, let editingSubscription {
            self.rules = editingSubscription.reminderRules
        } else {
            self.rules = defaultRules
        }

        if let src {
            self.name = isClone ? "\(src.name) 副本" : src.name
            self.customType = src.customType
            self.category = src.category
            self.amountText = src.amount.map { String(format: "%.2f", $0) } ?? ""
            self.subscriptionMode = src.subscriptionMode
            self.expiryAction = isOnceSrc ? (src.expiryAction ?? (isEdit ? "keep" : "delete")) : nil
            self.deleteConfirmed = false
            self.expectedRevision = isEdit ? src.revision : nil
            self.periodValueText = "\(src.periodValue)"
            self.periodUnit = src.periodUnit
            self.autoRenew = (isOnceSrc || isLifetimeSrc) ? false : src.autoRenew
            self.isActive = src.isActive
            self.notes = src.notes
        } else {
            self.name = ""
            self.customType = ""
            self.category = ""
            self.amountText = ""
            self.subscriptionMode = "cycle"
            self.expiryAction = nil
            self.deleteConfirmed = false
            self.expectedRevision = nil
            self.periodValueText = "1"
            self.periodUnit = "month"
            self.autoRenew = true
            self.isActive = true
            self.notes = ""
        }
    }

    public func validate() -> [String: String] {
        var errors: [String: String] = [:]
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors["name"] = "请填写订阅名称"
        }

        let rawAmount = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawAmount.isEmpty {
            let eval = ExprParser.evaluate(rawAmount)
            if !eval.ok || eval.value == nil {
                errors["amount"] = "金额算式无效：\(eval.error ?? "请检查输入")"
            } else if let val = eval.value, val < 0 {
                errors["amount"] = "金额不能为负数"
            }
        }

        let isOnce = subscriptionMode == "once"
        let isLifetime = subscriptionMode == "lifetime"
        let isRecurring = !isOnce && !isLifetime

        if isRecurring {
            let trimmedPeriod = periodValueText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let pv = Int(trimmedPeriod) {
                if pv < 1 || pv > 1000 {
                    errors["period"] = "周期数值必须为 1–1000 的整数"
                }
            } else {
                errors["period"] = "周期数值必须为 1–1000 的整数"
            }
        }

        if !isLifetime {
            guard let expSolar = SolarDate.parse(expiryDateString) else {
                errors["expiry"] = "到期日期格式无效（YYYY-MM-DD）"
                return errors
            }
            if isRecurring && useLunar && !(LunarCalendar.minYear...LunarCalendar.maxYear).contains(expSolar.year) {
                errors["expiry"] = "农历仅支持 1900–2100 年"
            }
            if isOnce, let start = startDateString?.trimmingCharacters(in: .whitespacesAndNewlines),
               !start.isEmpty, let startSolar = SolarDate.parse(start), expSolar.yyyyMMdd < startSolar.yyyyMMdd {
                errors["expiry"] = "到期日期不能早于开始日期"
            }
        }
        if isOnce && rules.contains(where: { $0.type == "after_expiry" }) {
            errors["reminderRules"] = "一次性模式不支持到期后重复提醒规则"
        }
        if let start = startDateString, !start.isEmpty, SolarDate.parse(start) == nil {
            errors["start"] = "开始日期格式无效（YYYY-MM-DD）"
        }
        return errors
    }

    private static func normalizedDayKey(_ raw: String?, timezone: String) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let display = CalendarDay.displayDate(trimmed, timezone: timezone)
        return (display.count == 10 && display != "—") ? display : nil
    }

    /// Mirrors server `normalizeMode()` confirmation contract for `once` + `expiryAction == "delete"`.
    public func onceAutoDeleteConfirmation(
        isEdit: Bool,
        editing: Subscription?,
        timezone: String,
        now: Date
    ) -> OnceAutoDeleteConfirmation {
        guard subscriptionMode == "once",
              (expiryAction ?? "keep") == "delete",
              !deleteConfirmed else {
            return .none
        }
        let todayDay = CalendarDay.formatYYYYMMDD(now, timezone: timezone)
        let nextExpiryDay = Self.normalizedDayKey(expiryDateString, timezone: timezone)
        let isExpiredNow = nextExpiryDay.map { $0 < todayDay } ?? false

        if !isEdit || editing == nil {
            return .required(isAlreadyExpired: isExpiredNow, reason: .create)
        }
        guard let editing else {
            return .required(isAlreadyExpired: isExpiredNow, reason: .create)
        }
        if editing.subscriptionMode != "once" {
            return .required(isAlreadyExpired: isExpiredNow, reason: .switchedMode)
        }
        if (editing.expiryAction ?? "keep") != "delete" {
            return .required(isAlreadyExpired: isExpiredNow, reason: .switchedToDelete)
        }
        let prevDay = Self.normalizedDayKey(editing.expiryDay, timezone: timezone)
            ?? Self.normalizedDayKey(editing.expiryDate, timezone: timezone)
        if let prevDay, let nextExpiryDay, nextExpiryDay < prevDay {
            return .required(isAlreadyExpired: isExpiredNow, reason: .advancedExpiry)
        }
        if !editing.isActive && isActive && isExpiredNow {
            return .required(isAlreadyExpired: true, reason: .reactivatedExpired)
        }
        return .none
    }

    /// Returns true when toggling a disabled, already-expired `once(delete)` subscription back active
    /// requires explicit user confirmation (`deleteConfirmed: true`), matching server `toggle-status`.
    public static func needsExpiredOnceReactivationConfirm(
        subscription: Subscription,
        nextActive: Bool,
        timezone: String,
        now: Date
    ) -> Bool {
        guard !subscription.isActive,
              nextActive,
              subscription.isOnce,
              subscription.expiryAction == "delete" else {
            return false
        }
        let todayDay = CalendarDay.formatYYYYMMDD(now, timezone: timezone)
        let expiryDay = normalizedDayKey(subscription.expiryDay, timezone: timezone)
            ?? normalizedDayKey(subscription.expiryDate, timezone: timezone)
        guard let expiryDay else { return false }
        return expiryDay < todayDay
    }

    public func toPayload() -> SubscriptionWritePayload {
        let isOnce = subscriptionMode == "once"
        let isLifetime = subscriptionMode == "lifetime"
        let isRecurring = !isOnce && !isLifetime
        let rawAmount = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount: Double?
        if rawAmount.isEmpty {
            amount = nil
        } else {
            let eval = ExprParser.evaluate(rawAmount)
            amount = (eval.ok ? eval.value : nil)
        }
        let periodValue = max(1, min(1000, Int(periodValueText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1))
        let trimmedStart = startDateString?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAction = isOnce ? (expiryAction ?? "keep") : nil

        return SubscriptionWritePayload(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            subscriptionMode: subscriptionMode,
            customType: customType.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category.trimmingCharacters(in: .whitespacesAndNewlines),
            startDate: (trimmedStart?.isEmpty == false) ? trimmedStart : nil,
            expiryDate: isLifetime ? nil : expiryDateString.trimmingCharacters(in: .whitespacesAndNewlines),
            periodValue: isRecurring ? periodValue : nil,
            periodUnit: isRecurring ? periodUnit : nil,
            endOfMonth: (isRecurring && !useLunar) ? endOfMonth : false,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            amount: amount,
            currency: currency.uppercased(),
            isActive: isActive,
            autoRenew: isRecurring ? autoRenew : false,
            useLunar: isRecurring ? useLunar : false,
            expiryAction: resolvedAction,
            retentionDays: (isOnce && resolvedAction == "delete") ? 7 : nil,
            deleteConfirmed: (isOnce && deleteConfirmed) ? true : nil,
            expectedRevision: expectedRevision,
            reminderRules: isLifetime ? [] : rules
        )
    }

    public func fingerprint() -> String {
        let ruleSig = rules
            .map { "\($0.type)|\($0.value)|\($0.unit)|\($0.matchMode ?? "")|\($0.repeatInWindow ?? "")|\($0.repeatInterval ?? 0)|\($0.repeatUntil)|\($0.isEnabled)" }
            .joined(separator: ";")
        return [
            name.trimmingCharacters(in: .whitespacesAndNewlines),
            customType.trimmingCharacters(in: .whitespacesAndNewlines),
            category.trimmingCharacters(in: .whitespacesAndNewlines),
            amountText.trimmingCharacters(in: .whitespacesAndNewlines),
            currency.uppercased(),
            subscriptionMode,
            expiryAction ?? "",
            periodValueText.trimmingCharacters(in: .whitespacesAndNewlines),
            periodUnit,
            "\(useLunar)",
            "\(useLunar ? false : endOfMonth)",
            "\(autoRenew)",
            "\(isActive)",
            startDateString ?? "",
            expiryDateString,
            notes.trimmingCharacters(in: .whitespacesAndNewlines),
            ruleSig,
        ].joined(separator: "||")
    }
}
