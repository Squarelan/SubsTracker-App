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

/// Serial actor managing opt-in iOS local notifications (`st_*` prefix, max 60 slots).
/// Never requests notification permission silently on launch or refresh.
public actor LocalNotificationReconciler: NotificationClearing {
    public static let identifierPrefix = "st_"
    public static let maxIOSSlots = 60

    private let client: UserNotificationClient
    private let defaults: UserDefaults
    private let enabledKey: String
    private var lastSummary: ReconcileSummary?

    public init(
        client: UserNotificationClient = SystemUserNotificationClient(),
        defaults: UserDefaults = .standard,
        namespace: String = "subs_native"
    ) {
        self.client = client
        self.defaults = defaults
        self.enabledKey = "\(namespace).local_notifications_enabled"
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

    /// Enables or disables local notifications. Permission is requested ONLY when `enabled == true`
    /// and current status is `.notDetermined`. Returns the resulting `isEnabled` state.
    public func setEnabled(_ enabled: Bool) async -> Bool {
        if !enabled {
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

    public func reconcile(
        bootstrap: BootstrapData,
        serverID: String?,
        now: Date = Date(),
        urlScheme: String
    ) async -> ReconcileSummary {
        let planned = LocalReminderScheduler.buildPlan(
            subscriptions: bootstrap.subscriptions,
            notificationHours: bootstrap.config.notificationHours,
            timezone: bootstrap.timezone,
            now: now,
            maxSlots: Self.maxIOSSlots,
            notifyEveryAllowedHour: bootstrap.config.notifyEveryAllowedHour,
            serverID: serverID,
            urlScheme: urlScheme
        )
        let preview = Array(planned.prefix(10))

        guard isEnabled else {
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
        guard status.isGranted else {
            await clearAllScheduled()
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

        let existing = Set(await client.pendingIdentifiers(prefix: Self.identifierPrefix))
        let desired = Set(planned.map(\.id))
        let stale = Array(existing.subtracting(desired))
        if !stale.isEmpty {
            await client.removePending(identifiers: stale)
        }

        var scheduledCount = 0
        var failedCount = 0
        for item in planned {
            if existing.contains(item.id) {
                scheduledCount += 1
                continue
            }
            let req = LocalNotificationRequest(
                identifier: item.id,
                title: item.title,
                body: item.body,
                fireDate: item.scheduledAtUTC,
                deepLink: item.deepLink
            )
            do {
                try await client.add(req)
                scheduledCount += 1
            } catch {
                failedCount += 1
            }
        }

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
        let existing = await client.pendingIdentifiers(prefix: Self.identifierPrefix)
        if !existing.isEmpty {
            await client.removePending(identifiers: existing)
        }
    }
}
