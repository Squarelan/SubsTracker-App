import Foundation

public struct SafeConfig: Codable, Equatable, Sendable {
    public let rawJSONData: Data

    public init(rawJSONData: Data = Data("{}".utf8)) {
        self.rawJSONData = rawJSONData
    }

    public init(dictionary: [String: Any]) {
        self.rawJSONData = (try? JSONSerialization.data(withJSONObject: dictionary, options: [])) ?? Data("{}".utf8)
    }

    public var dictionary: [String: Any] {
        (try? JSONSerialization.jsonObject(with: rawJSONData) as? [String: Any]) ?? [:]
    }

    public init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        let jsonValue = try single.decode(JSONValue.self)
        self.rawJSONData = try JSONEncoder().encode(jsonValue)
    }

    public func encode(to encoder: Encoder) throws {
        let jsonValue = (try? JSONDecoder().decode(JSONValue.self, from: rawJSONData)) ?? .object([:])
        var single = encoder.singleValueContainer()
        try single.encode(jsonValue)
    }

    public var adminUsername: String { dictionary["ADMIN_USERNAME"] as? String ?? "admin" }
    public var timezone: String { dictionary["TIMEZONE"] as? String ?? "Asia/Shanghai" }
    public var themeMode: String { dictionary["THEME_MODE"] as? String ?? "system" }
    public var showLunar: Bool { dictionary["SHOW_LUNAR"] as? Bool ?? false }
    public var notifyEveryAllowedHour: Bool { dictionary["NOTIFY_EVERY_ALLOWED_HOUR"] as? Bool ?? false }
    public var mcpEnabled: Bool { (dictionary["MCP_ENABLED"] as? Bool) ?? true }
    public var isDefaultPassword: Bool { dictionary["IS_DEFAULT_PASSWORD"] as? Bool ?? false }
    public var debugLogs: Bool { dictionary["DEBUG_LOGS"] as? Bool ?? false }
    public var paymentHistoryLimit: Int {
        (dictionary["PAYMENT_HISTORY_LIMIT"] as? NSNumber)?.intValue ?? 100
    }
    public var notificationHours: [String] {
        (dictionary["NOTIFICATION_HOURS"] as? [Any])?.map { "\($0)" } ?? []
    }
    public var enabledNotifiers: [String] {
        (dictionary["ENABLED_NOTIFIERS"] as? [Any])?.map { "\($0)" } ?? []
    }
    public var reminderRuleTemplates: [ReminderRuleTemplate] {
        reminderTemplateResult.templates
    }

    public var reminderTemplateResult: (templates: [ReminderRuleTemplate], incomplete: Bool) {
        guard let raw = dictionary["REMINDER_RULE_TEMPLATES"] else { return ([], false) }
        guard let entries = raw as? [Any] else { return ([], true) }
        var seen = Set<String>()
        let templates = entries.compactMap { entry -> ReminderRuleTemplate? in
            guard let object = entry as? [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: object),
                  let item = try? JSONDecoder().decode(ReminderRuleTemplate.self, from: data),
                  !item.id.isEmpty, !item.name.isEmpty, !item.rules.isEmpty,
                  seen.insert(item.id).inserted else { return nil }
            return item
        }
        return (templates, templates.count != entries.count)
    }
    public func isSecretConfigured(_ key: String) -> Bool {
        dictionary["\(key)_CONFIGURED"] as? Bool ?? false
    }
}

public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let b): try container.encode(b)
        case .number(let n): try container.encode(n)
        case .string(let s): try container.encode(s)
        case .array(let a): try container.encode(a)
        case .object(let o): try container.encode(o)
        }
    }
}
