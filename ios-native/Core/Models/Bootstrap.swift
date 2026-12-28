import Foundation

public struct BootstrapData: Codable, Equatable, Sendable {
    public let version: String
    public let serverTime: String
    public let timezone: String
    public let config: SafeConfig
    public let categories: [String]
    public let subscriptions: [Subscription]

    public init(
        version: String,
        serverTime: String,
        timezone: String,
        config: SafeConfig,
        categories: [String],
        subscriptions: [Subscription]
    ) {
        self.version = version
        self.serverTime = serverTime
        self.timezone = timezone
        self.config = config
        self.categories = categories
        self.subscriptions = subscriptions
    }

    enum CodingKeys: String, CodingKey {
        case version, serverTime, timezone, config, categories, subscriptions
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
    }
}

public struct BootstrapEnvelope: Codable, Sendable {
    public let success: Bool
    public let data: BootstrapData?
    public let message: String?
}
