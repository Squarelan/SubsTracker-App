import Foundation

public struct BootstrapRepository: Sendable {
    public let client: APIClient
    public let snapshotStore: SnapshotStore

    public init(client: APIClient, snapshotStore: SnapshotStore) {
        self.client = client
        self.snapshotStore = snapshotStore
    }

    public func loadCached() -> CachedSnapshot<BootstrapData>? {
        snapshotStore.loadBootstrap(serverID: client.serverID)
    }

    public func fetchAndCache(now: Date = Date()) async throws -> BootstrapData {
        let (data, _) = try await client.sendData(method: "GET", path: "/api/mobile/bootstrap")
        let envelope = try JSONDecoder().decode(BootstrapEnvelope.self, from: data)
        guard envelope.success, let payload = envelope.data else {
            throw APIError(message: envelope.message ?? "首屏数据格式异常")
        }
        snapshotStore.saveBootstrap(serverID: client.serverID, data: payload, now: now)
        return payload
    }
}
