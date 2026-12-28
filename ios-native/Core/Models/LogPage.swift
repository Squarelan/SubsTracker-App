import Foundation

/// Redacts credentials, tokens, bot keys, and sensitive URL query parameters from logs
/// before displaying or copying to the clipboard.
public enum LogRedactor {
    private static let patterns: [(NSRegularExpression, String)] = {
        let defs: [(String, String)] = [
            // Authorization: Bearer <token>
            (#"(?i)\b(bearer)\s+[A-Za-z0-9\-._~+/]+=*"#, "$1 ***"),
            // Telegram bot tokens: bot123456:ABC-DEF...
            (#"\bbot\d+:[A-Za-z0-9_\-]{10,}\b"#, "bot***"),
            // Sensitive URL query params
            (#"(?i)([?&](?:token|key|secret|apikey|api_key|access_token|sign|signature|password|passwd|auth|webhook)=)[^&\s\"]+"#, "$1***"),
            // JSON string fields holding secrets
            (#"(?i)(\"(?:token|secret|password|apikey|api_key|key|authorization|webhookurl|webhook_url)\"\s*:\s*\")[^\"]*(\")"#, "$1***$2"),
        ]
        return defs.compactMap { pattern, template in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            return (regex, template)
        }
    }()

    public static func redact(_ input: String) -> String {
        guard !input.isEmpty else { return input }
        var result = input
        for (regex, template) in patterns {
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
        }
        return result
    }
}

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
    public let rawSummary: String?

    public var isSuccess: Bool { status.lowercased() == "success" }

    public init(
        key: String,
        timestamp: String,
        subId: String,
        ruleId: String? = nil,
        channel: String,
        status: String,
        title: String? = nil,
        content: String? = nil,
        error: String? = nil,
        rawSummary: String? = nil
    ) {
        self.key = key
        self.timestamp = timestamp
        self.subId = subId
        self.ruleId = ruleId
        self.channel = channel
        self.status = status
        self.title = title
        self.content = content
        self.error = error
        self.rawSummary = rawSummary
    }

    enum CodingKeys: String, CodingKey {
        case key, timestamp, subId, ruleId, channel, status, title, content, error, raw
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? UUID().uuidString
        timestamp = (try? c.decodeIfPresent(String.self, forKey: .timestamp)) ?? ""
        subId = (try? c.decodeIfPresent(String.self, forKey: .subId)) ?? ""
        ruleId = try? c.decodeIfPresent(String.self, forKey: .ruleId)
        channel = (try? c.decodeIfPresent(String.self, forKey: .channel)) ?? ""
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "failed"
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        content = try? c.decodeIfPresent(String.self, forKey: .content)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        if let rawStr = try? c.decodeIfPresent(String.self, forKey: .raw) {
            rawSummary = rawStr
        } else if let rawVal = try? c.decodeIfPresent(JSONValue.self, forKey: .raw),
                  let data = try? JSONEncoder().encode(rawVal),
                  let text = String(data: data, encoding: .utf8) {
            rawSummary = text
        } else {
            rawSummary = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(timestamp, forKey: .timestamp)
        try c.encode(subId, forKey: .subId)
        try c.encodeIfPresent(ruleId, forKey: .ruleId)
        try c.encode(channel, forKey: .channel)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(content, forKey: .content)
        try c.encodeIfPresent(error, forKey: .error)
        try c.encodeIfPresent(rawSummary, forKey: .raw)
    }

    public func redactedSummaryText() -> String {
        var lines: [String] = []
        lines.append("[\(status.uppercased())] \(channel) · \(timestamp)")
        if !subId.isEmpty { lines.append("订阅 ID: \(subId)") }
        if let title, !title.isEmpty { lines.append("标题: \(LogRedactor.redact(title))") }
        if let content, !content.isEmpty { lines.append("内容: \(LogRedactor.redact(content))") }
        if let error, !error.isEmpty { lines.append("错误: \(LogRedactor.redact(error))") }
        if let rawSummary, !rawSummary.isEmpty { lines.append("详情: \(LogRedactor.redact(rawSummary))") }
        return lines.joined(separator: "\n")
    }
}

public struct NotifyLogsPage: Codable, Equatable, Sendable {
    public let logs: [NotifyLogEntry]
    public let cursor: String?
    public let hasMore: Bool
    public let truncated: Bool

    public init(logs: [NotifyLogEntry], cursor: String? = nil, hasMore: Bool = false, truncated: Bool = false) {
        self.logs = logs
        self.cursor = cursor
        self.hasMore = hasMore
        self.truncated = truncated
    }

    enum CodingKeys: String, CodingKey {
        case logs, cursor, hasMore, truncated
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        logs = (try? c.decodeIfPresent([NotifyLogEntry].self, forKey: .logs)) ?? []
        cursor = try? c.decodeIfPresent(String.self, forKey: .cursor)
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
        truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
    }
}

public struct SchedulerLogEntry: Codable, Identifiable, Equatable, Sendable {
    public var id: String { key }
    public let key: String
    public let startedAt: String
    public let finishedAt: String
    public let timezone: String
    public let currentHour: String
    public let configuredHours: [String]
    public let inWindow: Bool
    public let status: String
    public let checkedCount: Int
    public let matchedCount: Int
    public let dedupedCount: Int
    public let sentCount: Int
    public let autoRenewedCount: Int
    public let attempted: Int?
    public let successCount: Int?
    public let failedCount: Int?
    public let reason: String?

    public init(
        key: String,
        startedAt: String,
        finishedAt: String,
        timezone: String = "UTC",
        currentHour: String = "",
        configuredHours: [String] = [],
        inWindow: Bool = false,
        status: String = "ok",
        checkedCount: Int = 0,
        matchedCount: Int = 0,
        dedupedCount: Int = 0,
        sentCount: Int = 0,
        autoRenewedCount: Int = 0,
        attempted: Int? = nil,
        successCount: Int? = nil,
        failedCount: Int? = nil,
        reason: String? = nil
    ) {
        self.key = key
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.timezone = timezone
        self.currentHour = currentHour
        self.configuredHours = configuredHours
        self.inWindow = inWindow
        self.status = status
        self.checkedCount = checkedCount
        self.matchedCount = matchedCount
        self.dedupedCount = dedupedCount
        self.sentCount = sentCount
        self.autoRenewedCount = autoRenewedCount
        self.attempted = attempted
        self.successCount = successCount
        self.failedCount = failedCount
        self.reason = reason
    }

    private struct SendResult: Codable {
        let attempted: Int?
        let successCount: Int?
        let failedCount: Int?
    }

    enum CodingKeys: String, CodingKey {
        case key, startedAt, finishedAt, timezone, currentHour, configuredHours
        case inWindow, status, checkedCount, matchedCount, dedupedCount
        case sentCount, autoRenewedCount, sendResult, reason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decodeIfPresent(String.self, forKey: .key)) ?? UUID().uuidString
        startedAt = (try? c.decodeIfPresent(String.self, forKey: .startedAt)) ?? ""
        finishedAt = (try? c.decodeIfPresent(String.self, forKey: .finishedAt)) ?? ""
        timezone = (try? c.decodeIfPresent(String.self, forKey: .timezone)) ?? "UTC"
        currentHour = (try? c.decodeIfPresent(String.self, forKey: .currentHour)) ?? ""
        configuredHours = (try? c.decodeIfPresent([String].self, forKey: .configuredHours)) ?? []
        inWindow = (try? c.decodeIfPresent(Bool.self, forKey: .inWindow)) ?? false
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "ok"
        checkedCount = (try? c.decodeIfPresent(Int.self, forKey: .checkedCount)) ?? 0
        matchedCount = (try? c.decodeIfPresent(Int.self, forKey: .matchedCount)) ?? 0
        dedupedCount = (try? c.decodeIfPresent(Int.self, forKey: .dedupedCount)) ?? 0
        sentCount = (try? c.decodeIfPresent(Int.self, forKey: .sentCount)) ?? 0
        autoRenewedCount = (try? c.decodeIfPresent(Int.self, forKey: .autoRenewedCount)) ?? 0
        let sr = try? c.decodeIfPresent(SendResult.self, forKey: .sendResult)
        attempted = sr?.attempted
        successCount = sr?.successCount
        failedCount = sr?.failedCount
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(finishedAt, forKey: .finishedAt)
        try c.encode(timezone, forKey: .timezone)
        try c.encode(currentHour, forKey: .currentHour)
        try c.encode(configuredHours, forKey: .configuredHours)
        try c.encode(inWindow, forKey: .inWindow)
        try c.encode(status, forKey: .status)
        try c.encode(checkedCount, forKey: .checkedCount)
        try c.encode(matchedCount, forKey: .matchedCount)
        try c.encode(dedupedCount, forKey: .dedupedCount)
        try c.encode(sentCount, forKey: .sentCount)
        try c.encode(autoRenewedCount, forKey: .autoRenewedCount)
        if attempted != nil || successCount != nil || failedCount != nil {
            try c.encode(SendResult(attempted: attempted, successCount: successCount, failedCount: failedCount), forKey: .sendResult)
        }
        try c.encodeIfPresent(reason, forKey: .reason)
    }
}
