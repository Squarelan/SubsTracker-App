import Foundation

public struct SubscriptionHistoryItem: Codable, Identifiable, Equatable, Sendable {
    public let subscription: Subscription
    public let lifecycleState: String
    public let revision: Int
    public let processedAt: String?
    public let purgeAt: String?
    public let retentionDays: Int?
    public let canRestore: Bool

    public var id: String { subscription.id }
    public var name: String { subscription.name }
    public var expiryDay: String? { subscription.expiryDay }
    public var expiryDate: String? { subscription.expiryDate.isEmpty ? nil : subscription.expiryDate }
    public var amount: Double? { subscription.amount }
    public var currency: String { subscription.currency }

    public init(
        subscription: Subscription,
        lifecycleState: String,
        revision: Int,
        processedAt: String? = nil,
        purgeAt: String? = nil,
        retentionDays: Int? = nil,
        canRestore: Bool = false
    ) {
        self.subscription = subscription
        self.lifecycleState = lifecycleState
        self.revision = revision
        self.processedAt = processedAt
        self.purgeAt = purgeAt
        self.retentionDays = retentionDays
        self.canRestore = canRestore
    }

    enum CodingKeys: String, CodingKey {
        case lifecycleState, revision, processedAt, purgeAt, retentionDays, canRestore
    }

    public init(from decoder: Decoder) throws {
        let sub = try Subscription(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subscription = sub
        lifecycleState = (try? c.decodeIfPresent(String.self, forKey: .lifecycleState)) ?? sub.lifecycleState
        revision = (try? c.decodeIfPresent(Int.self, forKey: .revision)) ?? sub.revision
        processedAt = try? c.decodeIfPresent(String.self, forKey: .processedAt)
        purgeAt = try? c.decodeIfPresent(String.self, forKey: .purgeAt)
        retentionDays = try? c.decodeIfPresent(Int.self, forKey: .retentionDays)
        canRestore = (try? c.decodeIfPresent(Bool.self, forKey: .canRestore)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        try subscription.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(lifecycleState, forKey: .lifecycleState)
        try c.encode(revision, forKey: .revision)
        try c.encodeIfPresent(processedAt, forKey: .processedAt)
        try c.encodeIfPresent(purgeAt, forKey: .purgeAt)
        try c.encodeIfPresent(retentionDays, forKey: .retentionDays)
        try c.encode(canRestore, forKey: .canRestore)
    }
}

public struct SubscriptionHistoryPage: Codable, Equatable, Sendable {
    public let state: String
    public let items: [SubscriptionHistoryItem]
    public let nextCursor: String?
    public let serverNow: String?
    public let retentionDays: Int
    public let timezone: String

    public init(
        state: String,
        items: [SubscriptionHistoryItem],
        nextCursor: String? = nil,
        serverNow: String? = nil,
        retentionDays: Int = 7,
        timezone: String = "Asia/Shanghai"
    ) {
        self.state = state
        self.items = items
        self.nextCursor = nextCursor
        self.serverNow = serverNow
        self.retentionDays = retentionDays
        self.timezone = timezone
    }

    enum CodingKeys: String, CodingKey {
        case state, items, nextCursor, serverNow, retentionDays, timezone
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = (try? c.decodeIfPresent(String.self, forKey: .state)) ?? "trashed"
        items = (try? c.decodeIfPresent([SubscriptionHistoryItem].self, forKey: .items)) ?? []
        nextCursor = try? c.decodeIfPresent(String.self, forKey: .nextCursor)
        serverNow = try? c.decodeIfPresent(String.self, forKey: .serverNow)
        retentionDays = (try? c.decodeIfPresent(Int.self, forKey: .retentionDays)) ?? 7
        timezone = (try? c.decodeIfPresent(String.self, forKey: .timezone)) ?? "Asia/Shanghai"
    }
}
