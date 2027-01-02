import Foundation

public struct ReminderRule: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let type: String
    public let value: Int
    public let unit: String
    public let matchMode: String?
    public let repeatInWindow: String?
    public let repeatInterval: Int?
    public let repeatUntil: String
    public let isEnabled: Bool
    public let createdAt: String?
    public let acknowledgedAt: String?

    public init(
        id: String,
        type: String,
        value: Int,
        unit: String,
        matchMode: String? = nil,
        repeatInWindow: String? = nil,
        repeatInterval: Int? = nil,
        repeatUntil: String = "renewed",
        isEnabled: Bool = true,
        createdAt: String? = nil,
        acknowledgedAt: String? = nil
    ) {
        self.id = id
        self.type = type
        self.value = value
        self.unit = unit
        self.matchMode = matchMode
        self.repeatInWindow = repeatInWindow
        self.repeatInterval = repeatInterval
        self.repeatUntil = repeatUntil
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.acknowledgedAt = acknowledgedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, type, value, unit, matchMode, repeatInWindow, repeatInterval, repeatUntil, isEnabled, createdAt, acknowledgedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "before_expiry"
        value = try c.decodeIfPresent(Int.self, forKey: .value) ?? 0
        unit = try c.decodeIfPresent(String.self, forKey: .unit) ?? "days"
        matchMode = try c.decodeIfPresent(String.self, forKey: .matchMode)
        repeatInWindow = try c.decodeIfPresent(String.self, forKey: .repeatInWindow)
        repeatInterval = try c.decodeIfPresent(Int.self, forKey: .repeatInterval)
        repeatUntil = try c.decodeIfPresent(String.self, forKey: .repeatUntil) ?? "renewed"
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        acknowledgedAt = try c.decodeIfPresent(String.self, forKey: .acknowledgedAt)
    }

    public var summaryText: String {
        let unitLabel = unit == "hours" ? "小时" : "天"
        let prefix: String
        switch type {
        case "on_expiry":
            return "到期当天"
        case "after_expiry":
            prefix = "逾期 \(value) \(unitLabel)"
        default:
            prefix = "提前 \(value) \(unitLabel)"
        }
        if let repeatInWindow, repeatInWindow == "every_hour" {
            if let repeatInterval, repeatInterval > 0 {
                return "\(prefix) · 每 \(repeatInterval) 小时重复"
            }
            return "\(prefix) · 窗口内每小时重复"
        }
        return prefix
    }
}

public struct ReminderRuleTemplate: Codable, Identifiable, Equatable, Sendable {
    public static let systemPreset = ReminderRuleTemplate(
        id: "builtin-7310", name: "系统预设",
        rules: [7, 3, 1].map {
            ReminderRule(id: "", type: "before_expiry", value: $0, unit: "days", matchMode: "exact")
        } + [ReminderRule(id: "", type: "on_expiry", value: 0, unit: "days")]
    )

    public func applicableRules(allowAfterExpiry: Bool) -> [ReminderRule] {
        rules.filter { allowAfterExpiry || $0.type != "after_expiry" }
    }

    public let id: String
    public let name: String
    public let rules: [ReminderRule]

    public init(id: String, name: String, rules: [ReminderRule]) {
        self.id = id
        self.name = name
        self.rules = rules
    }
}
