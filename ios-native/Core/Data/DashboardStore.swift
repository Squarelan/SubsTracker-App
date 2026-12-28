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
    private var requestSeq: Int = 0
    private var activeTask: Task<Void, Never>?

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
        requestSeq += 1
        boundStamp = stamp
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
            refresh(coordinator: coordinator, nowProvider: nowProvider)
        }
    }

    @discardableResult
    public func refresh(
        coordinator: SessionCoordinator,
        nowProvider: @escaping @Sendable () -> Date
    ) -> Task<Void, Never>? {
        guard let stamp = boundStamp else { return nil }
        activeTask?.cancel()
        requestSeq += 1
        let seq = requestSeq
        isRefreshing = true

        let fetcher = self.fetcher
        let task = Task { [weak self] in
            guard let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                await MainActor.run { [weak self] in
                    if self?.requestSeq == seq { self?.isRefreshing = false }
                }
                return
            }
            do {
                let fresh = try await fetcher.fetchStats(client: client)
                let syncedAt = nowProvider()
                guard !Task.isCancelled else { return }
                let stillLatest = await MainActor.run { [weak self] () -> Bool in
                    guard let self else { return false }
                    return self.boundStamp == stamp && self.requestSeq == seq
                }
                guard stillLatest else { return }

                let committed = await coordinator.commitDashboard(fresh, for: stamp, requestSeq: seq, now: syncedAt)
                guard committed, !Task.isCancelled else { return }

                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.requestSeq == seq else { return }
                    self.stats = fresh
                    self.lastSyncedAt = syncedAt
                    self.offlineError = nil
                    self.isRefreshing = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.requestSeq == seq else { return }
                    self.offlineError = error.localizedDescription
                    self.isRefreshing = false
                }
            }
        }
        activeTask = task
        return task
    }
}
