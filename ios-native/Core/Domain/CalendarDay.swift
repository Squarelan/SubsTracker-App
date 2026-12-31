import Foundation

public enum DateParsing {
    private static let isoWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public static func parseISO8601(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return isoWithFractional.date(from: trimmed) ?? isoStandard.date(from: trimmed)
    }

    public static func parseISO8601OrCalendarDay(_ raw: String, defaultTimeZoneID: String = "UTC") -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let iso = parseISO8601(trimmed) {
            return iso
        }
        // YYYY-MM-DD calendar day string parsed at midnight UTC to avoid local TZ shift.
        let parts = trimmed.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        comps.timeZone = TimeZone(identifier: defaultTimeZoneID) ?? TimeZone(secondsFromGMT: 0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = comps.timeZone!
        return calendar.date(from: comps)
    }
}

public enum CalendarDay {
    public static func resolveTimeZone(_ identifier: String) -> TimeZone {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = trimmed.uppercased()
        if trimmed.isEmpty || upper == "UTC" || upper == "ETC/UTC" || upper == "GMT" || upper == "Z" {
            return TimeZone(secondsFromGMT: 0)!
        }
        return TimeZone(identifier: trimmed)
            ?? TimeZone(identifier: "Asia/Shanghai")
            ?? TimeZone(secondsFromGMT: 0)!
    }

    public static func startOfDay(for date: Date, in timezone: String) -> Date {
        let tz = resolveTimeZone(timezone)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.startOfDay(for: date)
    }

    /// Calendar day difference (`to - from`) in target IANA timezone, matching Dart `daysBetweenInTimezone`.
    public static func daysBetween(from: Date, to: Date, timezone: String) -> Int {
        let tz = resolveTimeZone(timezone)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let fComps = cal.dateComponents([.year, .month, .day], from: from)
        let tComps = cal.dateComponents([.year, .month, .day], from: to)

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let fMid = utcCal.date(from: DateComponents(year: fComps.year, month: fComps.month, day: fComps.day)),
              let tMid = utcCal.date(from: DateComponents(year: tComps.year, month: tComps.month, day: tComps.day)) else {
            return 0
        }
        return utcCal.dateComponents([.day], from: fMid, to: tMid).day ?? 0
    }

    public static func formatYYYYMMDD(_ date: Date, timezone: String) -> String {
        let tz = resolveTimeZone(timezone)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    public static func formatCountdown(daysRemaining: Int) -> String {
        if daysRemaining < 0 { return "已逾期 \(-daysRemaining) 天" }
        if daysRemaining == 0 { return "今天到期" }
        if daysRemaining == 1 { return "明天到期" }
        return "剩余 \(daysRemaining) 天"
    }

    /// Plain calendar days have no UTC offset. Only timestamps represent instants.
    public static func displayDate(_ raw: String, timezone: String, includeTime: Bool = false) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let instant = DateParsing.parseISO8601(text) {
            let day = formatYYYYMMDD(instant, timezone: timezone)
            return includeTime ? day + " " + formatShortTime(instant, timezone: timezone) : day
        }
        if text.count == 10, let day = SolarDate.parse(text) { return day.yyyyMMdd }
        return "—"
    }

    public static func formatShortTime(_ date: Date, timezone: String? = nil) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timezone.map { resolveTimeZone($0) } ?? .current
        let c = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    public static func calendarDayKey(for date: Date, timezone: String) -> String {
        formatYYYYMMDD(date, timezone: timezone)
    }

    /// Resolves upcoming renewal date text and calendar-day countdown without fabricating 0 or "— · 今天到期".
    public static func upcomingDisplay(
        rawDate: String,
        fallbackDays: Int?,
        timezone: String,
        now: Date,
        snapshotFreshSameDay: Bool = true
    ) -> (dateText: String?, days: Int?, subtitle: String) {
        let trimmed = rawDate.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedDateText: String?
        var computedDays: Int?
        if let instant = DateParsing.parseISO8601(trimmed) {
            parsedDateText = formatYYYYMMDD(instant, timezone: timezone)
            computedDays = daysBetween(from: now, to: instant, timezone: timezone)
        } else if trimmed.count == 10, let solar = SolarDate.parse(trimmed) {
            parsedDateText = solar.yyyyMMdd
            let tz = resolveTimeZone(timezone)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            if let target = cal.date(from: DateComponents(year: solar.year, month: solar.month, day: solar.day)) {
                computedDays = daysBetween(from: now, to: target, timezone: timezone)
            }
        }
        let resolvedDays = computedDays ?? (snapshotFreshSameDay ? fallbackDays : nil)
        var parts: [String] = []
        if let parsedDateText { parts.append(parsedDateText) }
        if let resolvedDays { parts.append(formatCountdown(daysRemaining: resolvedDays)) }
        let subtitle = parts.isEmpty ? "到期日待确认" : parts.joined(separator: " · ")
        return (parsedDateText, resolvedDays, subtitle)
    }
}
