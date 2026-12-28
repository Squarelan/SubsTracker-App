import Foundation

public protocol DashboardFetching: Sendable {
    func fetchStats(client: APIClient) async throws -> DashboardStats
}

public struct DefaultDashboardFetcher: DashboardFetching {
    public init() {}

    public func fetchStats(client: APIClient) async throws -> DashboardStats {
        try await DashboardRepository(client: client).fetchStats()
    }
}

public struct DashboardRepository: Sendable {
    public let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    /// Pure fetch/decode with zero disk writes; persistence is serialized by `SessionCoordinator`.
    public func fetchStats() async throws -> DashboardStats {
        struct Envelope: Decodable {
            let success: Bool?
            let message: String?
            let data: DashboardStats?
        }
        let (raw, _) = try await client.sendData(method: "GET", path: "/api/dashboard/stats")
        let env = try JSONDecoder().decode(Envelope.self, from: raw)
        guard env.success != false, let stats = env.data else {
            throw APIError(message: env.message ?? "仪表盘数据格式异常")
        }
        return stats
    }
}
