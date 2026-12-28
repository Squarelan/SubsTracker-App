import Combine
import Foundation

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
    private let fetcher: any BootstrapFetching
    private var requestSeq: Int = 0
    private var activeTask: Task<Void, Never>?

    public init(fetcher: any BootstrapFetching = DefaultBootstrapFetcher()) {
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
        if autoRefresh {
            refresh(coordinator: coordinator, snapshotStore: snapshotStore, nowProvider: nowProvider)
        }
    }

    @discardableResult
    public func refresh(
        coordinator: SessionCoordinator,
        snapshotStore: SnapshotStore,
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
                let fresh = try await fetcher.fetchBootstrap(client: client)
                let syncedAt = nowProvider()

                // Check task cancellation & latest request BEFORE serialized commit to coordinator.
                guard !Task.isCancelled else { return }
                let stillLatest = await MainActor.run { [weak self] () -> Bool in
                    guard let self else { return false }
                    return self.boundStamp == stamp && self.requestSeq == seq
                }
                guard stillLatest else { return }

                let committed = await coordinator.commitBootstrap(
                    fresh,
                    for: stamp,
                    requestSeq: seq,
                    now: syncedAt
                )
                guard committed, !Task.isCancelled else { return }

                await MainActor.run { [weak self] in
                    guard let self,
                          self.boundStamp == stamp,
                          self.requestSeq == seq else {
                        return
                    }
                    self.data = fresh
                    self.lastSyncedAt = syncedAt
                    self.offlineError = nil
                    self.isRefreshing = false
                    self.dataVersion += 1
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      await coordinator.isCurrent(stamp: stamp) else {
                    return
                }
                await MainActor.run { [weak self] in
                    guard let self,
                          self.boundStamp == stamp,
                          self.requestSeq == seq else {
                        return
                    }
                    self.isRefreshing = false
                    self.offlineError = error.localizedDescription
                }
            }
        }
        activeTask = task
        return task
    }

    public func clearFilterAndQuery() {
        filter = SubscriptionFilterState(tab: filter.tab)
        searchQuery = ""
    }

    public func invalidateAndRefresh(
        coordinator: SessionCoordinator,
        snapshotStore: SnapshotStore,
        nowProvider: @escaping @Sendable () -> Date
    ) async {
        let task = refresh(coordinator: coordinator, snapshotStore: snapshotStore, nowProvider: nowProvider)
        await task?.value
    }

    public func appendCategoryIfMissing(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let existing = data else { return }
        if existing.categories.contains(trimmed) { return }
        var cats = existing.categories
        cats.append(trimmed)
        let updated = BootstrapData(
            version: existing.version,
            serverTime: existing.serverTime,
            timezone: existing.timezone,
            config: existing.config,
            categories: cats,
            subscriptions: existing.subscriptions
        )
        self.data = updated
        self.dataVersion += 1
    }
}
