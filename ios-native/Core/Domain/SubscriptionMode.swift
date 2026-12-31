import Foundation

public enum SubscriptionModesContract {
    public static let version = 1
    public static let defaultRetentionDays = 7
    public static let headerName = "X-SubsTracker-Modes"
}

public enum SubscriptionMode: String, Codable, Equatable, Sendable {
    case cycle
    case reset
    case once
    case lifetime
    case unknown

    public var label: String {
        switch self {
        case .cycle: return "循环"
        case .reset: return "到期重置"
        case .once: return "一次性"
        case .lifetime: return "永久"
        case .unknown: return "暂不支持"
        }
    }

    public static func parse(_ raw: String?) -> SubscriptionMode {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return .cycle
        }
        switch trimmed {
        case "cycle": return .cycle
        case "reset": return .reset
        case "once": return .once
        case "lifetime": return .lifetime
        default: return .unknown
        }
    }
}

public enum ExpiryAction: String, Codable, Equatable, Sendable, CaseIterable {
    case delete
    case archive
    case keep

    public var label: String {
        switch self {
        case .delete: return "自动删除"
        case .archive: return "自动归档"
        case .keep: return "保留记录"
        }
    }

    public var detailLabel: String {
        switch self {
        case .delete: return "自动删除（移入回收站，7 天内可恢复）"
        case .archive: return "自动归档（永久保留历史，可恢复）"
        case .keep: return "保留记录（显示已过期，不自动移动）"
        }
    }

    public static func tryParse(_ raw: String?) -> ExpiryAction? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return ExpiryAction(rawValue: trimmed)
    }
}

public enum LifecycleState: String, Codable, Equatable, Sendable {
    case normal
    case archived
    case trashed
    case purged

    public static func parse(_ raw: String?) -> LifecycleState {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              let state = LifecycleState(rawValue: trimmed) else {
            return .normal
        }
        return state
    }
}

public struct SubscriptionModesCapability: Codable, Equatable, Sendable {
    public let version: Int
    public let modes: [String]
    public let actions: [String]
    public let retentionDays: Int
    public let automationReady: Bool
    public let serverNow: String?
    public let timezone: String?

    public init(
        version: Int,
        modes: [String] = ["cycle", "reset", "once", "lifetime"],
        actions: [String] = ["delete", "archive", "keep"],
        retentionDays: Int = SubscriptionModesContract.defaultRetentionDays,
        automationReady: Bool = false,
        serverNow: String? = nil,
        timezone: String? = nil
    ) {
        self.version = version
        self.modes = modes
        self.actions = actions
        self.retentionDays = retentionDays
        self.automationReady = automationReady
        self.serverNow = serverNow
        self.timezone = timezone
    }

    public var supportsOnce: Bool { modes.contains("once") }
    public var supportsLifetime: Bool { modes.contains("lifetime") }
}

public enum SubscriptionLifecycleDecision {
    public static func isValidCalendarDay(_ day: String?) -> Bool {
        guard let day, day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
            return false
        }
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return false }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var comps = DateComponents()
        comps.calendar = cal
        comps.timeZone = cal.timeZone
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        guard let date = cal.date(from: comps) else { return false }
        let back = cal.dateComponents([.year, .month, .day], from: date)
        return back.year == parts[0] && back.month == parts[1] && back.day == parts[2]
    }

    /// Strict port of frozen `transitions.json` semantics.
    public static func decideTransition(
        subscriptionMode: String,
        expiryDay: String?,
        expiryAction: String?,
        lifecycleState: String,
        isActive: Bool,
        revision: Int,
        taskRevision: Int?,
        nowISO: String,
        timezone: String,
        processedAt: String? = nil,
        purgeAt: String? = nil
    ) -> String {
        if let taskRevision, taskRevision != revision { return "none" }
        guard subscriptionMode == "once" else { return "none" }
        guard isValidCalendarDay(expiryDay), let expiryDay else { return "none" }
        guard let now = parseISO(nowISO), let tz = TimeZone(identifier: timezone) else { return "none" }

        var localCal = Calendar(identifier: .gregorian)
        localCal.timeZone = tz
        let c = localCal.dateComponents([.year, .month, .day], from: now)
        guard let y = c.year, let m = c.month, let d = c.day else { return "none" }
        let todayDay = String(format: "%04d-%02d-%02d", y, m, d)

        if lifecycleState == "trashed" {
            guard expiryAction == "delete",
                  let p = processedAt.flatMap(parseISO),
                  let pg = purgeAt.flatMap(parseISO) else {
                return "none"
            }
            let diffMs = Int64(((pg.timeIntervalSince1970 - p.timeIntervalSince1970) * 1000.0).rounded())
            guard diffMs == 168 * 3_600_000 else { return "none" }
            return now.timeIntervalSince1970 >= pg.timeIntervalSince1970 ? "purge" : "none"
        }

        guard isActive, lifecycleState == "normal" else { return "none" }
        guard todayDay > expiryDay else { return "none" }
        if expiryAction == "delete" { return "trash" }
        if expiryAction == "archive" { return "archive" }
        return "none"
    }

    private static func parseISO(_ raw: String) -> Date? {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: raw) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: raw)
    }
}
