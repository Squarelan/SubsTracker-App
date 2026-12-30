import Combine
import Foundation

public struct NotifyLogFilter: Equatable, Sendable {
    public var subID: String?
    public var channel: String?
    public var status: String? // nil | "success" | "failed"

    public init(subID: String? = nil, channel: String? = nil, status: String? = nil) {
        self.subID = subID
        self.channel = channel
        self.status = status
    }

    public var isEmpty: Bool {
        (subID ?? "").isEmpty && (channel ?? "").isEmpty && (status ?? "").isEmpty
    }
}

/// In-memory logs store (never persisted to disk).
/// Cancels stale pagination on filter changes, deduplicates by `key`, stops on repeated/empty cursor,
/// and preserves existing rows when loading additional pages fails.
@MainActor
public final class LogsStore: ObservableObject {
    @Published public private(set) var notifyLogs: [NotifyLogEntry] = []
    @Published public private(set) var notifyCursor: String?
    @Published public private(set) var notifyHasMore: Bool = false
    @Published public private(set) var notifyTruncated: Bool = false
    @Published public private(set) var isLoadingNotify: Bool = false
    @Published public private(set) var isAppendingNotify: Bool = false
    @Published public private(set) var notifyError: String?
    @Published public private(set) var notifyAppendError: String?
    @Published public var filter: NotifyLogFilter = .init()

    @Published public private(set) var schedulerLogs: [SchedulerLogEntry] = []
    @Published public private(set) var isLoadingScheduler: Bool = false
    @Published public private(set) var schedulerError: String?

    @Published public private(set) var boundStamp: SessionStamp?

    private let fetcher: any LogsFetching
    private var notifySeq: Int = 0
    private var schedulerSeq: Int = 0
    private var seenKeys: Set<String> = []
    private var seenCursors: Set<String> = []
    private var notifyTask: Task<Void, Never>?
    private var schedulerTask: Task<Void, Never>?

    public init(fetcher: any LogsFetching = DefaultLogsFetcher()) {
        self.fetcher = fetcher
    }

    public func bind(stamp: SessionStamp?) {
        guard stamp != boundStamp else { return }
        notifyTask?.cancel()
        schedulerTask?.cancel()
        notifySeq += 1
        schedulerSeq += 1
        boundStamp = stamp

        filter = .init()
        notifyLogs = []
        notifyCursor = nil
        notifyHasMore = false
        notifyTruncated = false
        notifyError = nil
        notifyAppendError = nil
        isLoadingNotify = false
        isAppendingNotify = false
        seenKeys.removeAll()
        seenCursors.removeAll()

        schedulerLogs = []
        schedulerError = nil
        isLoadingScheduler = false
    }

    public func applyFilter(_ next: NotifyLogFilter, coordinator: SessionCoordinator) {
        filter = next
        reloadNotifyLogs(coordinator: coordinator)
    }

    public func reloadNotifyLogs(coordinator: SessionCoordinator, limit: Int = 50) {
        guard let stamp = boundStamp else { return }
        notifyTask?.cancel()
        notifySeq += 1
        let seq = notifySeq
        let currentFilter = filter

        isLoadingNotify = true
        isAppendingNotify = false
        notifyError = nil
        notifyAppendError = nil
        notifyCursor = nil
        notifyHasMore = false
        notifyTruncated = false
        seenCursors.removeAll()

        let fetcher = self.fetcher
        notifyTask = Task { [weak self] in
            guard let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                await MainActor.run { [weak self] in
                    if self?.notifySeq == seq { self?.isLoadingNotify = false }
                }
                return
            }
            do {
                let page = try await fetcher.fetchNotifyLogs(
                    client: client,
                    subID: currentFilter.subID,
                    channel: currentFilter.channel,
                    status: currentFilter.status,
                    limit: limit,
                    cursor: nil
                )
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.notifySeq == seq else { return }
                    self.seenKeys.removeAll()
                    var unique: [NotifyLogEntry] = []
                    for entry in page.logs {
                        if self.seenKeys.insert(entry.key).inserted {
                            unique.append(entry)
                        }
                    }
                    self.notifyLogs = unique
                    self.notifyTruncated = page.truncated
                    let nextCursor = page.cursor?.trimmingCharacters(in: .whitespacesAndNewlines)
                    if page.hasMore, let nextCursor, !nextCursor.isEmpty {
                        self.notifyCursor = nextCursor
                        self.notifyHasMore = true
                        self.seenCursors.insert(nextCursor)
                    } else {
                        self.notifyCursor = nil
                        self.notifyHasMore = false
                    }
                    self.isLoadingNotify = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.notifySeq == seq else { return }
                    self.notifyError = error.localizedDescription
                    self.isLoadingNotify = false
                }
            }
        }
    }

    public func loadMoreNotifyLogs(coordinator: SessionCoordinator, limit: Int = 50) {
        guard let stamp = boundStamp,
              notifyHasMore,
              !isLoadingNotify,
              !isAppendingNotify,
              let cursor = notifyCursor,
              !cursor.isEmpty else {
            return
        }
        notifySeq += 1
        let seq = notifySeq
        let currentFilter = filter
        isAppendingNotify = true
        notifyAppendError = nil

        let fetcher = self.fetcher
        notifyTask = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    if let self, self.notifySeq == seq {
                        self.isAppendingNotify = false
                    }
                }
            }
            guard let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                return
            }
            do {
                let page = try await fetcher.fetchNotifyLogs(
                    client: client,
                    subID: currentFilter.subID,
                    channel: currentFilter.channel,
                    status: currentFilter.status,
                    limit: limit,
                    cursor: cursor
                )
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.notifySeq == seq else { return }
                    var addedCount = 0
                    for entry in page.logs {
                        if self.seenKeys.insert(entry.key).inserted {
                            self.notifyLogs.append(entry)
                            addedCount += 1
                        }
                    }
                    let nextCursor = page.cursor?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let repeatedCursor = nextCursor.map { self.seenCursors.contains($0) } ?? true
                    if addedCount > 0 && page.hasMore, let nextCursor, !nextCursor.isEmpty, !repeatedCursor {
                        self.notifyCursor = nextCursor
                        self.notifyHasMore = true
                        self.seenCursors.insert(nextCursor)
                    } else {
                        self.notifyCursor = nil
                        self.notifyHasMore = false
                    }
                    self.isAppendingNotify = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.notifySeq == seq else { return }
                    self.notifyAppendError = error.localizedDescription
                    self.isAppendingNotify = false
                }
            }
        }
    }

    public func refreshSchedulerLogs(coordinator: SessionCoordinator, limit: Int = 30) {
        guard let stamp = boundStamp else { return }
        schedulerTask?.cancel()
        schedulerSeq += 1
        let seq = schedulerSeq
        isLoadingScheduler = true
        schedulerError = nil

        let fetcher = self.fetcher
        schedulerTask = Task { [weak self] in
            guard let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                await MainActor.run { [weak self] in
                    if self?.schedulerSeq == seq { self?.isLoadingScheduler = false }
                }
                return
            }
            do {
                let logs = try await fetcher.fetchSchedulerLogs(client: client, limit: limit)
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.schedulerSeq == seq else { return }
                    self.schedulerLogs = logs
                    self.schedulerError = nil
                    self.isLoadingScheduler = false
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, await coordinator.isCurrent(stamp: stamp) else { return }
                await MainActor.run { [weak self] in
                    guard let self, self.boundStamp == stamp, self.schedulerSeq == seq else { return }
                    self.schedulerError = error.localizedDescription
                    self.isLoadingScheduler = false
                }
            }
        }
    }
}
