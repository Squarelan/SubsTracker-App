import Foundation
import SubsTrackerShared

public struct ScheduledLocalReminder: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let numericID: Int
    public let subscriptionID: String
    public let subscriptionName: String
    public let title: String
    public let body: String
    public let scheduledAtUTC: Date
    public let deepLink: String
    public let serverID: String?
    public let ruleID: String?
    public let onceKey: String?
    public let intervalKey: String?

    public init(
        id: String,
        numericID: Int,
        subscriptionID: String,
        subscriptionName: String,
        title: String,
        body: String,
        scheduledAtUTC: Date,
        deepLink: String,
        serverID: String? = nil,
        ruleID: String? = nil,
        onceKey: String? = nil,
        intervalKey: String? = nil
    ) {
        self.id = id
        self.numericID = numericID
        self.subscriptionID = subscriptionID
        self.subscriptionName = subscriptionName
        self.title = title
        self.body = body
        self.scheduledAtUTC = scheduledAtUTC
        self.deepLink = deepLink
        self.serverID = serverID
        self.ruleID = ruleID
        self.onceKey = onceKey
        self.intervalKey = intervalKey
    }
}

/// 1:1 port of `lib/core/domain/local_reminder_scheduler.dart`.
/// Aligns with server `reminder-engine.js` & `scheduler.js` semantics with DST-safe local day math.
public enum LocalReminderScheduler {
    private struct HourMinute: Comparable {
        let hour: Int
        let minute: Int

        static func < (lhs: HourMinute, rhs: HourMinute) -> Bool {
            (lhs.hour * 60 + lhs.minute) < (rhs.hour * 60 + rhs.minute)
        }
    }

    private struct DayRuleMatch {
        let rule: ReminderRule
        let rank: Int
        let exactPriority: Int
        let title: String
        let label: String
    }

    private static func hasExplicitSlots(_ rawHours: [String]) -> Bool {
        for raw in rawHours {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "：", with: ":")
            if s.isEmpty || s == "*" || s.lowercased() == "all" { continue }
            if parseSlotToken(s) != nil { return true }
        }
        return false
    }

    private static func parseSlotToken(_ s: String) -> HourMinute? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2,
           parts[0].count <= 2, parts[1].count <= 2,
           parts[0].allSatisfy(\.isNumber), parts[1].allSatisfy(\.isNumber),
           let h = Int(parts[0]), let m = Int(parts[1]),
           (0...23).contains(h), (0...59).contains(m) {
            return HourMinute(hour: h, minute: m)
        }
        if parts.count == 1,
           !parts[0].isEmpty, parts[0].count <= 2,
           parts[0].allSatisfy(\.isNumber),
           let h = Int(parts[0]), (0...23).contains(h) {
            return HourMinute(hour: h, minute: 0)
        }
        return nil
    }

    private static func parseSlots(_ rawHours: [String]) -> [HourMinute] {
        var seen = Set<Int>()
        var slots: [HourMinute] = []
        for raw in rawHours {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "：", with: ":")
            if s.isEmpty || s == "*" || s.lowercased() == "all" { continue }
            if let slot = parseSlotToken(s) {
                let key = slot.hour * 60 + slot.minute
                if seen.insert(key).inserted {
                    slots.append(slot)
                }
            }
        }
        if slots.isEmpty {
            return [HourMinute(hour: 9, minute: 0)]
        }
        return slots.sorted()
    }

    private static func deterministicNotificationID(scopeKey: String, subID: String, epochMinute: Int) -> Int {
        var hash: UInt64 = 0x811c9dc5
        let input = "\(scopeKey)|\(subID)@\(epochMinute)"
        for code in input.utf16 {
            hash ^= UInt64(code)
            hash = (hash &* 0x01000193) & 0x7fff_ffff
        }
        return hash == 0 ? 1 : Int(hash)
    }

    private static func buildBody(_ sub: Subscription, timingLabel: String) -> String {
        let priceText = sub.amount.map { " · \(CurrencyFormat.format($0, currency: sub.currency))" } ?? ""
        return "\(sub.name)\(timingLabel)\(priceText)"
    }

    private static func localDayKey(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    private struct CalendarDayStamp: Comparable, Hashable {
        let year: Int
        let month: Int
        let day: Int

        static func < (lhs: CalendarDayStamp, rhs: CalendarDayStamp) -> Bool {
            if lhs.year != rhs.year { return lhs.year < rhs.year }
            if lhs.month != rhs.month { return lhs.month < rhs.month }
            return lhs.day < rhs.day
        }

        static func from(_ date: Date, calendar: Calendar) -> CalendarDayStamp {
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            return CalendarDayStamp(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
        }

        func toUTCMidnight() -> Date {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0)!
            return utc.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
        }

        func addingDays(_ days: Int) -> CalendarDayStamp {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0)!
            let next = utc.date(byAdding: .day, value: days, to: toUTCMidnight()) ?? toUTCMidnight()
            return CalendarDayStamp.from(next, calendar: utc)
        }

        func days(until other: CalendarDayStamp) -> Int {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0)!
            return utc.dateComponents([.day], from: toUTCMidnight(), to: other.toUTCMidnight()).day ?? 0
        }

        var key: String {
            localDayKey(year: year, month: month, day: day)
        }
    }

    private static func dateAtLocalSlot(_ day: CalendarDayStamp, slot: HourMinute, calendar: Calendar) -> Date {
        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = calendar.timeZone
        comps.year = day.year
        comps.month = day.month
        comps.day = day.day
        comps.hour = slot.hour
        comps.minute = slot.minute
        comps.second = 0
        return calendar.date(from: comps) ?? day.toUTCMidnight()
    }

    public static func buildPlan(
        subscriptions: [Subscription],
        notificationHours: [String],
        timezone: String,
        now: Date,
        maxSlots: Int = 60,
        notifyEveryAllowedHour: Bool = false,
        serverID: String? = nil,
        urlScheme: String = AppIdentity.current.urlScheme,
        horizonDays: Int = 60,
        consumedOnceKeys: Set<String> = [],
        lastEmittedByIntervalKey: [String: Date] = [:]
    ) -> [ScheduledLocalReminder] {
        guard maxSlots > 0 else { return [] }
        let tz = CalendarDay.resolveTimeZone(timezone)
        var localCal = Calendar(identifier: .gregorian)
        localCal.timeZone = tz

        let explicitSlots = hasExplicitSlots(notificationHours)
        let slots = parseSlots(notificationHours)
        let nowDay = CalendarDayStamp.from(now, calendar: localCal)
        let safeHorizon = max(1, min(365, horizonDays))
        let horizonEndDay = nowDay.addingDays(safeHorizon)
        let horizonEndUTC = now.addingTimeInterval(Double(safeHorizon) * 86_400)
        let scopeKey = serverID ?? ""

        var candidates: [ScheduledLocalReminder] = []
        var eventDedupeKeys = Set<String>()
        var onceDayKeys = Set<String>()

        func addCandidate(
            sub: Subscription,
            rule: ReminderRule,
            whenUTC: Date,
            title: String,
            body: String,
            localDayOnceKey: String? = nil,
            intervalKey: String? = nil
        ) {
            guard whenUTC > now else { return }
            if let key = localDayOnceKey,
               consumedOnceKeys.contains(key) || onceDayKeys.contains(key) {
                return
            }
            let epochMinute = Int(floor(whenUTC.timeIntervalSince1970 / 60.0))
            let dedupeKey = "\(scopeKey)#\(sub.id)#\(epochMinute)"
            guard eventDedupeKeys.insert(dedupeKey).inserted else { return }
            if let key = localDayOnceKey {
                onceDayKeys.insert(key)
            }
            let numID = deterministicNotificationID(scopeKey: scopeKey, subID: sub.id, epochMinute: epochMinute)
            let identifier = "st_\(String(numID, radix: 16))"
            let deepLink = WidgetLink.subscriptionDetail(id: sub.id, scheme: urlScheme, serverID: serverID)
            candidates.append(
                ScheduledLocalReminder(
                    id: identifier,
                    numericID: numID,
                    subscriptionID: sub.id,
                    subscriptionName: sub.name,
                    title: title,
                    body: body,
                    scheduledAtUTC: whenUTC,
                    deepLink: deepLink,
                    serverID: serverID,
                    ruleID: rule.id,
                    onceKey: localDayOnceKey,
                    intervalKey: intervalKey
                )
            )
        }

        for sub in subscriptions {
            guard sub.isActive,
                  !sub.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  sub.canScheduleExpiry,
                  !sub.isLifetime,
                  !sub.isUnknownMode,
                  sub.lifecycleState == "normal",
                  let expiryUTC = sub.parsedExpiryDate else { continue }
            if sub.isOnce {
                let expDay = CalendarDayStamp.from(expiryUTC, calendar: localCal)
                if expDay < nowDay { continue }
            }

            let effectiveRules: [ReminderRule]
            if !sub.reminderRules.isEmpty {
                effectiveRules = sub.reminderRules.filter(\.isEnabled)
                if effectiveRules.isEmpty { continue }
            } else if let legacyValue = sub.reminderValue, legacyValue >= 0 {
                let rawUnit = (sub.reminderUnit ?? "days").lowercased()
                let unit = (rawUnit == "hour" || rawUnit == "hours") ? "hours" : "days"
                effectiveRules = [
                    ReminderRule(
                        id: "legacy",
                        type: legacyValue == 0 ? "on_expiry" : "before_expiry",
                        value: legacyValue,
                        unit: unit,
                        matchMode: "exact"
                    )
                ]
            } else {
                effectiveRules = [
                    ReminderRule(
                        id: "default",
                        type: "before_expiry",
                        value: 3,
                        unit: "days",
                        matchMode: "exact"
                    )
                ]
            }

            let expiryDay = CalendarDayStamp.from(expiryUTC, calendar: localCal)
            var dayNonOverdueMatches: [CalendarDayStamp: [DayRuleMatch]] = [:]

            for rule in effectiveRules {
                if let ack = rule.acknowledgedAt, !ack.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continue
                }
                let isHours = rule.unit == "hours" || rule.unit == "hour"
                let value = max(0, rule.value)
                let effectiveWindowMode: String
                if rule.repeatInWindow == "once" || rule.repeatInWindow == "every_hour" {
                    effectiveWindowMode = rule.repeatInWindow!
                } else {
                    effectiveWindowMode = notifyEveryAllowedHour ? "every_hour" : "once"
                }
                let emitOncePerDay = effectiveWindowMode == "once"

                func makeOnceKey(_ dayKey: String) -> String {
                    "\(scopeKey)|\(sub.id)|\(rule.id)|\(sub.expiryDate)|\(tz.identifier)|\(dayKey)|\(rule.type):\(rule.value):\(rule.unit):\(rule.matchMode ?? ""):\(effectiveWindowMode)"
                }

                if rule.type == "after_expiry" {
                    let stepHours = (rule.repeatInterval ?? 0) > 0 ? rule.repeatInterval! : 24
                    let intervalKey = "\(scopeKey)|\(sub.id)|\(rule.id)|\(sub.expiryDate)"
                    let persistedLastUTC = lastEmittedByIntervalKey[intervalKey]
                    let firstEligibleUTC = value > 0
                        ? expiryUTC.addingTimeInterval(Double(isHours ? value : value * 24) * 3600)
                        : expiryUTC

                    if isHours && notificationHours.isEmpty {
                        var nextUTC = firstEligibleUTC
                        let stepSeconds = Double(stepHours) * 3600
                        let earliestAfterLast = persistedLastUTC?.addingTimeInterval(stepSeconds)
                        if nextUTC <= now {
                            let elapsed = now.timeIntervalSince(firstEligibleUTC)
                            let stepsNeeded = floor(elapsed / stepSeconds) + 1
                            nextUTC = firstEligibleUTC.addingTimeInterval(stepsNeeded * stepSeconds)
                        }
                        if let earliest = earliestAfterLast {
                            while nextUTC < earliest {
                                nextUTC = nextUTC.addingTimeInterval(stepSeconds)
                            }
                        }
                        var emitted = 0
                        while nextUTC <= horizonEndUTC && emitted < maxSlots {
                            let overdueHours = Int(nextUTC.timeIntervalSince(expiryUTC) / 3600)
                            let label = overdueHours >= 24
                                ? " 已逾期 \(overdueHours / 24) 天"
                                : " 已逾期 \(max(1, overdueHours)) 小时"
                            addCandidate(
                                sub: sub,
                                rule: rule,
                                whenUTC: nextUTC,
                                title: "订阅已逾期",
                                body: buildBody(sub, timingLabel: label),
                                intervalKey: intervalKey
                            )
                            emitted += 1
                            nextUTC = nextUTC.addingTimeInterval(stepSeconds)
                        }
                    } else {
                        let startDay = expiryDay > nowDay ? expiryDay : nowDay
                        let endDay = nowDay.addingDays(safeHorizon)
                        let minIntervalSeconds = Double(stepHours) * 3600
                        var lastEmittedUTC = persistedLastUTC
                        var emitted = 0
                        var day = startDay
                        while day <= endDay && emitted < maxSlots {
                            let dayKey = day.key
                            for slot in slots {
                                let whenUTC = dateAtLocalSlot(day, slot: slot, calendar: localCal)
                                guard whenUTC > now, whenUTC >= firstEligibleUTC else { continue }
                                if let last = lastEmittedUTC,
                                   whenUTC.timeIntervalSince(last) + 0.5 < minIntervalSeconds {
                                    continue
                                }
                                let overdueDays = expiryDay.days(until: day)
                                let overdueHours = Int(whenUTC.timeIntervalSince(expiryUTC) / 3600)
                                let label = overdueDays > 0
                                    ? " 已逾期 \(overdueDays) 天"
                                    : " 已逾期 \(max(1, overdueHours)) 小时"
                                let beforeCount = candidates.count
                                addCandidate(
                                    sub: sub,
                                    rule: rule,
                                    whenUTC: whenUTC,
                                    title: "订阅已逾期",
                                    body: buildBody(sub, timingLabel: label),
                                    localDayOnceKey: (emitOncePerDay && stepHours >= 24) ? makeOnceKey(dayKey) : nil,
                                    intervalKey: intervalKey
                                )
                                if candidates.count > beforeCount {
                                    lastEmittedUTC = whenUTC
                                    emitted += 1
                                    if emitted >= maxSlots { break }
                                }
                            }
                            day = day.addingDays(1)
                        }
                    }
                    continue
                }

                if isHours {
                    switch rule.type {
                    case "before_expiry":
                        if rule.matchMode == "range" && value > 0 {
                            let ruleStartUTC = expiryUTC.addingTimeInterval(-Double(value) * 3600)
                            let effectiveEndUTC = min(expiryUTC, horizonEndUTC)
                            if effectiveEndUTC <= now || effectiveEndUTC < ruleStartUTC { break }
                            if explicitSlots {
                                let scanStartUTC = max(ruleStartUTC, now)
                                let startDay = CalendarDayStamp.from(scanStartUTC, calendar: localCal)
                                let endDay = CalendarDayStamp.from(effectiveEndUTC, calendar: localCal)
                                var emitted = 0
                                var day = startDay
                                while day <= endDay && emitted < maxSlots {
                                    for slot in slots {
                                        let whenUTC = dateAtLocalSlot(day, slot: slot, calendar: localCal)
                                        guard whenUTC > now, whenUTC >= ruleStartUTC, whenUTC <= effectiveEndUTC else { continue }
                                        let remMinutes = expiryUTC.timeIntervalSince(whenUTC) / 60.0
                                        let remHours = Int(ceil(remMinutes / 60.0))
                                        let label = remMinutes <= 0 ? " 即将到期" : " 将在 \(remHours) 小时后到期"
                                        let beforeCount = candidates.count
                                        addCandidate(
                                            sub: sub,
                                            rule: rule,
                                            whenUTC: whenUTC,
                                            title: "即将到期提醒",
                                            body: buildBody(sub, timingLabel: label)
                                        )
                                        if candidates.count > beforeCount {
                                            emitted += 1
                                            if emitted >= maxSlots { break }
                                        }
                                    }
                                    day = day.addingDays(1)
                                }
                            } else {
                                var whenUTC = ruleStartUTC
                                if whenUTC <= now {
                                    let elapsed = now.timeIntervalSince(ruleStartUTC)
                                    let stepsNeeded = floor(elapsed / 3600.0) + 1
                                    whenUTC = ruleStartUTC.addingTimeInterval(stepsNeeded * 3600.0)
                                }
                                var emitted = 0
                                while whenUTC <= effectiveEndUTC && emitted < maxSlots {
                                    let remMinutes = expiryUTC.timeIntervalSince(whenUTC) / 60.0
                                    let remHours = Int(ceil(remMinutes / 60.0))
                                    let label = remMinutes <= 0 ? " 即将到期" : " 将在 \(remHours) 小时后到期"
                                    let beforeCount = candidates.count
                                    addCandidate(
                                        sub: sub,
                                        rule: rule,
                                        whenUTC: whenUTC,
                                        title: "即将到期提醒",
                                        body: buildBody(sub, timingLabel: label)
                                    )
                                    if candidates.count > beforeCount { emitted += 1 }
                                    whenUTC = whenUTC.addingTimeInterval(3600.0)
                                }
                            }
                        } else {
                            let whenUTC = expiryUTC.addingTimeInterval(-Double(value) * 3600)
                            let label = value == 0 ? " 即将到期" : " 将在 \(value) 小时后到期"
                            addCandidate(
                                sub: sub,
                                rule: rule,
                                whenUTC: whenUTC,
                                title: "即将到期提醒",
                                body: buildBody(sub, timingLabel: label)
                            )
                        }
                    case "on_expiry":
                        addCandidate(
                            sub: sub,
                            rule: rule,
                            whenUTC: expiryUTC,
                            title: "今日到期提醒",
                            body: buildBody(sub, timingLabel: " 已到续费时间")
                        )
                    default:
                        break
                    }
                } else {
                    switch rule.type {
                    case "before_expiry":
                        if rule.matchMode == "range" && value > 0 {
                            let rangeStartDay = expiryDay.addingDays(-value)
                            let clampedStart = rangeStartDay > nowDay ? rangeStartDay : nowDay
                            let clampedEnd = expiryDay < horizonEndDay ? expiryDay : horizonEndDay
                            var day = clampedStart
                            while day <= clampedEnd {
                                let d = day.days(until: expiryDay)
                                dayNonOverdueMatches[day, default: []].append(
                                    DayRuleMatch(
                                        rule: rule,
                                        rank: value * 24,
                                        exactPriority: 1,
                                        title: d == 0 ? "今日到期提醒" : "即将到期提醒",
                                        label: d == 0 ? " 今天到期" : " 将在 \(d) 天后到期"
                                    )
                                )
                                day = day.addingDays(1)
                            }
                        } else {
                            let targetDay = expiryDay.addingDays(-value)
                            if targetDay >= nowDay {
                                dayNonOverdueMatches[targetDay, default: []].append(
                                    DayRuleMatch(
                                        rule: rule,
                                        rank: value * 24,
                                        exactPriority: 0,
                                        title: value == 0 ? "今日到期提醒" : "即将到期提醒",
                                        label: value == 0 ? " 今天到期" : " 将在 \(value) 天后到期"
                                    )
                                )
                            }
                        }
                    case "on_expiry":
                        if expiryDay >= nowDay {
                            dayNonOverdueMatches[expiryDay, default: []].append(
                                DayRuleMatch(
                                    rule: rule,
                                    rank: 0,
                                    exactPriority: 0,
                                    title: "今日到期提醒",
                                    label: " 今天到期"
                                )
                            )
                        }
                    default:
                        break
                    }
                }
            }

            // Pick highest-priority rule per local day (same rank: exact wins over range; then rule.id).
            for day in dayNonOverdueMatches.keys.sorted() {
                guard let winner = dayNonOverdueMatches[day]?.sorted(by: { a, b in
                    if a.rank != b.rank { return a.rank < b.rank }
                    if a.exactPriority != b.exactPriority { return a.exactPriority < b.exactPriority }
                    return a.rule.id < b.rule.id
                }).first else { continue }

                let rule = winner.rule
                let effectiveWindowMode: String
                if rule.repeatInWindow == "once" || rule.repeatInWindow == "every_hour" {
                    effectiveWindowMode = rule.repeatInWindow!
                } else {
                    effectiveWindowMode = notifyEveryAllowedHour ? "every_hour" : "once"
                }
                let emitOncePerDay = effectiveWindowMode == "once"
                let onceKey = "\(scopeKey)|\(sub.id)|\(rule.id)|\(sub.expiryDate)|\(tz.identifier)|\(day.key)|\(rule.type):\(rule.value):\(rule.unit):\(rule.matchMode ?? ""):\(effectiveWindowMode)"

                for slot in slots {
                    addCandidate(
                        sub: sub,
                        rule: rule,
                        whenUTC: dateAtLocalSlot(day, slot: slot, calendar: localCal),
                        title: winner.title,
                        body: buildBody(sub, timingLabel: winner.label),
                        localDayOnceKey: emitOncePerDay ? onceKey : nil
                    )
                }
            }
        }

        candidates.sort { a, b in
            if a.scheduledAtUTC != b.scheduledAtUTC { return a.scheduledAtUTC < b.scheduledAtUTC }
            return a.subscriptionName < b.subscriptionName
        }

        if candidates.count > maxSlots {
            return Array(candidates.prefix(maxSlots))
        }
        return candidates
    }
}
