import Foundation

public enum ChannelFieldKind: String, Sendable, Equatable {
    case secret
    case text
    case select
    case boolSwitch
    case multiline
}

public struct ChannelFieldDescriptor: Identifiable, Equatable, Sendable {
    public let key: String
    public let title: String
    public let kind: ChannelFieldKind
    public let defaultValue: String
    public let options: [String]
    public let boolDefault: Bool

    public var id: String { key }

    public init(
        key: String,
        title: String,
        kind: ChannelFieldKind,
        defaultValue: String = "",
        options: [String] = [],
        boolDefault: Bool = false
    ) {
        self.key = key
        self.title = title
        self.kind = kind
        self.defaultValue = defaultValue
        self.options = options
        self.boolDefault = boolDefault
    }
}

public struct ChannelDescriptor: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let systemImage: String
    public let fields: [ChannelFieldDescriptor]

    public var secretKeys: [String] {
        fields.filter { $0.kind == .secret }.map(\.key)
    }

    public init(
        id: String,
        title: String,
        subtitle: String,
        systemImage: String,
        fields: [ChannelFieldDescriptor]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.fields = fields
    }
}

public enum ChannelCatalog {
    public static let integrationSecretKeys: [String] = [
        "MCP_API_TOKEN",
        "THIRD_PARTY_API_TOKEN"
    ]

    /// All 11 notification channels and exact 32 fields from `channels.csv`.
    public static let all: [ChannelDescriptor] = [
        ChannelDescriptor(
            id: "notifyx",
            title: "NotifyX",
            subtitle: "NotifyX 云推送",
            systemImage: "bell.badge",
            fields: [
                ChannelFieldDescriptor(key: "NOTIFYX_API_KEY", title: "API Key", kind: .secret)
            ]
        ),
        ChannelDescriptor(
            id: "telegram",
            title: "Telegram",
            subtitle: "Bot 机器人消息",
            systemImage: "paperplane",
            fields: [
                ChannelFieldDescriptor(key: "TG_BOT_TOKEN", title: "Bot Token", kind: .secret),
                ChannelFieldDescriptor(key: "TG_CHAT_ID", title: "Chat ID", kind: .text),
                ChannelFieldDescriptor(key: "TG_TOPIC_ID", title: "Topic ID（可选）", kind: .text)
            ]
        ),
        ChannelDescriptor(
            id: "bark",
            title: "Bark",
            subtitle: "iOS 原生推送与深链",
            systemImage: "iphone.radiowaves.left.and.right",
            fields: [
                ChannelFieldDescriptor(key: "BARK_SERVER", title: "服务器地址", kind: .text, defaultValue: "https://api.day.app"),
                ChannelFieldDescriptor(key: "BARK_DEVICE_KEY", title: "Device Key", kind: .secret),
                ChannelFieldDescriptor(key: "BARK_IS_ARCHIVE", title: "保存到 Bark 历史记录", kind: .boolSwitch),
                ChannelFieldDescriptor(key: "BARK_DEEPLINK_ENABLED", title: "点击通知直达 SubsTracker App", kind: .boolSwitch)
            ]
        ),
        ChannelDescriptor(
            id: "email",
            title: "邮件 (Resend)",
            subtitle: "电子邮件通知",
            systemImage: "envelope",
            fields: [
                ChannelFieldDescriptor(key: "RESEND_API_KEY", title: "Resend API Key", kind: .secret),
                ChannelFieldDescriptor(key: "EMAIL_FROM", title: "发件人邮箱", kind: .text),
                ChannelFieldDescriptor(key: "EMAIL_FROM_NAME", title: "发件人名称", kind: .text, defaultValue: "订阅提醒系统"),
                ChannelFieldDescriptor(key: "EMAIL_TO", title: "收件人邮箱", kind: .text)
            ]
        ),
        ChannelDescriptor(
            id: "wechatbot",
            title: "企业微信机器人",
            subtitle: "群机器人 Webhook",
            systemImage: "bubble.left.and.bubble.right",
            fields: [
                ChannelFieldDescriptor(key: "WECHATBOT_WEBHOOK", title: "Webhook 地址", kind: .secret),
                ChannelFieldDescriptor(key: "WECHATBOT_MSG_TYPE", title: "消息类型", kind: .select, defaultValue: "text", options: ["text", "markdown"]),
                ChannelFieldDescriptor(key: "WECHATBOT_AT_MOBILES", title: "@手机号（可选）", kind: .text),
                ChannelFieldDescriptor(key: "WECHATBOT_AT_ALL", title: "@所有人", kind: .boolSwitch)
            ]
        ),
        ChannelDescriptor(
            id: "ntfy",
            title: "ntfy",
            subtitle: "开源订阅推送",
            systemImage: "antenna.radiowaves.left.and.right",
            fields: [
                ChannelFieldDescriptor(key: "NTFY_SERVER", title: "服务器地址", kind: .text, defaultValue: "https://ntfy.sh"),
                ChannelFieldDescriptor(key: "NTFY_TOPIC", title: "Topic", kind: .text),
                ChannelFieldDescriptor(key: "NTFY_TOKEN", title: "访问令牌（可选）", kind: .secret)
            ]
        ),
        ChannelDescriptor(
            id: "wpush",
            title: "WPush",
            subtitle: "WPush 消息通道",
            systemImage: "bolt.horizontal.circle",
            fields: [
                ChannelFieldDescriptor(key: "WPUSH_APIKEY", title: "API Key", kind: .secret),
                ChannelFieldDescriptor(key: "WPUSH_CHANNEL", title: "推送渠道（可选）", kind: .text),
                ChannelFieldDescriptor(key: "WPUSH_TOPIC_CODE", title: "Topic Code（可选）", kind: .text)
            ]
        ),
        ChannelDescriptor(
            id: "gotify",
            title: "Gotify",
            subtitle: "自建推送服务",
            systemImage: "server.rack",
            fields: [
                ChannelFieldDescriptor(key: "GOTIFY_SERVER_URL", title: "服务器地址", kind: .text),
                ChannelFieldDescriptor(key: "GOTIFY_APP_TOKEN", title: "Application Token", kind: .secret)
            ]
        ),
        ChannelDescriptor(
            id: "serverchan",
            title: "Server 酱",
            subtitle: "微信消息推送",
            systemImage: "message",
            fields: [
                ChannelFieldDescriptor(key: "SERVERCHAN_SENDKEY", title: "SendKey", kind: .secret)
            ]
        ),
        ChannelDescriptor(
            id: "pushplus",
            title: "PushPlus",
            subtitle: "一对多推送",
            systemImage: "plus.bubble",
            fields: [
                ChannelFieldDescriptor(key: "PUSHPLUS_TOKEN", title: "Token", kind: .secret),
                ChannelFieldDescriptor(key: "PUSHPLUS_TOPIC", title: "群组编码（可选）", kind: .text),
                ChannelFieldDescriptor(key: "PUSHPLUS_CHANNEL", title: "渠道（可选）", kind: .text)
            ]
        ),
        ChannelDescriptor(
            id: "webhook",
            title: "Webhook",
            subtitle: "自定义 HTTP 回调",
            systemImage: "link",
            fields: [
                ChannelFieldDescriptor(key: "WEBHOOK_URL", title: "目标 URL", kind: .secret),
                ChannelFieldDescriptor(key: "WEBHOOK_METHOD", title: "请求方法", kind: .select, defaultValue: "POST", options: ["POST", "GET", "PUT"]),
                ChannelFieldDescriptor(key: "WEBHOOK_HEADERS", title: "请求头 JSON（可选）", kind: .secret),
                ChannelFieldDescriptor(key: "WEBHOOK_TEMPLATE", title: "消息模板 JSON（可选）", kind: .multiline)
            ]
        )
    ]

    public static var allSecretKeys: [String] {
        all.flatMap(\.secretKeys) + integrationSecretKeys
    }

    public static func descriptor(for id: String) -> ChannelDescriptor? {
        all.first(where: { $0.id == id.lowercased() })
    }

    public static func isConfigured(channel: ChannelDescriptor, in config: SafeConfig) -> Bool {
        let dict = config.dictionary
        let secretKeys = channel.secretKeys
        if !secretKeys.isEmpty {
            let hasAnySecret = secretKeys.contains { key in
                if config.isSecretConfigured(key) { return true }
                if let raw = dict[key] as? String, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return true
                }
                return false
            }
            if hasAnySecret { return true }
        }
        if channel.id == "ntfy" {
            let topic = (dict["NTFY_TOPIC"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !topic.isEmpty
        }
        if channel.id == "email" {
            let to = (dict["EMAIL_TO"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return config.isSecretConfigured("RESEND_API_KEY") && !to.isEmpty
        }
        return false
    }
}

public enum SecretDraftState: Equatable, Sendable {
    case unchanged
    case replace(String)
    case clear
}

public enum ChannelSaveBuilder {
    public static func updatedEnabledNotifiers(
        current: [String],
        targetID: String,
        enabled: Bool
    ) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for item in current {
            let key = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            if !enabled && key == targetID { continue }
            seen.insert(key)
            result.append(key)
        }
        if enabled && !seen.contains(targetID) {
            result.append(targetID)
        }
        return result
    }

    public static func buildSavePayload(
        descriptor: ChannelDescriptor,
        textValues: [String: String],
        boolValues: [String: Bool],
        secretStates: [String: SecretDraftState]
    ) -> [String: Any] {
        var payload: [String: Any] = [:]
        var clearFields: [String] = []

        for field in descriptor.fields {
            switch field.kind {
            case .text, .multiline, .select:
                let raw = (textValues[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                payload[field.key] = raw.isEmpty ? (field.kind == .select ? field.defaultValue : "") : raw
            case .boolSwitch:
                payload[field.key] = boolValues[field.key] ?? field.boolDefault
            case .secret:
                switch secretStates[field.key] ?? .unchanged {
                case .unchanged:
                    break
                case .replace(let value):
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        payload[field.key] = trimmed
                    }
                case .clear:
                    clearFields.append(field.key)
                }
            }
        }

        if !clearFields.isEmpty {
            payload["CLEAR_SECRET_FIELDS"] = clearFields
        }
        return payload
    }

    /// Draft-only overrides for `POST /api/test-notification`.
    /// Strictly omits `CLEAR_SECRET_FIELDS` so test sending never clears stored secrets.
    public static func buildTestOverrides(
        descriptor: ChannelDescriptor,
        textValues: [String: String],
        boolValues: [String: Bool],
        secretStates: [String: SecretDraftState]
    ) -> [String: Any] {
        var payload = buildSavePayload(
            descriptor: descriptor,
            textValues: textValues,
            boolValues: boolValues,
            secretStates: secretStates
        )
        payload.removeValue(forKey: "CLEAR_SECRET_FIELDS")
        return payload
    }

    public static func redactSecrets(in message: String, secrets: [String]) -> String {
        var output = LogRedactor.redact(message)
        for secret in secrets {
            let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 3 {
                output = output.replacingOccurrences(of: trimmed, with: "***")
            }
        }
        return output
    }
}
