package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter

enum class SubscriptionMode(val wireValue: String, val label: String) {
    CYCLE("cycle", "循环"),
    RESET("reset", "到期重置"),
    ONCE("once", "一次性"),
    LIFETIME("lifetime", "永久"),
    UNKNOWN("unknown", "暂不支持");

    companion object {
        fun parse(raw: String?): SubscriptionMode {
            if (raw.isNullOrBlank()) return CYCLE
            return entries.firstOrNull { it.wireValue == raw.trim() } ?: UNKNOWN
        }
    }
}

enum class ExpiryAction(val wireValue: String, val label: String) {
    DELETE("delete", "自动删除"),
    ARCHIVE("archive", "自动归档"),
    KEEP("keep", "保留记录");

    companion object {
        fun parse(raw: String?): ExpiryAction? = entries.firstOrNull { it.wireValue == raw?.trim() }
    }
}

enum class LifecycleState(val wireValue: String) {
    NORMAL("normal"), ARCHIVED("archived"), TRASHED("trashed"), PURGED("purged");

    companion object {
        fun parse(raw: String?): LifecycleState = entries.firstOrNull { it.wireValue == raw?.trim() } ?: NORMAL
    }
}

const val MODES_HEADER = "X-SubsTracker-Modes"
const val DEFAULT_RETENTION_DAYS = 7
const val MODE_CAPABILITY_VERSION = 1

fun isValidCalendarDay(day: String?): Boolean {
    if (day == null || !Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(day)) return false
    return runCatching { LocalDate.parse(day) }.isSuccess
}

/**
 * Pure lifecycle decision aligned with the frozen transitions vector. Purely advisory on the
 * client: server automation is authoritative, the client never deletes or purges locally.
 */
fun decideLifecycleTransition(
    subscriptionMode: String,
    expiryDay: String?,
    expiryAction: String?,
    lifecycleState: String,
    isActive: Boolean,
    revision: Int,
    taskRevision: Int?,
    nowIso: String,
    timezone: String,
    processedAt: String? = null,
    purgeAt: String? = null,
): String {
    if (taskRevision != null && taskRevision != revision) return "none"
    if (subscriptionMode != "once") return "none"
    if (!isValidCalendarDay(expiryDay)) return "none"
    val now = runCatching { Instant.parse(nowIso) }.getOrNull() ?: return "none"
    val zone = runCatching { ZoneId.of(timezone.trim()) }.getOrNull() ?: return "none"
    val today = now.atZone(zone).toLocalDate()
    val expiry = LocalDate.parse(expiryDay)
    if (lifecycleState == "trashed") {
        if (expiryAction != "delete") return "none"
        val p = processedAt?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return "none"
        val pg = purgeAt?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return "none"
        if (pg.epochSecond - p.epochSecond != 168L * 3600L) return "none"
        return if (!now.isBefore(pg)) "purge" else "none"
    }
    if (!isActive || lifecycleState != "normal") return "none"
    if (!today.isAfter(expiry)) return "none"
    return when (expiryAction) {
        "delete" -> "trash"
        "archive" -> "archive"
        else -> "none"
    }
}

fun SubscriptionModesCapability.supportsMode(mode: SubscriptionMode): Boolean {
    return when (mode) {
        SubscriptionMode.CYCLE, SubscriptionMode.RESET -> true
        SubscriptionMode.ONCE -> modes.contains("once")
        SubscriptionMode.LIFETIME -> modes.contains("lifetime")
        SubscriptionMode.UNKNOWN -> false
    }
}

fun SubscriptionModesCapability.supportsAction(action: ExpiryAction): Boolean {
    if (action == ExpiryAction.KEEP) return true
    return automationReady && actions.contains(action.wireValue)
}

fun formatLocalDay(instant: Instant, timezone: String): String {
    val zone = runCatching { ZoneId.of(timezone) }.getOrElse { ZoneId.of("Asia/Shanghai") }
    return instant.atZone(zone).toLocalDate().format(DateTimeFormatter.ISO_LOCAL_DATE)
}
