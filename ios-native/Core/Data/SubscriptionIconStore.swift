import Combine
import Foundation

public struct IconFlushSummary: Equatable, Sendable {
    public let applied: Int
    public let conflicts: Int
    public let failed: Int
    public let skipped: Bool

    public init(applied: Int = 0, conflicts: Int = 0, failed: Int = 0, skipped: Bool = false) {
        self.applied = applied
        self.conflicts = conflicts
        self.failed = failed
        self.skipped = skipped
    }

    public var hasPendingLeft: Bool { conflicts > 0 || failed > 0 }
}

public struct PendingIconMutation: Codable, Identifiable, Equatable, Sendable {
    public var id: String { subscriptionID }
    public let subscriptionID: String
    public let expectedRevision: Int
    public let mutationID: String
    public let icon: SubscriptionIconPreference
    public let createdAt: TimeInterval

    public init(
        subscriptionID: String,
        expectedRevision: Int,
        mutationID: String,
        icon: SubscriptionIconPreference,
        createdAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.subscriptionID = subscriptionID
        self.expectedRevision = expectedRevision
        self.mutationID = mutationID
        self.icon = icon
        self.createdAt = createdAt
    }
}

public struct IconConflictRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String { subscriptionID }
    public let subscriptionID: String
    public let localIcon: SubscriptionIconPreference
    public let localMutationID: String
    public let localExpectedRevision: Int
    public let serverState: SubscriptionIconState?
    public let message: String
    public let recordedAt: TimeInterval

    public init(
        subscriptionID: String,
        localIcon: SubscriptionIconPreference,
        localMutationID: String,
        localExpectedRevision: Int,
        serverState: SubscriptionIconState?,
        message: String = "图标已被其他设备更新",
        recordedAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.subscriptionID = subscriptionID
        self.localIcon = localIcon
        self.localMutationID = localMutationID
        self.localExpectedRevision = localExpectedRevision
        self.serverState = serverState
        self.message = message
        self.recordedAt = recordedAt
    }
}

private struct ServerIconSyncBucket: Codable {
    var confirmed: [String: SubscriptionIconState] = [:]
    var pending: [String: PendingIconMutation] = [:]
    var conflicts: [String: IconConflictRecord] = [:]
}

/// Persistent per-server icon sync queue, confirmed revision cache, and 409 conflict store.
@MainActor
public final class SubscriptionIconStore: ObservableObject, IconSyncClearing {
    @Published public private(set) var revisionTick: Int = 0

    private let defaults: UserDefaults
    private let keyPrefix: String
    private var buckets: [String: ServerIconSyncBucket] = [:]
    private var flushingServers: Set<String> = []

    public init(
        defaults: UserDefaults = .standard,
        namespace: String = "subscription.icon.sync.v1"
    ) {
        self.defaults = defaults
        self.keyPrefix = namespace
    }

    private func storageKey(for serverID: String) -> String {
        "\(keyPrefix).\(serverID.utf8.count):\(serverID)"
    }

    private func loadBucket(for serverID: String) -> ServerIconSyncBucket {
        if let cached = buckets[serverID] {
            return cached
        }
        guard let data = defaults.data(forKey: storageKey(for: serverID)),
              let decoded = try? JSONDecoder().decode(ServerIconSyncBucket.self, from: data) else {
            let empty = ServerIconSyncBucket()
            buckets[serverID] = empty
            return empty
        }
        buckets[serverID] = decoded
        return decoded
    }

    private func persist(_ bucket: ServerIconSyncBucket, for serverID: String) {
        buckets[serverID] = bucket
        if let data = try? JSONEncoder().encode(bucket) {
            defaults.set(data, forKey: storageKey(for: serverID))
        }
        revisionTick += 1
    }

    public func confirmedState(serverID: String, subscriptionID: String) -> SubscriptionIconState? {
        loadBucket(for: serverID).confirmed[subscriptionID]
    }

    public func pendingMutation(serverID: String, subscriptionID: String) -> PendingIconMutation? {
        loadBucket(for: serverID).pending[subscriptionID]
    }

    public func pendingMutations(serverID: String) -> [PendingIconMutation] {
        Array(loadBucket(for: serverID).pending.values).sorted { $0.createdAt < $1.createdAt }
    }

    public func conflictRecord(serverID: String, subscriptionID: String) -> IconConflictRecord? {
        loadBucket(for: serverID).conflicts[subscriptionID]
    }

    public func conflictRecords(serverID: String) -> [IconConflictRecord] {
        Array(loadBucket(for: serverID).conflicts.values).sorted { $0.recordedAt < $1.recordedAt }
    }

    public func effectiveState(serverID: String?, subscription: Subscription) -> SubscriptionIconState? {
        let remote = subscription.iconState
        guard let serverID, !serverID.isEmpty else { return remote }
        let bucket = loadBucket(for: serverID)
        if let conflict = bucket.conflicts[subscription.id] {
            return SubscriptionIconState(
                revision: conflict.serverState?.revision ?? conflict.localExpectedRevision,
                icon: conflict.localIcon
            )
        }
        if let pending = bucket.pending[subscription.id] {
            return SubscriptionIconState(
                revision: pending.expectedRevision,
                icon: pending.icon
            )
        }
        let confirmed = bucket.confirmed[subscription.id]
        if let remote, confirmed == nil || remote.revision >= confirmed!.revision {
            return remote
        }
        return confirmed ?? remote
    }

    public func saveConfirmed(serverID: String, subscriptionID: String, state: SubscriptionIconState) {
        var bucket = loadBucket(for: serverID)
        bucket.confirmed[subscriptionID] = state
        bucket.pending.removeValue(forKey: subscriptionID)
        bucket.conflicts.removeValue(forKey: subscriptionID)
        persist(bucket, for: serverID)
    }

    @discardableResult
    public func queuePending(
        serverID: String,
        subscriptionID: String,
        expectedRevision: Int,
        icon: SubscriptionIconPreference,
        mutationID: String = UUID().uuidString.lowercased()
    ) -> PendingIconMutation {
        var bucket = loadBucket(for: serverID)
        let entry = PendingIconMutation(
            subscriptionID: subscriptionID,
            expectedRevision: max(0, expectedRevision),
            mutationID: mutationID,
            icon: icon
        )
        bucket.pending[subscriptionID] = entry
        bucket.conflicts.removeValue(forKey: subscriptionID)
        persist(bucket, for: serverID)
        return entry
    }

    public func recordConflict(serverID: String, record: IconConflictRecord) {
        var bucket = loadBucket(for: serverID)
        bucket.pending.removeValue(forKey: record.subscriptionID)
        bucket.conflicts[record.subscriptionID] = record
        persist(bucket, for: serverID)
    }

    public func resolveConflictAcceptServer(serverID: String, subscriptionID: String) {
        var bucket = loadBucket(for: serverID)
        if let removed = bucket.conflicts.removeValue(forKey: subscriptionID),
           let serverState = removed.serverState {
            bucket.confirmed[subscriptionID] = serverState
        }
        bucket.pending.removeValue(forKey: subscriptionID)
        persist(bucket, for: serverID)
    }

    public func resolveConflictOverwrite(
        serverID: String,
        subscriptionID: String,
        stamp: SessionStamp,
        coordinator: SessionCoordinator
    ) async throws -> SubscriptionIconState {
        guard let record = conflictRecord(serverID: serverID, subscriptionID: subscriptionID) else {
            throw APIError(message: "冲突记录已不存在")
        }
        guard stamp.serverID == serverID,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            throw APIError(message: "当前会话已失效，请重新登录")
        }
        let latestRev = record.serverState?.revision ?? record.localExpectedRevision
        let freshMutationID = UUID().uuidString.lowercased()
        do {
            let saved = try await SubscriptionRepository(client: client).putIcon(
                subID: subscriptionID,
                expectedRevision: latestRev,
                mutationID: freshMutationID,
                icon: record.localIcon
            )
            guard await coordinator.isCurrent(stamp: stamp) else {
                throw APIError(message: "实例已切换")
            }
            saveConfirmed(serverID: serverID, subscriptionID: subscriptionID, state: saved)
            return saved
        } catch let conflict as IconConflictError {
            if await coordinator.isCurrent(stamp: stamp) {
                recordConflict(
                    serverID: serverID,
                    record: IconConflictRecord(
                        subscriptionID: subscriptionID,
                        localIcon: record.localIcon,
                        localMutationID: freshMutationID,
                        localExpectedRevision: latestRev,
                        serverState: conflict.serverState,
                        message: conflict.message
                    )
                )
            }
            throw conflict
        }
    }

    public func clearForServer(_ serverID: String) {
        buckets.removeValue(forKey: serverID)
        flushingServers.remove(serverID)
        defaults.removeObject(forKey: storageKey(for: serverID))
        revisionTick += 1
    }

    public func removeSubscription(serverID: String, subscriptionID: String) {
        var bucket = loadBucket(for: serverID)
        let r1 = bucket.confirmed.removeValue(forKey: subscriptionID) != nil
        let r2 = bucket.pending.removeValue(forKey: subscriptionID) != nil
        let r3 = bucket.conflicts.removeValue(forKey: subscriptionID) != nil
        if r1 || r2 || r3 {
            persist(bucket, for: serverID)
        }
    }

    /// Single-flight idempotent replay preserving original `mutationID` and `expectedRevision`.
    /// Aborts immediately if `SessionStamp` changes mid-flight. Moves 409 conflicts out of
    /// automatic retry queue into persisted `conflicts` for explicit user choice.
    @discardableResult
    public func flushPending(
        stamp: SessionStamp,
        coordinator: SessionCoordinator,
        supportsRemote: Bool
    ) async -> IconFlushSummary {
        let serverID = stamp.serverID
        guard supportsRemote, !serverID.isEmpty, !flushingServers.contains(serverID) else {
            return IconFlushSummary(skipped: true)
        }
        let entries = pendingMutations(serverID: serverID)
        guard !entries.isEmpty else {
            return IconFlushSummary()
        }
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            return IconFlushSummary(skipped: true)
        }

        flushingServers.insert(serverID)
        defer { flushingServers.remove(serverID) }

        let repo = SubscriptionRepository(client: client)
        var applied = 0
        var conflicts = 0
        var failed = 0

        for entry in entries {
            guard await coordinator.isCurrent(stamp: stamp) else {
                return IconFlushSummary(applied: applied, conflicts: conflicts, failed: failed, skipped: true)
            }
            do {
                let saved = try await repo.putIcon(
                    subID: entry.subscriptionID,
                    expectedRevision: entry.expectedRevision,
                    mutationID: entry.mutationID,
                    icon: entry.icon
                )
                guard await coordinator.isCurrent(stamp: stamp) else {
                    return IconFlushSummary(applied: applied, conflicts: conflicts, failed: failed, skipped: true)
                }
                saveConfirmed(serverID: serverID, subscriptionID: entry.subscriptionID, state: saved)
                applied += 1
            } catch let conflict as IconConflictError {
                guard await coordinator.isCurrent(stamp: stamp) else {
                    return IconFlushSummary(applied: applied, conflicts: conflicts, failed: failed, skipped: true)
                }
                recordConflict(
                    serverID: serverID,
                    record: IconConflictRecord(
                        subscriptionID: entry.subscriptionID,
                        localIcon: entry.icon,
                        localMutationID: entry.mutationID,
                        localExpectedRevision: entry.expectedRevision,
                        serverState: conflict.serverState,
                        message: conflict.message
                    )
                )
                conflicts += 1
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else {
                    return IconFlushSummary(applied: applied, conflicts: conflicts, failed: failed, skipped: true)
                }
                failed += 1
            }
        }

        return IconFlushSummary(applied: applied, conflicts: conflicts, failed: failed)
    }
}
