import Foundation

public struct BackupPreflightResult: Equatable, Sendable {
    public let ok: Bool
    public let serverID: String
    public let serverName: String
    public let fileName: String
    public let byteLength: Int
    public let parsedJSONData: Data?
    public let subscriptionCount: Int
    public let ruleCount: Int
    public let categoryCount: Int
    public let hasConfig: Bool
    public let hasSecrets: Bool
    public let error: String?

    public func isValid(for currentServerID: String?) -> Bool {
        ok && parsedJSONData != nil && currentServerID != nil && currentServerID == serverID
    }
}

public enum BackupPreflight {
    /// Strict 5 MiB raw byte ceiling checked BEFORE UTF-8 or JSON decoding.
    public static let maxImportBytes: Int = 5 * 1024 * 1024

    public static func validate(
        bytes: Data,
        fileName: String,
        serverID: String,
        serverName: String
    ) -> BackupPreflightResult {
        if bytes.count > maxImportBytes {
            let mb = String(format: "%.2f", Double(bytes.count) / (1024.0 * 1024.0))
            return BackupPreflightResult(
                ok: false,
                serverID: serverID,
                serverName: serverName,
                fileName: fileName,
                byteLength: bytes.count,
                parsedJSONData: nil,
                subscriptionCount: 0,
                ruleCount: 0,
                categoryCount: 0,
                hasConfig: false,
                hasSecrets: false,
                error: "备份文件超过 5MB 上限（当前 \(mb) MB）"
            )
        }

        guard let text = String(data: bytes, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return BackupPreflightResult(
                ok: false,
                serverID: serverID,
                serverName: serverName,
                fileName: fileName,
                byteLength: bytes.count,
                parsedJSONData: nil,
                subscriptionCount: 0,
                ruleCount: 0,
                categoryCount: 0,
                hasConfig: false,
                hasSecrets: false,
                error: "文件编码不是有效的 UTF-8 文本或内容为空"
            )
        }

        guard let rawObj = try? JSONSerialization.jsonObject(with: bytes) else {
            return BackupPreflightResult(
                ok: false,
                serverID: serverID,
                serverName: serverName,
                fileName: fileName,
                byteLength: bytes.count,
                parsedJSONData: nil,
                subscriptionCount: 0,
                ruleCount: 0,
                categoryCount: 0,
                hasConfig: false,
                hasSecrets: false,
                error: "备份文件不是合法的 JSON 对象"
            )
        }

        guard let root = rawObj as? [String: Any] else {
            return BackupPreflightResult(
                ok: false,
                serverID: serverID,
                serverName: serverName,
                fileName: fileName,
                byteLength: bytes.count,
                parsedJSONData: nil,
                subscriptionCount: 0,
                ruleCount: 0,
                categoryCount: 0,
                hasConfig: false,
                hasSecrets: false,
                error: "备份顶层结构必须为 JSON 对象"
            )
        }

        let target: [String: Any]
        if let wrapped = root["backup"] as? [String: Any] {
            target = wrapped
        } else if let dataWrapped = root["data"] as? [String: Any],
                  dataWrapped["subscriptions"] != nil || dataWrapped["config"] != nil {
            target = dataWrapped
        } else {
            target = root
        }

        let hasSubs = target["subscriptions"] != nil
        let hasConfig = target["config"] is [String: Any]
        let hasCategories = target["categories"] is [Any]
        guard hasSubs || hasConfig || hasCategories else {
            return BackupPreflightResult(
                ok: false,
                serverID: serverID,
                serverName: serverName,
                fileName: fileName,
                byteLength: bytes.count,
                parsedJSONData: nil,
                subscriptionCount: 0,
                ruleCount: 0,
                categoryCount: 0,
                hasConfig: false,
                hasSecrets: false,
                error: "未在备份中找到 subscriptions、config 或 categories 字段"
            )
        }

        var subCount = 0
        var ruleCount = 0
        if let subs = target["subscriptions"] {
            guard let subArray = subs as? [Any] else {
                return BackupPreflightResult(
                    ok: false,
                    serverID: serverID,
                    serverName: serverName,
                    fileName: fileName,
                    byteLength: bytes.count,
                    parsedJSONData: nil,
                    subscriptionCount: 0,
                    ruleCount: 0,
                    categoryCount: 0,
                    hasConfig: false,
                    hasSecrets: false,
                    error: "subscriptions 字段必须是数组"
                )
            }
            subCount = subArray.count
            for item in subArray {
                if let subDict = item as? [String: Any],
                   let rules = subDict["reminderRules"] as? [Any] {
                    ruleCount += rules.count
                }
            }
        }

        let categoryCount = (target["categories"] as? [Any])?.count ?? 0
        var hasSecrets = (target["includeSecrets"] as? Bool) == true
        if !hasSecrets, let cfg = target["config"] as? [String: Any] {
            hasSecrets = ChannelCatalog.allSecretKeys.contains { key in
                guard let val = cfg[key] as? String else { return false }
                let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmed.isEmpty && trimmed != "***"
            }
        }

        guard let normalized = try? JSONSerialization.data(withJSONObject: target, options: []) else {
            return BackupPreflightResult(
                ok: false,
                serverID: serverID,
                serverName: serverName,
                fileName: fileName,
                byteLength: bytes.count,
                parsedJSONData: nil,
                subscriptionCount: 0,
                ruleCount: 0,
                categoryCount: 0,
                hasConfig: false,
                hasSecrets: false,
                error: "序列化备份内容失败"
            )
        }

        return BackupPreflightResult(
            ok: true,
            serverID: serverID,
            serverName: serverName,
            fileName: fileName,
            byteLength: bytes.count,
            parsedJSONData: normalized,
            subscriptionCount: subCount,
            ruleCount: ruleCount,
            categoryCount: categoryCount,
            hasConfig: hasConfig,
            hasSecrets: hasSecrets,
            error: nil
        )
    }
}

public enum ScheduleNormalization {
    public static let commonTimezones: [String] = [
        "Asia/Shanghai",
        "Asia/Hong_Kong",
        "Asia/Taipei",
        "Asia/Tokyo",
        "Asia/Seoul",
        "Asia/Singapore",
        "Europe/London",
        "Europe/Paris",
        "Europe/Berlin",
        "America/New_York",
        "America/Chicago",
        "America/Denver",
        "America/Los_Angeles",
        "Australia/Sydney",
        "UTC"
    ]

    public static func allTimezones() -> [String] {
        var set = Set(commonTimezones)
        for id in TimeZone.knownTimeZoneIdentifiers {
            set.insert(id)
        }
        return set.sorted { a, b in
            let ia = commonTimezones.firstIndex(of: a)
            let ib = commonTimezones.firstIndex(of: b)
            switch (ia, ib) {
            case (let x?, let y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a < b
            }
        }
    }

    /// Normalizes both `HH:mm` minute slots and legacy hour strings (`"9"`, `"09"`, `"*"`) into sorted deduplicated `HH:mm`.
    public static func normalizeSlots(_ raw: [String]) -> [String] {
        var minutes = Set<Int>()
        for entry in raw {
            let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed == "*" {
                for h in 0..<24 { minutes.insert(h * 60) }
                continue
            }
            if let slot = parseSlotToMinutes(trimmed) {
                minutes.insert(slot)
            }
        }
        return minutes.sorted().map { m in
            String(format: "%02d:%02d", m / 60, m % 60)
        }
    }

    public static func parseSlotToMinutes(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains(":") {
            let parts = trimmed.split(separator: ":")
            guard parts.count == 2,
                  let h = Int(parts[0]), (0...23).contains(h),
                  let m = Int(parts[1]), (0...59).contains(m) else {
                return nil
            }
            return h * 60 + m
        }
        if let h = Int(trimmed), (0...23).contains(h) {
            return h * 60
        }
        return nil
    }

    public static func addSlot(_ slot: String, to slots: [String]) -> [String]? {
        guard parseSlotToMinutes(slot) != nil else { return nil }
        return normalizeSlots(slots + [slot])
    }

    public static func previewText(timezone: String, slots: [String], everyAllowedHour: Bool) -> String {
        let norm = normalizeSlots(slots)
        if norm.isEmpty {
            return "未设置发送时段（将不会按时段推送）"
        }
        let tzLabel = TimeZone(identifier: timezone) != nil ? timezone : "Asia/Shanghai"
        let mode = everyAllowedHour ? "每个允许时段重复提醒" : "每天首次命中时段提醒"
        return "\(tzLabel) · \(norm.joined(separator: "、")) · \(mode)"
    }

    public static func clampPaymentHistoryLimit(_ value: Int) -> Int {
        min(1000, max(10, value))
    }

    public static func isValidAdminUsername(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 2 && trimmed.count <= 64
    }

    public static func validatePasswordChange(newPassword: String, confirmPassword: String) -> String? {
        if newPassword.isEmpty && confirmPassword.isEmpty {
            return nil
        }
        if newPassword.count < 6 {
            return "新密码长度至少为 6 位"
        }
        if newPassword != confirmPassword {
            return "两次输入的新密码不一致"
        }
        return nil
    }

    /// Formats next scheduled firing time across midnight/DST boundaries using exact IANA timezone.
    public static func nextOccurrence(after now: Date, timezone: String, slots: [String]) -> Date? {
        let norm = normalizeSlots(slots)
        guard !norm.isEmpty, let tz = TimeZone(identifier: timezone) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let dayOffsets = [0, 1, 2]
        for offset in dayOffsets {
            guard let day = cal.date(byAdding: .day, value: offset, to: now) else { continue }
            let comps = cal.dateComponents([.year, .month, .day], from: day)
            for slot in norm {
                guard let totalMin = parseSlotToMinutes(slot) else { continue }
                var candidateComps = DateComponents()
                candidateComps.timeZone = tz
                candidateComps.year = comps.year
                candidateComps.month = comps.month
                candidateComps.day = comps.day
                candidateComps.hour = totalMin / 60
                candidateComps.minute = totalMin % 60
                candidateComps.second = 0
                if let date = cal.date(from: candidateComps), date > now {
                    return date
                }
            }
        }
        return nil
    }
}
