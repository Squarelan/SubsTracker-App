import Combine
import Foundation

@MainActor
public final class DashboardStore: ObservableObject {
    @Published public private(set) var stats: DashboardStats?
    @Published public private(set) var lastSyncedAt: Date?
    @Published public private(set) var isRefreshing: Bool = false
    @Published public private(set) var offlineError: String?
    @Published public private(set) var boundStamp: SessionStamp?

    private let fetcher: any DashboardFetching
    private var localOpID: Int = 0
    private var activeTask: Task<Void, Never>?
    private weak var boundSnapshotStore: SnapshotStore?

    public init(fetcher: any DashboardFetching = DefaultDashboardFetcher()) {
        self.fetcher = fetcher
    }

    public func bind(
        stamp: SessionStamp?,
        coordinator: SessionCoordinator,
        snapshotStore: SnapshotStore,
        nowProvider: @escaping @Sendable () -> Date,
        autoRefresh: Bool = true
    ) {
        guard stamp != boundStamp else { return }
        activeTask?.cancel()
        localOpID += 1
        boundStamp = stamp
        boundSnapshotStore = stamp == nil ? nil : snapshotStore
        offlineError = nil

        guard let stamp else {
            stats = nil
            lastSyncedAt = nil
            isRefreshing = false
            return
        }

        if let cached = snapshotStore.loadDashboard(serverID: stamp.serverID) {
            stats = cached.data
            lastSyncedAt = cached.savedAt
        } else {
            stats = nil
            lastSyncedAt = nil
        }

        if autoRefresh {
            refresh(coordinator: coordinator, snapshotStore: snapshotStore, nowProvider: nowProvider)
        }
    }

    @discardableResult
    public func refresh(
        coordinator: SessionCoordinator,
        snapshotStore: SnapshotStore? = nil,
        nowProvider: @escaping @Sendable () -> Date
    ) -> Task<Void, Never>? {
        guard let stamp = boundStamp else { return nil }
        let store = snapshotStore ?? boundSnapshotStore
        activeTask?.cancel()
        localOpID += 1
        let opID = localOpID
        isRefreshing = true

        let fetcher = self.fetcher
        let task = Task { [weak self] in
            guard let ticket = await coordinator.issueDashboardTicket(for: stamp),
                  let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                await MainActor.run { [weak self] in
                    if self?.boundStamp == stamp && self?.localOpID == opID {
                        self?.isRefreshing = false
                    }
                }
                return
            }
            do {
                let fresh = try await fetcher.fetchStats(client: client)
                let syncedAt = nowProvider()
                guard !Task.isCancelled else { return }
                let stillLatest = await MainActor.run { [weak self] () -> Bool in
                    guard let self else { return false }
                    return self.boundStamp == stamp && self.localOpID == opID
                }
                guard stillLatest else { return }

                let committed = await coordinator.commitDashboard(fresh, for: stamp, requestSeq: ticket, now: syncedAt)
                guard !Task.isCancelled else { return }

                if committed {
                    await MainActor.run { [weak self] in
                        guard let self, self.boundStamp == stamp, self.localOpID == opID else { return }
                        self.stats = fresh
                        self.lastSyncedAt = syncedAt
                        self.offlineError = nil
                        self.isRefreshing = false
                    }
                } else {
                    let stillCurrentSession = await coordinator.isCurrent(stamp: stamp)
                    await MainActor.run { [weak self] in
                        guard let self, self.boundStamp == stamp, self.localOpID == opID else { return }
                        self.isRefreshing = false
                        if stillCurrentSession,
                           let latest = store?.loadDashboard(serverID: stamp.serverID) {
                            self.stats = latest.data
                            self.lastSyncedAt = latest.savedAt
                            self.offlineError = nil
                        }
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                let stillCurrentSession = await coordinator.isCurrent(stamp: stamp)
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.localOpID == opID else { return }
                    self.isRefreshing = false
                    if stillCurrentSession {
                        self.offlineError = error.localizedDescription
                    }
                }
            }
        }
        activeTask = task
        return task
    }
}
