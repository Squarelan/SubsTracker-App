import Foundation

public protocol BootstrapFetching: Sendable {
    func fetchBootstrap(client: APIClient) async throws -> BootstrapData
}

public struct DefaultBootstrapFetcher: BootstrapFetching {
    public init() {}

    public func fetchBootstrap(client: APIClient) async throws -> BootstrapData {
        try await BootstrapRepository(client: client).fetch()
    }
}

/// Pure fetch & decode repository. Persistence MUST go through SessionCoordinator.commitBootstrap
/// so cache writes are strictly serialized against session switches, logouts, removals, and newer requests.
public struct BootstrapRepository: Sendable {
    public let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func fetch() async throws -> BootstrapData {
        let (data, _) = try await client.sendData(method: "GET", path: "/api/mobile/bootstrap")
        let envelope = try JSONDecoder().decode(BootstrapEnvelope.self, from: data)
        guard envelope.success, let payload = envelope.data else {
            throw APIError(message: envelope.message ?? "首屏数据格式异常")
        }
        return payload
    }
}
