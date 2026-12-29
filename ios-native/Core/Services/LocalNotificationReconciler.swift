import Foundation
import UserNotifications

public enum NotificationAuthStatus: String, Sendable, Equatable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral

    public var isGranted: Bool {
        self == .authorized || self == .provisional || self == .ephemeral
    }

    public var displayLabel: String {
        switch self {
        case .notDetermined: return "未请求"
        case .denied: return "已拒绝"
        case .authorized: return "已授权"
        case .provisional: return "临时授权"
        case .ephemeral: return "短暂授权"
        }
    }
}

public enum ReminderDeliveryState: String, Codable, Sendable, Equatable {
    case scheduled
    case consumed
    case cancelled
    case failed
}

/// Persistent reminder ledger entry distinguishing scheduled, time-elapsed consumed,
/// cancelled, and failed notifications. Note: `consumed` indicates the planned trigger time
/// elapsed while previously `scheduled` (not an OS delivery receipt).
public struct ReminderLedgerEntry: Codable, Equatable, Sendable {
    public let id: String
    public let scheduledAtUTC: Date
    public var status: ReminderDeliveryState
    public let onceKey: String?
    public let intervalKey: String?
    public let contentHash: String?

    public init(
        id: String,
        scheduledAtUTC: Date,
        status: ReminderDeliveryState,
        onceKey: String? = nil,
        intervalKey: String? = nil,
        contentHash: String? = nil
    ) {
        self.id = id
        self.scheduledAtUTC = scheduledAtUTC
        self.status = status
        self.onceKey = onceKey
        self.intervalKey = intervalKey
        self.contentHash = contentHash
    }
}

public struct LocalNotificationRequest: Sendable, Equatable {
    public let identifier: String
    public let title: String
    public let body: String
    public let fireDate: Date
    public let deepLink: String

    public init(identifier: String, title: String, body: String, fireDate: Date, deepLink: String) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.fireDate = fireDate
        self.deepLink = deepLink
    }

    public var contentHash: String {
        "\(title)|\(body)|\(deepLink)"
    }
}

public protocol UserNotificationClient: Sendable {
    func authorizationStatus() async -> NotificationAuthStatus
    func requestAuthorization() async -> Bool
    func pendingIdentifiers(prefix: String) async -> [String]
    func add(_ request: LocalNotificationRequest) async throws
    func removePending(identifiers: [String]) async
}

public protocol NotificationClearing: Sendable {
    func clearAllScheduled() async
    func setActiveSession(serverID: String?, epoch: Int) async
    func invalidateSession() async
}

public extension NotificationClearing {
    func setActiveSession(serverID: String?, epoch: Int) async {}
    func invalidateSession() async {}
}

public struct ReconcileSummary: Equatable, Sendable {
    public let scheduledCount: Int
    public let failedCount: Int
    public let totalPlanned: Int
    public let skippedReason: String?
    public let updatedAt: Date
    public let previewItems: [ScheduledLocalReminder]

    public init(
        scheduledCount: Int,
        failedCount: Int,
        totalPlanned: Int,
        skippedReason: String?,
        updatedAt: Date,
        previewItems: [ScheduledLocalReminder]
    ) {
        self.scheduledCount = scheduledCount
        self.failedCount = failedCount
        self.totalPlanned = totalPlanned
        self.skippedReason = skippedReason
        self.updatedAt = updatedAt
        self.previewItems = previewItems
    }

    public var isPartialFailure: Bool {
        failedCount > 0
    }

    public var statusDescription: String {
        if let skippedReason {
            return skippedReason
        }
        if failedCount > 0 {
            return "已排程 \(scheduledCount)/\(totalPlanned) 条本地提醒（\(failedCount) 条失败，可重试）"
        }
        if totalPlanned == 0 {
            return "当前没有需要排程的未来提醒"
        }
        return "已排程 \(scheduledCount) 条本地提醒"
    }
}

public final class SystemUserNotificationClient: UserNotificationClient, @unchecked Sendable {
    private let center: UNUserNotificationCenter

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    public func authorizationStatus() async -> NotificationAuthStatus {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .authorized: return .authorized
        case .provisional: return .provisional
        case .ephemeral: return .ephemeral
        @unknown default: return .notDetermined
        }
    }

    public func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    public func pendingIdentifiers(prefix: String) async -> [String] {
        let requests = await center.pendingNotificationRequests()
        return requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
    }

    public func add(_ request: LocalNotificationRequest) async throws {
        let content = UNMutableNotificationContent()
        content.title = request.title
        content.body = request.body
        content.sound = .default
        content.userInfo = ["deepLink": request.deepLink]

        let interval = max(1, request.fireDate.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let req = UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger)
        try await center.add(req)
    }

    public func removePending(identifiers: [String]) async {
        guard !identifiers.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

/// Serial actor managing opt-in iOS local notifications (`st_*` prefix, max 60 slots)
/// with a persistent delivery ledger mirroring `lib/features/notifications/schedule_reconciler.dart`.
/// Never requests notification permission silently on launch or refresh.
public actor LocalNotificationReconciler: NotificationClearing {
    public static let identifierPrefix = "st_"
    public static let maxIOSSlots = 60

    private let client: UserNotificationClient
    private let defaults: UserDefaults
    private let namespace: String
    private let enabledKey: String
    private let trackedServersKey: String
    private var lastSummary: ReconcileSummary?

    private var generation: Int = 0
    private var activeServerID: String?
    private var activeEpoch: Int = 0
    private var queueBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(
        client: UserNotificationClient = SystemUserNotificationClient(),
        defaults: UserDefaults = .standard,
        namespace: String = "subs_native"
    ) {
        self.client = client
        self.defaults = defaults
        self.namespace = namespace
        self.enabledKey = "\(namespace).local_notifications_enabled"
        self.trackedServersKey = "\(namespace).tracked_reminder_servers_v1"
    }

    private func acquireSerialLock() async {
        if !queueBusy {
            queueBusy = true
            return
        }
        await withCheckedContinuation { cont in
            waiters.append(cont)
        }
    }

    private func releaseSerialLock() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            queueBusy = false
        }
    }

    private func ledgerKey(_ serverID: String) -> String {
        "\(namespace).reminder_ledger_v1.\(serverID)"
    }

    private func loadTrackedServers() -> Set<String> {
        Set(defaults.stringArray(forKey: trackedServersKey) ?? [])
    }

    private func trackServer(_ serverID: String) {
        var set = loadTrackedServers()
        if set.insert(serverID).inserted {
            defaults.set(Array(set).sorted(), forKey: trackedServersKey)
        }
    }

    private func loadLedger(serverID: String) -> [String: ReminderLedgerEntry] {
        guard let data = defaults.data(forKey: ledgerKey(serverID)),
              let decoded = try? JSONDecoder().decode([ReminderLedgerEntry].self, from: data) else {
            return [:]
        }
        return Dictionary(uniqueKeysWithValues: decoded.map { ($0.id, $0) })
    }

    private func saveLedger(serverID: String, ledger: [String: ReminderLedgerEntry], nowUTC: Date) {
        // Keep latest consumed record per intervalKey up to 45 days (covers 720h = 30d intervals).
        var latestConsumedByInterval: [String: ReminderLedgerEntry] = [:]
        for entry in ledger.values where entry.status == .consumed {
            guard let key = entry.intervalKey else { continue }
            guard nowUTC.timeIntervalSince(entry.scheduledAtUTC) <= 45 * 86_400 else { continue }
            if let prev = latestConsumedByInterval[key] {
                if entry.scheduledAtUTC > prev.scheduledAtUTC {
                    latestConsumedByInterval[key] = entry
                }
            } else {
                latestConsumedByInterval[key] = entry
            }
        }
        let keepIntervalIDs = Set(latestConsumedByInterval.values.map(\.id))

        let pruned = ledger.values.filter { entry in
            entry.scheduledAtUTC > nowUTC ||
                nowUTC.timeIntervalSince(entry.scheduledAtUTC) <= 7 * 86_400 ||
                keepIntervalIDs.contains(entry.id)
        }
        if pruned.isEmpty {
            defaults.removeObject(forKey: ledgerKey(serverID))
        } else if let encoded = try? JSONEncoder().encode(pruned) {
            defaults.set(encoded, forKey: ledgerKey(serverID))
        }
    }

    /// Promotes ONLY past `scheduled` entries to `consumed`. Never promotes future `scheduled`, `cancelled`, or `failed`.
    private func promoteDueScheduledEntries(_ ledger: inout [String: ReminderLedgerEntry], nowUTC: Date) {
        for (id, var entry) in ledger {
            if entry.status == .scheduled && entry.scheduledAtUTC <= nowUTC {
                entry.status = .consumed
                ledger[id] = entry
            }
        }
    }

    private func markFutureScheduledCancelled(_ ledger: inout [String: ReminderLedgerEntry], nowUTC: Date) {
        promoteDueScheduledEntries(&ledger, nowUTC: nowUTC)
        for (id, var entry) in ledger {
            if entry.status == .scheduled && entry.scheduledAtUTC > nowUTC {
                entry.status = .cancelled
                ledger[id] = entry
            }
        }
    }

    public func readLedgerSnapshot(serverID: String) -> [ReminderLedgerEntry] {
        loadLedger(serverID: serverID).values.sorted { $0.scheduledAtUTC < $1.scheduledAtUTC }
    }

    public var isEnabled: Bool {
        defaults.bool(forKey: enabledKey)
    }

    public func currentSummary() -> ReconcileSummary? {
        lastSummary
    }

    public func authorizationStatus() async -> NotificationAuthStatus {
        await client.authorizationStatus()
    }

    public func requestAuthorization() async -> Bool {
        await client.requestAuthorization()
    }

    public func setActiveSession(serverID: String?, epoch: Int) {
        activeServerID = serverID
        activeEpoch = epoch
        generation += 1
    }

    public func invalidateSession() {
        activeServerID = nil
        activeEpoch += 1
        generation += 1
    }

    /// Enables or disables local notifications. Permission is requested ONLY when `enabled == true`
    /// and current status is `.notDetermined`. Returns the resulting `isEnabled` state.
    public func setEnabled(_ enabled: Bool) async -> Bool {
        if !enabled {
            generation += 1
            defaults.set(false, forKey: enabledKey)
            await clearAllScheduled()
            lastSummary = ReconcileSummary(
                scheduledCount: 0,
                failedCount: 0,
                totalPlanned: 0,
                skippedReason: "本地提醒已关闭",
                updatedAt: Date(),
                previewItems: []
            )
            return false
        }

        let status = await client.authorizationStatus()
        let granted: Bool
        switch status {
        case .notDetermined:
            granted = await client.requestAuthorization()
        case .denied:
            granted = false
        default:
            granted = status.isGranted
        }

        defaults.set(granted, forKey: enabledKey)
        if !granted {
            lastSummary = ReconcileSummary(
                scheduledCount: 0,
                failedCount: 0,
                totalPlanned: 0,
                skippedReason: "未获得系统通知权限，请在系统设置中开启",
                updatedAt: Date(),
                previewItems: []
            )
        }
        return granted
    }

    private func isStale(capturedGen: Int, serverID: String?, epoch: Int?) -> Bool {
        if capturedGen != generation { return true }
        if let activeServerID, let serverID, activeServerID != serverID { return true }
        if let epoch, activeEpoch != 0, activeEpoch != epoch { return true }
        return false
    }

    public func reconcile(
        bootstrap: BootstrapData,
        serverID: String?,
        now: Date = Date(),
        urlScheme: String,
        epoch: Int? = nil
    ) async -> ReconcileSummary {
        let capturedGen = generation
        let scopeID = serverID ?? "__default__"
        await acquireSerialLock()
        defer { releaseSerialLock() }

        if isStale(capturedGen: capturedGen, serverID: serverID, epoch: epoch) {
            return ReconcileSummary(
                scheduledCount: 0,
                failedCount: 0,
                totalPlanned: 0,
                skippedReason: "会话已切换（已跳过过期排程）",
                updatedAt: now,
                previewItems: []
            )
        }

        // Load ledger & promote past scheduled entries to consumed BEFORE building the new plan.
        trackServer(scopeID)
        var ledger = loadLedger(serverID: scopeID)
        promoteDueScheduledEntries(&ledger, nowUTC: now)

        let consumedOnceKeys = Set(
            ledger.values.compactMap { entry -> String? in
                entry.status == .consumed ? entry.onceKey : nil
            }
        )
        var lastEmittedByIntervalKey: [String: Date] = [:]
        for entry in ledger.values where entry.status == .consumed {
            guard let key = entry.intervalKey else { continue }
            if let prev = lastEmittedByIntervalKey[key] {
                if entry.scheduledAtUTC > prev {
                    lastEmittedByIntervalKey[key] = entry.scheduledAtUTC
                }
            } else {
                lastEmittedByIntervalKey[key] = entry.scheduledAtUTC
            }
        }

        let planned = LocalReminderScheduler.buildPlan(
            subscriptions: bootstrap.subscriptions,
            notificationHours: bootstrap.config.notificationHours,
            timezone: bootstrap.timezone,
            now: now,
            maxSlots: Self.maxIOSSlots,
            notifyEveryAllowedHour: bootstrap.config.notifyEveryAllowedHour,
            serverID: serverID,
            urlScheme: urlScheme,
            consumedOnceKeys: consumedOnceKeys,
            lastEmittedByIntervalKey: lastEmittedByIntervalKey
        )
        let preview = Array(planned.prefix(10))

        guard isEnabled else {
            saveLedger(serverID: scopeID, ledger: ledger, nowUTC: now)
            let summary = ReconcileSummary(
                scheduledCount: 0,
                failedCount: 0,
                totalPlanned: planned.count,
                skippedReason: "本地提醒未开启（已跳过设备排程）",
                updatedAt: now,
                previewItems: preview
            )
            lastSummary = summary
            return summary
        }

        let status = await client.authorizationStatus()
        if isStale(capturedGen: capturedGen, serverID: serverID, epoch: epoch) {
            return ReconcileSummary(scheduledCount: 0, failedCount: 0, totalPlanned: 0, skippedReason: "会话已切换（已取消过期排程）", updatedAt: now, previewItems: [])
        }
        guard status.isGranted else {
            await clearAllScheduledInternal(nowUTC: now)
            let summary = ReconcileSummary(
                scheduledCount: 0,
                failedCount: 0,
                totalPlanned: planned.count,
                skippedReason: "系统通知权限未授予（已跳过设备排程）",
                updatedAt: now,
                previewItems: preview
            )
            lastSummary = summary
            return summary
        }

        // Mark other servers' future scheduled entries cancelled in ledger.
        for otherID in loadTrackedServers() where otherID != scopeID {
            var otherLedger = loadLedger(serverID: otherID)
            if !otherLedger.isEmpty {
                markFutureScheduledCancelled(&otherLedger, nowUTC: now)
                saveLedger(serverID: otherID, ledger: otherLedger, nowUTC: now)
            }
        }

        let existing = Set(await client.pendingIdentifiers(prefix: Self.identifierPrefix))
        if isStale(capturedGen: capturedGen, serverID: serverID, epoch: epoch) {
            return ReconcileSummary(scheduledCount: 0, failedCount: 0, totalPlanned: 0, skippedReason: "会话已切换（已取消过期排程）", updatedAt: now, previewItems: [])
        }

        let desired = Set(planned.map(\.id))
        let stale = Array(existing.subtracting(desired))
        if !stale.isEmpty {
            await client.removePending(identifiers: stale)
            for id in stale {
                if var entry = ledger[id], entry.status == .scheduled && entry.scheduledAtUTC > now {
                    entry.status = .cancelled
                    ledger[id] = entry
                }
            }
        }

        var scheduledCount = 0
        var failedCount = 0
        var addedThisRun: [String] = []

        for item in planned {
            if !isEnabled || isStale(capturedGen: capturedGen, serverID: serverID, epoch: epoch) {
                if !addedThisRun.isEmpty {
                    await client.removePending(identifiers: addedThisRun)
                }
                return ReconcileSummary(scheduledCount: 0, failedCount: 0, totalPlanned: 0, skippedReason: "会话已切换（已回滚过期排程）", updatedAt: now, previewItems: [])
            }

            let req = LocalNotificationRequest(
                identifier: item.id,
                title: item.title,
                body: item.body,
                fireDate: item.scheduledAtUTC,
                deepLink: item.deepLink
            )
            let newHash = req.contentHash

            // Skip re-adding ONLY if pending queue still holds it AND content hash is identical.
            if existing.contains(item.id),
               let prevEntry = ledger[item.id],
               prevEntry.status == .scheduled,
               prevEntry.contentHash == newHash {
                scheduledCount += 1
                continue
            }

            if existing.contains(item.id) {
                await client.removePending(identifiers: [item.id])
            }

            do {
                try await client.add(req)
                if !isEnabled || isStale(capturedGen: capturedGen, serverID: serverID, epoch: epoch) {
                    await client.removePending(identifiers: addedThisRun + [item.id])
                    return ReconcileSummary(scheduledCount: 0, failedCount: 0, totalPlanned: 0, skippedReason: "会话已切换（已回滚过期排程）", updatedAt: now, previewItems: [])
                }
                addedThisRun.append(item.id)
                ledger[item.id] = ReminderLedgerEntry(
                    id: item.id,
                    scheduledAtUTC: item.scheduledAtUTC,
                    status: .scheduled,
                    onceKey: item.onceKey,
                    intervalKey: item.intervalKey,
                    contentHash: newHash
                )
                scheduledCount += 1
            } catch {
                ledger[item.id] = ReminderLedgerEntry(
                    id: item.id,
                    scheduledAtUTC: item.scheduledAtUTC,
                    status: .failed,
                    onceKey: item.onceKey,
                    intervalKey: item.intervalKey,
                    contentHash: newHash
                )
                failedCount += 1
            }
        }

        saveLedger(serverID: scopeID, ledger: ledger, nowUTC: now)

        let summary = ReconcileSummary(
            scheduledCount: scheduledCount,
            failedCount: failedCount,
            totalPlanned: planned.count,
            skippedReason: nil,
            updatedAt: now,
            previewItems: preview
        )
        lastSummary = summary
        return summary
    }

    public func sendTestNotification(urlScheme: String, serverID: String? = nil) async throws {
        let status = await client.authorizationStatus()
        guard status.isGranted else {
            throw APIError(message: "请先开启系统通知权限后再发送测试通知")
        }
        let req = LocalNotificationRequest(
            identifier: "\(Self.identifierPrefix)test_\(UUID().uuidString.prefix(8))",
            title: "SubsTracker 测试通知",
            body: "本地通知工作正常，点击可回到订阅列表。",
            fireDate: Date().addingTimeInterval(2),
            deepLink: "\(urlScheme)://sub" + (serverID.map { "?serverId=\($0)" } ?? "")
        )
        try await client.add(req)
    }

    public func clearAllScheduled() async {
        generation += 1
        await acquireSerialLock()
        defer { releaseSerialLock() }
        await clearAllScheduledInternal(nowUTC: Date())
    }

    private func clearAllScheduledInternal(nowUTC: Date) async {
        let existing = await client.pendingIdentifiers(prefix: Self.identifierPrefix)
        if !existing.isEmpty {
            await client.removePending(identifiers: existing)
        }
        for sid in loadTrackedServers() {
            var ledger = loadLedger(serverID: sid)
            if !ledger.isEmpty {
                markFutureScheduledCancelled(&ledger, nowUTC: nowUTC)
                saveLedger(serverID: sid, ledger: ledger, nowUTC: nowUTC)
            }
        }
    }
}
