import Foundation

public struct CachedSnapshot<T: Sendable>: Sendable {
    public let data: T
    public let savedAt: Date

    public init(data: T, savedAt: Date) {
        self.data = data
        self.savedAt = savedAt
    }
}

public final class SnapshotStore: @unchecked Sendable {
    private let lock = NSLock()
    private let defaults: UserDefaults
    private let namespace: String

    public init(defaults: UserDefaults = .standard, namespace: String) {
        self.defaults = defaults
        self.namespace = namespace
    }

    private func bootstrapKey(_ serverID: String) -> String { "\(namespace).cache.bootstrap.\(serverID)" }
    private func bootstrapTSKey(_ serverID: String) -> String { "\(namespace).cache.bootstrap_ts.\(serverID)" }
    private func dashboardKey(_ serverID: String) -> String { "\(namespace).cache.dashboard.v2.\(serverID)" }
    private func dashboardTSKey(_ serverID: String) -> String { "\(namespace).cache.dashboard_ts.v2.\(serverID)" }
    private func legacyDashboardKey(_ serverID: String) -> String { "\(namespace).cache.dashboard.\(serverID)" }
    private func legacyDashboardTSKey(_ serverID: String) -> String { "\(namespace).cache.dashboard_ts.\(serverID)" }

    public func loadBootstrap(serverID: String) -> CachedSnapshot<BootstrapData>? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: bootstrapKey(serverID)),
              let decoded = try? JSONDecoder().decode(BootstrapData.self, from: data) else {
            return nil
        }
        let savedAt = defaults.object(forKey: bootstrapTSKey(serverID)) as? Date ?? Date()
        return CachedSnapshot(data: decoded, savedAt: savedAt)
    }

    public func saveBootstrap(serverID: String, data: BootstrapData, now: Date = Date()) {
        guard let encoded = try? JSONEncoder().encode(data) else { return }
        lock.lock()
        defer { lock.unlock() }
        defaults.set(encoded, forKey: bootstrapKey(serverID))
        defaults.set(now, forKey: bootstrapTSKey(serverID))
    }

    public func loadDashboard(serverID: String) -> CachedSnapshot<DashboardStats>? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = defaults.data(forKey: dashboardKey(serverID)),
              let decoded = try? JSONDecoder().decode(DashboardStats.self, from: data) else {
            return nil
        }
        let savedAt = defaults.object(forKey: dashboardTSKey(serverID)) as? Date ?? Date()
        return CachedSnapshot(data: decoded, savedAt: savedAt)
    }

    public func saveDashboard(serverID: String, stats: DashboardStats, now: Date = Date()) {
        guard let encoded = try? JSONEncoder().encode(stats) else { return }
        lock.lock()
        defer { lock.unlock() }
        defaults.set(encoded, forKey: dashboardKey(serverID))
        defaults.set(now, forKey: dashboardTSKey(serverID))
    }

    public func clear(serverID: String) {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: bootstrapKey(serverID))
        defaults.removeObject(forKey: bootstrapTSKey(serverID))
        defaults.removeObject(forKey: dashboardKey(serverID))
        defaults.removeObject(forKey: dashboardTSKey(serverID))
        defaults.removeObject(forKey: legacyDashboardKey(serverID))
        defaults.removeObject(forKey: legacyDashboardTSKey(serverID))
    }
}
