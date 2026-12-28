import Foundation

public protocol LogsFetching: Sendable {
    func fetchNotifyLogs(
        client: APIClient,
        subID: String?,
        channel: String?,
        status: String?,
        limit: Int,
        cursor: String?
    ) async throws -> NotifyLogsPage

    func fetchSchedulerLogs(client: APIClient, limit: Int) async throws -> [SchedulerLogEntry]
}

public struct DefaultLogsFetcher: LogsFetching {
    public init() {}

    public func fetchNotifyLogs(
        client: APIClient,
        subID: String?,
        channel: String?,
        status: String?,
        limit: Int,
        cursor: String?
    ) async throws -> NotifyLogsPage {
        try await LogsRepository(client: client).fetchNotifyLogs(
            subID: subID,
            channel: channel,
            status: status,
            limit: limit,
            cursor: cursor
        )
    }

    public func fetchSchedulerLogs(client: APIClient, limit: Int) async throws -> [SchedulerLogEntry] {
        try await LogsRepository(client: client).fetchSchedulerLogs(limit: limit)
    }
}

public struct LogsRepository: Sendable {
    public let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func fetchNotifyLogs(
        subID: String? = nil,
        channel: String? = nil,
        status: String? = nil,
        limit: Int = 50,
        cursor: String? = nil
    ) async throws -> NotifyLogsPage {
        var items: [URLQueryItem] = [URLQueryItem(name: "limit", value: "\(limit)")]
        if let subID = subID?.trimmingCharacters(in: .whitespacesAndNewlines), !subID.isEmpty {
            items.append(URLQueryItem(name: "subId", value: subID))
        }
        if let channel = channel?.trimmingCharacters(in: .whitespacesAndNewlines), !channel.isEmpty {
            items.append(URLQueryItem(name: "channel", value: channel))
        }
        if let status = status?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty {
            items.append(URLQueryItem(name: "status", value: status))
        }
        if let cursor = cursor?.trimmingCharacters(in: .whitespacesAndNewlines), !cursor.isEmpty {
            items.append(URLQueryItem(name: "cursor", value: cursor))
        }
        let (data, _) = try await client.sendData(method: "GET", path: "/api/notification-logs", queryItems: items)
        return try JSONDecoder().decode(NotifyLogsPage.self, from: data)
    }

    public func fetchSchedulerLogs(limit: Int = 30) async throws -> [SchedulerLogEntry] {
        struct Envelope: Decodable {
            let logs: [SchedulerLogEntry]?
        }
        let (data, _) = try await client.sendData(
            method: "GET",
            path: "/api/scheduler-logs",
            queryItems: [URLQueryItem(name: "limit", value: "\(limit)")]
        )
        return (try JSONDecoder().decode(Envelope.self, from: data)).logs ?? []
    }
}
