package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.Subscription
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import kotlin.math.ceil

data class ScheduledLocalReminder(
    val id: Int,
    val subscriptionId: String,
    val subscriptionName: String,
    val title: String,
    val body: String,
    val scheduledAt: Instant,
    val deepLink: String,
    val serverId: String? = null,
    val ruleId: String? = null,
    val onceKey: String? = null,
    val intervalKey: String? = null,
    /** Stable per-occurrence dedupe key: instance, subscription, rule/version, and planned instant. */
    val occurrenceKey: String? = null,
)

private data class Slot(val hour: Int, val minute: Int)

private fun parseSlots(rawHours: List<String>, hasExplicit: Boolean): List<Slot> {
    val seen = mutableSetOf<Int>()
    val slots = mutableListOf<Slot>()
    var wildcard = !hasExplicit
    for (raw in rawHours) {
        val s = raw.trim().replace('：', ':')
        if (s.isEmpty()) continue
        if (s == "*" || s.equals("all", true)) { wildcard = true; continue }
        val hm = Regex("^(\\d{1,2}):(\\d{1,2})$").matchEntire(s)
        if (hm != null) {
            val h = hm.groupValues[1].toIntOrNull() ?: continue
            val m = hm.groupValues[2].toIntOrNull() ?: continue
            if (h in 0..23 && m in 0..59 && seen.add(h * 60 + m)) slots.add(Slot(h, m))
            continue
        }
        val hOnly = s.toIntOrNull() ?: continue
        if (hOnly in 0..23 && seen.add(hOnly * 60)) slots.add(Slot(hOnly, 0))
    }
    if (slots.isEmpty() || wildcard) return listOf(Slot(9, 0))
    return slots.sortedBy { it.hour * 60 + it.minute }
}

private fun hasExplicitSlots(rawHours: List<String>): Boolean = rawHours.any { raw ->
    val s = raw.trim().replace('：', ':')
    if (s.isEmpty() || s == "*" || s.equals("all", true)) false
    else Regex("^\\d{1,2}(:\\d{1,2})?$").matches(s)
}

private fun deterministicNotificationId(scopeKey: String, subId: String, epochMinute: Long): Int {
    var hash = -0x7e326e3b // 0x811c9dc5 as signed int
    for (c in "$scopeKey|$subId@$epochMinute") {
        hash = hash xor c.code
        hash *= 0x01000193
    }
    return if (hash == 0) 1 else hash and 0x7fffffff
}

private fun buildDeepLink(subId: String, serverId: String?): String {
    val encoded = java.net.URLEncoder.encode(subId, "UTF-8").replace("+", "%20")
    return if (serverId.isNullOrEmpty()) "substracker://sub/$encoded"
    else "substracker://sub/$encoded?serverId=${java.net.URLEncoder.encode(serverId, "UTF-8")}"
}

fun localDayKey(day: LocalDate): String = "%04d-%02d-%02d".format(day.year, day.monthValue, day.dayOfMonth)

fun nextAllowedSlot(now: Instant, timezone: String, notificationHours: List<String>): Instant {
    val zone = zoneOrDefault(timezone)
    val local = now.atZone(zone)
    val explicit = hasExplicitSlots(notificationHours)
    val slots = parseSlots(notificationHours, explicit)
    val today = local.toLocalDate()
    for (dayOffset in 0..2) {
        val date = today.plusDays(dayOffset.toLong())
        for (slot in slots) {
            val zdt = date.atTime(slot.hour, slot.minute).atZone(zone)
            if (zdt.toInstant().isAfter(now)) return zdt.toInstant()
        }
    }
    return now.plus(1, ChronoUnit.HOURS)
}

/**
 * Builds the forward local reminder plan aligned with the server scheduler semantics.
 * Client only schedules; it never mutates subscriptions or invents lifecycle transitions.
 */
fun buildLocalReminderPlan(
    subscriptions: List<Subscription>,
    notificationHours: List<String>,
    timezone: String,
    now: Instant,
    maxSlots: Int = 120,
    notifyEveryAllowedHour: Boolean = false,
    serverId: String? = null,
    horizonDays: Int = 60,
    consumedOnceKeys: Set<String> = emptySet(),
    lastEmittedByIntervalKey: Map<String, Instant> = emptyMap(),
): List<ScheduledLocalReminder> {
    if (maxSlots <= 0) return emptyList()
    val zone = zoneOrDefault(timezone)
    val explicitSlots = hasExplicitSlots(notificationHours)
    val slots = parseSlots(notificationHours, explicitSlots)
    val today = now.atZone(zone).toLocalDate()
    val safeHorizon = horizonDays.coerceIn(1, 365)
    val horizonEndDay = today.plusDays(safeHorizon.toLong())
    val horizonEnd = now.plus(safeHorizon.toLong(), ChronoUnit.DAYS)
    val scopeKey = serverId ?: ""
    val candidates = mutableListOf<ScheduledLocalReminder>()
    val eventDedupe = mutableSetOf<String>()
    val onceDayKeys = mutableSetOf<String>()

    fun atLocal(date: LocalDate, slot: Slot): Instant = date.atTime(LocalTime.of(slot.hour, slot.minute)).atZone(zone).toInstant()

    fun addCandidate(
        sub: Subscription, rule: ReminderRule, whenInstant: Instant, title: String, body: String,
        localDayOnceKey: String? = null, intervalKey: String? = null,
    ) {
        if (!whenInstant.isAfter(now)) return
        if (localDayOnceKey != null && (consumedOnceKeys.contains(localDayOnceKey) || onceDayKeys.contains(localDayOnceKey))) return
        val epochMinute = whenInstant.epochSecond / 60
        val key = "$scopeKey#${sub.id}#$epochMinute"
        if (!eventDedupe.add(key)) return
        if (localDayOnceKey != null) onceDayKeys.add(localDayOnceKey)
        val occurrenceKey = "$scopeKey|${sub.id}|${rule.id}|${sub.expiryDate}|r${sub.revision}|" +
            "${rule.type}:${rule.value}:${rule.unit}:${rule.matchMode ?: ""}:${rule.repeatInWindow ?: ""}:${rule.repeatInterval ?: 0}|" +
            "${whenInstant.epochSecond}"
        candidates.add(ScheduledLocalReminder(
            id = deterministicNotificationId(scopeKey, sub.id, epochMinute),
            subscriptionId = sub.id, subscriptionName = sub.name, title = title, body = body,
            scheduledAt = whenInstant, deepLink = buildDeepLink(sub.id, serverId),
            serverId = serverId, ruleId = rule.id, onceKey = localDayOnceKey, intervalKey = intervalKey,
            occurrenceKey = occurrenceKey,
        ))
    }

    fun body(sub: Subscription, label: String): String {
        val price = sub.amount?.let { " · ${formatAmount(it, sub.currency)}" } ?: ""
        return sub.name + label + price
    }

    data class DayMatch(val rule: ReminderRule, val rank: Int, val exactPriority: Int, val title: String, val label: String)

    for (sub in subscriptions) {
        if (!sub.isActive || sub.id.isBlank()) continue
        if (!sub.canScheduleExpiry || sub.isLifetime || sub.isUnknownMode || sub.lifecycleState != "normal") continue
        val rawExpiry = sub.effectiveExpiryRaw ?: continue
        val expiryInstant = parseExpiryInstant(rawExpiry, zone) ?: continue
        val expiryLocalDate = expiryInstant.atZone(zone).toLocalDate()

        val effectiveRules: List<ReminderRule> = when {
            sub.reminderRules.isNotEmpty() -> sub.reminderRules.filter { it.isEnabled }.ifEmpty { continue }
            sub.reminderValue != null && sub.reminderValue >= 0 -> {
                val unit = (sub.reminderUnit ?: "days").lowercase()
                val normUnit = if (unit == "hour" || unit == "hours") "hours" else "days"
                listOf(ReminderRule("legacy", if (sub.reminderValue == 0) "on_expiry" else "before_expiry", sub.reminderValue, normUnit, "exact"))
            }
            else -> listOf(ReminderRule("default", "before_expiry", 3, "days", "exact"))
        }
        if (sub.isOnce && expiryLocalDate.isBefore(today)) continue

        val dayNonOverdue = sortedMapOf<LocalDate, MutableList<DayMatch>>()

        for (rule in effectiveRules) {
            if (!rule.acknowledgedAt.isNullOrBlank()) continue
            val isHours = rule.unit.equals("hours", true) || rule.unit.equals("hour", true)
            val value = rule.value.coerceAtLeast(0)
            val windowMode = when (rule.repeatInWindow) {
                "once", "every_hour" -> rule.repeatInWindow!!
                else -> if (notifyEveryAllowedHour) "every_hour" else "once"
            }
            val emitOncePerDay = windowMode == "once"
            fun onceKey(dayKey: String) =
                "$scopeKey|${sub.id}|${rule.id}|${sub.expiryDate}|${zone.id}|$dayKey|${rule.type}:${rule.value}:${rule.unit}:${rule.matchMode ?: ""}:$windowMode"

            if (rule.type == "after_expiry") {
                val stepHours = rule.repeatInterval?.takeIf { it > 0 } ?: 24
                val intervalKey = "$scopeKey|${sub.id}|${rule.id}|${sub.expiryDate}"
                val firstEligible = if (value > 0) expiryInstant.plus((if (isHours) value.toLong() else value * 24L), ChronoUnit.HOURS) else expiryInstant
                if (isHours && notificationHours.isEmpty()) {
                    var next = firstEligible
                    val persisted = lastEmittedByIntervalKey[intervalKey]
                    if (!next.isAfter(now)) {
                        val stepMs = stepHours * 3_600_000L
                        val elapsed = now.toEpochMilli() - firstEligible.toEpochMilli()
                        next = firstEligible.plusMillis(((elapsed / stepMs) + 1) * stepMs)
                    }
                    persisted?.let { last ->
                        val earliest = last.plus(stepHours.toLong(), ChronoUnit.HOURS)
                        while (next.isBefore(earliest)) next = next.plus(stepHours.toLong(), ChronoUnit.HOURS)
                    }
                    val maxEnd = now.plus(safeHorizon.toLong(), ChronoUnit.DAYS)
                    var emitted = 0
                    while (!next.isAfter(maxEnd) && emitted < maxSlots) {
                        val overdueHours = ChronoUnit.HOURS.between(expiryInstant, next)
                        val label = if (overdueHours >= 24) " 已逾期 ${overdueHours / 24} 天" else " 已逾期 $overdueHours 小时"
                        addCandidate(sub, rule, next, "订阅已逾期", body(sub, label), intervalKey = intervalKey)
                        emitted++
                        next = next.plus(stepHours.toLong(), ChronoUnit.HOURS)
                    }
                } else {
                    val startDay = if (expiryLocalDate.isAfter(today)) expiryLocalDate else today
                    val endDay = today.plusDays(safeHorizon.toLong())
                    val minIntervalMin = stepHours * 60L
                    var lastEmitted = lastEmittedByIntervalKey[intervalKey]
                    var emitted = 0
                    var day = startDay
                    while (!day.isAfter(endDay) && emitted < maxSlots) {
                        for (slot in slots) {
                            val whenInstant = atLocal(day, slot)
                            if (!whenInstant.isAfter(now) || whenInstant.isBefore(firstEligible)) continue
                            if (lastEmitted != null && ChronoUnit.MINUTES.between(lastEmitted, whenInstant) < minIntervalMin) continue
                            val overdueDays = ChronoUnit.DAYS.between(expiryLocalDate, day)
                            val overdueHours = ChronoUnit.HOURS.between(expiryInstant, whenInstant)
                            val label = if (overdueDays > 0) " 已逾期 $overdueDays 天" else " 已逾期 ${if (overdueHours < 1) 1 else overdueHours} 小时"
                            val before = candidates.size
                            addCandidate(sub, rule, whenInstant, "订阅已逾期", body(sub, label),
                                localDayOnceKey = if (emitOncePerDay && stepHours >= 24) onceKey(localDayKey(day)) else null,
                                intervalKey = intervalKey)
                            if (candidates.size > before) {
                                lastEmitted = whenInstant; emitted++
                                if (emitted >= maxSlots) break
                            }
                        }
                        day = day.plusDays(1)
                    }
                }
                continue
            }

            if (isHours) {
                when (rule.type) {
                    "before_expiry" -> {
                        if (rule.matchMode == "range" && value > 0) {
                            val ruleStart = expiryInstant.minus(value.toLong(), ChronoUnit.HOURS)
                            val effectiveEnd = if (expiryInstant.isBefore(horizonEnd)) expiryInstant else horizonEnd
                            if (!effectiveEnd.isAfter(now) || effectiveEnd.isBefore(ruleStart)) continue
                            if (explicitSlots) {
                                val scanStart = if (ruleStart.isAfter(now)) ruleStart else now
                                var day = scanStart.atZone(zone).toLocalDate()
                                val endDay = effectiveEnd.atZone(zone).toLocalDate()
                                var emitted = 0
                                while (!day.isAfter(endDay) && emitted < maxSlots) {
                                    for (slot in slots) {
                                        val whenInstant = atLocal(day, slot)
                                        if (!whenInstant.isAfter(now) || whenInstant.isBefore(ruleStart) || whenInstant.isAfter(effectiveEnd)) continue
                                        val remMinutes = ChronoUnit.MINUTES.between(whenInstant, expiryInstant)
                                        val remHours = ceil(remMinutes / 60.0).toInt()
                                        val label = if (remMinutes <= 0) " 即将到期" else " 将在 $remHours 小时后到期"
                                        val before = candidates.size
                                        addCandidate(sub, rule, whenInstant, "即将到期提醒", body(sub, label))
                                        if (candidates.size > before) { emitted++; if (emitted >= maxSlots) break }
                                    }
                                    day = day.plusDays(1)
                                }
                            } else {
                                var whenInstant = ruleStart
                                if (!whenInstant.isAfter(now)) {
                                    val stepMs = 3_600_000L
                                    val elapsed = now.toEpochMilli() - ruleStart.toEpochMilli()
                                    whenInstant = ruleStart.plusMillis(((elapsed / stepMs) + 1) * stepMs)
                                }
                                var emitted = 0
                                while (!whenInstant.isAfter(effectiveEnd) && emitted < maxSlots) {
                                    val remMinutes = ChronoUnit.MINUTES.between(whenInstant, expiryInstant)
                                    val remHours = ceil(remMinutes / 60.0).toInt()
                                    val label = if (remMinutes <= 0) " 即将到期" else " 将在 $remHours 小时后到期"
                                    val before = candidates.size
                                    addCandidate(sub, rule, whenInstant, "即将到期提醒", body(sub, label))
                                    if (candidates.size > before) emitted++
                                    whenInstant = whenInstant.plus(1, ChronoUnit.HOURS)
                                }
                            }
                        } else {
                            val whenInstant = expiryInstant.minus(value.toLong(), ChronoUnit.HOURS)
                            val label = if (value == 0) " 即将到期" else " 将在 $value 小时后到期"
                            addCandidate(sub, rule, whenInstant, "即将到期提醒", body(sub, label))
                        }
                    }
                    "on_expiry" -> addCandidate(sub, rule, expiryInstant, "今日到期提醒", body(sub, " 已到续费时间"))
                }
            } else {
                when (rule.type) {
                    "before_expiry" -> {
                        if (rule.matchMode == "range" && value > 0) {
                            var day = expiryLocalDate.minusDays(value.toLong())
                            if (day.isBefore(today)) day = today
                            val end = if (expiryLocalDate.isBefore(horizonEndDay)) expiryLocalDate else horizonEndDay
                            while (!day.isAfter(end)) {
                                val d = ChronoUnit.DAYS.between(day, expiryLocalDate).toInt()
                                dayNonOverdue.getOrPut(day) { mutableListOf() }.add(
                                    DayMatch(rule, value * 24, 1,
                                        if (d == 0) "今日到期提醒" else "即将到期提醒",
                                        if (d == 0) " 今天到期" else " 将在 $d 天后到期"))
                                day = day.plusDays(1)
                            }
                        } else {
                            val day = expiryLocalDate.minusDays(value.toLong())
                            if (!day.isBefore(today)) dayNonOverdue.getOrPut(day) { mutableListOf() }.add(
                                DayMatch(rule, value * 24, 0,
                                    if (value == 0) "今日到期提醒" else "即将到期提醒",
                                    if (value == 0) " 今天到期" else " 将在 $value 天后到期"))
                        }
                    }
                    "on_expiry" -> if (!expiryLocalDate.isBefore(today)) dayNonOverdue.getOrPut(expiryLocalDate) { mutableListOf() }
                        .add(DayMatch(rule, 0, 0, "今日到期提醒", " 今天到期"))
                }
            }
        }

        for ((day, matches) in dayNonOverdue) {
            val winner = matches.sortedWith(compareBy<DayMatch> { it.rank }.thenBy { it.exactPriority }.thenBy { it.rule.id }).first()
            val rule = winner.rule
            val windowMode = when (rule.repeatInWindow) {
                "once", "every_hour" -> rule.repeatInWindow!!
                else -> if (notifyEveryAllowedHour) "every_hour" else "once"
            }
            val once = onceKey(scopeKey, sub, rule, zone.id, localDayKey(day), windowMode)
            for (slot in slots) addCandidate(sub, rule, atLocal(day, slot), winner.title, body(sub, winner.label),
                localDayOnceKey = if (windowMode == "once") once else null)
        }
    }
    candidates.sortWith(compareBy<ScheduledLocalReminder> { it.scheduledAt }.thenBy { it.subscriptionName })
    return if (candidates.size > maxSlots) candidates.take(maxSlots) else candidates
}

private fun onceKey(scopeKey: String, sub: Subscription, rule: ReminderRule, zoneId: String, dayKey: String, windowMode: String) =
    "$scopeKey|${sub.id}|${rule.id}|${sub.expiryDate}|$zoneId|$dayKey|${rule.type}:${rule.value}:${rule.unit}:${rule.matchMode ?: ""}:$windowMode"

fun parseExpiryInstant(raw: String, zone: ZoneId): Instant? {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return null
    parsePlainCalendarDay(trimmed)?.let { day ->
        return day.localDate.atStartOfDay(zone).toInstant()
    }
    return runCatching { Instant.parse(trimmed) }.getOrNull()
        ?: runCatching { ZonedDateTime.parse(trimmed).toInstant() }.getOrNull()
        ?: runCatching { java.time.OffsetDateTime.parse(trimmed).toInstant() }.getOrNull()
}
