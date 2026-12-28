import Foundation

public struct NotifyLogEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let timestamp: String
    public let subId: String
    public let ruleId: String?
    public let channel: String
    public let status: String
    public let title: String?
    public let content: String?
    public let error: String?
}

public struct NotifyLogsPage: Codable, Equatable, Sendable {
    public let logs: [NotifyLogEntry]
    public let cursor: String?
    public let hasMore: Bool
    public let truncated: Bool
}

public struct SchedulerLogEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let startedAt: String
    public let finishedAt: String
    public let timezone: String
    public let status: String
    public let checkedCount: Int
    public let matchedCount: Int
    public let sentCount: Int
    public let reason: String?
}
