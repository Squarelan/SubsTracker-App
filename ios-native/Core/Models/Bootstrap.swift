import Foundation

public struct BootstrapCapabilities: Codable, Equatable, Sendable {
    public let subscriptionIcons: Bool?
    public let subscriptionModes: SubscriptionModesCapability?

    public init(subscriptionIcons: Bool? = nil, subscriptionModes: SubscriptionModesCapability? = nil) {
        self.subscriptionIcons = subscriptionIcons
        self.subscriptionModes = subscriptionModes
    }

    enum CodingKeys: String, CodingKey {
        case subscriptionIcons
        case subscriptionModes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let flag = try? c.decodeIfPresent(Bool.self, forKey: .subscriptionIcons) {
            subscriptionIcons = flag
        } else if let obj = try? c.decodeIfPresent([String: Bool].self, forKey: .subscriptionIcons) {
            subscriptionIcons = obj["enabled"] ?? true
        } else {
            subscriptionIcons = nil
        }
        subscriptionModes = try? c.decodeIfPresent(SubscriptionModesCapability.self, forKey: .subscriptionModes)
    }
}

public struct BootstrapData: Codable, Equatable, Sendable {
    public let version: String
    public let serverTime: String
    public let timezone: String
    public let config: SafeConfig
    public let categories: [String]
    public let subscriptions: [Subscription]
    public let capabilities: BootstrapCapabilities?

    public var supportsSubscriptionIcons: Bool {
        capabilities?.subscriptionIcons == true
    }

    public var supportsSubscriptionModes: Bool {
        (capabilities?.subscriptionModes?.version ?? 0) >= 1
    }

    public init(
        version: String,
        serverTime: String,
        timezone: String,
        config: SafeConfig,
        categories: [String],
        subscriptions: [Subscription],
        capabilities: BootstrapCapabilities? = nil
    ) {
        self.version = version
        self.serverTime = serverTime
        self.timezone = timezone
        self.config = config
        self.categories = categories
        self.subscriptions = subscriptions
        self.capabilities = capabilities
    }

    enum CodingKeys: String, CodingKey {
        case version, serverTime, timezone, config, categories, subscriptions, capabilities
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
        serverTime = try c.decodeIfPresent(String.self, forKey: .serverTime) ?? ""
        let decodedConfig = try c.decodeIfPresent(SafeConfig.self, forKey: .config) ?? SafeConfig()
        config = decodedConfig
        timezone = try c.decodeIfPresent(String.self, forKey: .timezone) ?? decodedConfig.timezone
        categories = try c.decodeIfPresent([String].self, forKey: .categories) ?? []
        subscriptions = try c.decodeIfPresent([Subscription].self, forKey: .subscriptions) ?? []
        capabilities = try c.decodeIfPresent(BootstrapCapabilities.self, forKey: .capabilities)
    }
}

public struct BootstrapEnvelope: Codable, Sendable {
    public let success: Bool
    public let data: BootstrapData?
    public let message: String?
}
