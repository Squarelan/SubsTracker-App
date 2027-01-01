package dev.sqdevs.substracker.domain.logic

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

data class CalendarDay(val year: Int, val month: Int, val day: Int) : Comparable<CalendarDay> {
    val formatted: String get() = "%04d-%02d-%02d".format(year, month, day)
    val localDate: LocalDate get() = LocalDate.of(year, month, day)
    fun daysUntil(other: CalendarDay): Int = ChronoUnit.DAYS.between(localDate, other.localDate).toInt()
    override fun compareTo(other: CalendarDay): Int = localDate.compareTo(other.localDate)
    override fun toString(): String = formatted
}

fun parsePlainCalendarDay(raw: String): CalendarDay? {
    val trimmed = raw.trim()
    if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(trimmed)) return null
    return runCatching { LocalDate.parse(trimmed) }.getOrNull()?.let { CalendarDay(it.year, it.monthValue, it.dayOfMonth) }
}

fun zoneOrDefault(timezone: String): ZoneId {
    val t = timezone.trim()
    if (t.isEmpty() || t.equals("UTC", true) || t.equals("ETC/UTC", true) || t.equals("GMT", true) || t == "Z") return ZoneId.of("UTC")
    return runCatching { ZoneId.of(t) }.getOrElse { ZoneId.of("Asia/Shanghai") }
}

fun calendarDayFromInstant(instant: Instant, timezone: String): CalendarDay {
    val local = instant.atZone(zoneOrDefault(timezone)).toLocalDate()
    return CalendarDay(local.year, local.monthValue, local.dayOfMonth)
}

private val tzSuffix = Regex("(?:[zZ]|[+-]\\d{2}:?\\d{2})$")

/** Resolve a server date string: pure calendar days stay pure; instants are projected to server zone. */
fun resolveCalendarDay(raw: String?, timezone: String): CalendarDay? {
    if (raw == null) return null
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return null
    parsePlainCalendarDay(trimmed)?.let { return it }
    val instant = runCatching { Instant.parse(trimmed) }.getOrNull()
    if (instant != null && tzSuffix.containsMatchIn(trimmed)) return calendarDayFromInstant(instant, timezone)
    val local = runCatching { LocalDate.parse(trimmed.take(10)) }.getOrNull()
    if (local != null) return CalendarDay(local.year, local.monthValue, local.dayOfMonth)
    return runCatching { java.time.OffsetDateTime.parse(trimmed).toInstant() }.getOrNull()?.let { calendarDayFromInstant(it, timezone) }
}

fun formatDateInTimezone(instant: Instant, timezone: String): String =
    calendarDayFromInstant(instant, timezone).formatted

fun daysBetweenInTimezone(from: Instant, to: Instant, timezone: String): Int =
    calendarDayFromInstant(from, timezone).daysUntil(calendarDayFromInstant(to, timezone))

fun nowFormatted(instant: Instant, timezone: String): String =
    instant.atZone(zoneOrDefault(timezone)).format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm"))
