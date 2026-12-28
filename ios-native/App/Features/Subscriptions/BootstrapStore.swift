import Foundation
import SubsTrackerCore

@MainActor
public final class BootstrapStore: ObservableObject {
    @Published public private(set) var data: BootstrapData?
    @Published public private(set) var lastSyncedAt: Date?
    @Published public private(set) var isRefreshing: Bool = false
    @Published public private(set) var offlineError: String?
    @Published public private(set) var dataVersion: Int = 0

    @Published public var filter: SubscriptionFilterState = .init()
    @Published public var searchQuery: String = ""

    @Published public private(set) var boundStamp: SessionStamp?
    private var requestSeq: Int = 0
    private var activeTask: Task<Void, Never>?

    public init() {}

    public func bind(stamp: SessionStamp?, coordinator: SessionCoordinator, snapshotStore: SnapshotStore, nowProvider: @escaping @Sendable () -> Date) {
        guard stamp != boundStamp else { return }
        activeTask?.cancel()
        requestSeq += 1
        boundStamp = stamp

        // Reset session-scoped filters & query whenever server/epoch changes.
        filter = .init()
        searchQuery = ""
        offlineError = nil

        guard let stamp else {
            data = nil
            lastSyncedAt = nil
            isRefreshing = false
            dataVersion += 1
            return
        }

        if let cached = snapshotStore.loadBootstrap(serverID: stamp.serverID) {
            data = cached.data
            lastSyncedAt = cached.savedAt
        } else {
            data = nil
            lastSyncedAt = nil
        }
        dataVersion += 1
        refresh(coordinator: coordinator, snapshotStore: snapshotStore, nowProvider: nowProvider)
    }

    public func refresh(coordinator: SessionCoordinator, snapshotStore: SnapshotStore, nowProvider: @escaping @Sendable () -> Date) {
        guard let stamp = boundStamp else { return }
        activeTask?.cancel()
        requestSeq += 1
        let seq = requestSeq
        isRefreshing = true

        activeTask = Task { [weak self] in
            guard let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                await MainActor.run { [weak self] in
                    if self?.requestSeq == seq { self?.isRefreshing = false }
                }
                return
            }
            let repo = BootstrapRepository(client: client, snapshotStore: snapshotStore)
            do {
                let fresh = try await repo.fetchAndCache(now: nowProvider())
                guard await coordinator.isCurrent(stamp: stamp),
                      let self,
                      self.boundStamp == stamp,
                      self.requestSeq == seq else {
                    return
                }
                self.data = fresh
                self.lastSyncedAt = nowProvider()
                self.offlineError = nil
                self.isRefreshing = false
                self.dataVersion += 1
            } catch is CancellationError {
                return
            } catch {
                guard await coordinator.isCurrent(stamp: stamp),
                      let self,
                      self.boundStamp == stamp,
                      self.requestSeq == seq else {
                    return
                }
                self.isRefreshing = false
                self.offlineError = error.localizedDescription
            }
        }
    }

    public func clearFilterAndQuery() {
        filter = SubscriptionFilterState(tab: filter.tab)
        searchQuery = ""
    }
}
