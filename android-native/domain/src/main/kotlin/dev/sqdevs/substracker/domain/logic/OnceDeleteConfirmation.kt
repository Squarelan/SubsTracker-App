package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.Subscription
import java.time.Instant

/** Reasons mirroring the Web/iOS once + expiryAction=delete confirmation contract. */
enum class DeleteConfirmReason(val label: String) {
    CREATE("新建一次性自动删除"),
    CLONE("复制一次性自动删除"),
    SWITCHED_MODE("切换为一次性自动删除"),
    SWITCHED_TO_DELETE("策略改为自动删除"),
    ADVANCED_EXPIRY("提前到期日期"),
    REACTIVATED_EXPIRED("重新启用已过期订阅"),
}

data class OnceDeleteConfirmation(
    val required: Boolean,
    val alreadyExpired: Boolean = false,
    val reason: DeleteConfirmReason? = null,
)

private fun normalizedDay(raw: String?, timezone: String): String? {
    if (raw.isNullOrBlank()) return null
    val trimmed = raw.trim()
    // Keep pure calendar days as-is; project timestamps into the instance timezone.
    parsePlainCalendarDay(trimmed)?.let { return it.formatted }
    return resolveCalendarDay(trimmed, timezone)?.formatted
}

fun subscriptionExpiryDay(sub: Subscription, timezone: String): String? =
    normalizedDay(sub.expiryDay?.takeIf { it.isNotBlank() } ?: sub.expiryDate, timezone)

/**
 * Mirrors server normalizeMode() confirmation rules:
 *  - creating/cloning once + delete needs confirmation;
 *  - switching a subscription to once or switching its action to delete;
 *  - editing to an earlier expiry date (提前到期);
 *  - reactivating a disabled, already-expired once(delete) subscription.
 * deleteConfirmed is never implied by an unchanged edit; caller only sends it after a real
 * user confirmation for the current values.
 */
fun evaluateOnceDeleteConfirmation(
    isEdit: Boolean,
    existing: Subscription?,
    subscriptionMode: String,
    expiryAction: String?,
    expiryDate: String?,
    isActive: Boolean,
    timezone: String,
    now: Instant = Instant.now(),
): OnceDeleteConfirmation {
    val action = expiryAction ?: "keep"
    if (subscriptionMode != "once" || action != "delete") return OnceDeleteConfirmation(false)
    val today = calendarDayFromInstant(now, timezone).formatted
    val nextDay = normalizedDay(expiryDate, timezone)
    val isExpiredNow = nextDay != null && nextDay < today
    if (!isEdit || existing == null) {
        return OnceDeleteConfirmation(true, isExpiredNow, DeleteConfirmReason.CREATE)
    }
    if (existing.subscriptionMode != "once") {
        return OnceDeleteConfirmation(true, isExpiredNow, DeleteConfirmReason.SWITCHED_MODE)
    }
    if ((existing.expiryAction ?: "keep") != "delete") {
        return OnceDeleteConfirmation(true, isExpiredNow, DeleteConfirmReason.SWITCHED_TO_DELETE)
    }
    val prevDay = subscriptionExpiryDay(existing, timezone)
    if (prevDay != null && nextDay != null && nextDay < prevDay) {
        return OnceDeleteConfirmation(true, isExpiredNow, DeleteConfirmReason.ADVANCED_EXPIRY)
    }
    if (!existing.isActive && isActive && isExpiredNow) {
        return OnceDeleteConfirmation(true, true, DeleteConfirmReason.REACTIVATED_EXPIRED)
    }
    return OnceDeleteConfirmation(false)
}

/** Server toggle-status requires deleteConfirmed when re-enabling an expired once(delete) subscription. */
fun needsExpiredOnceReactivationConfirm(
    subscription: Subscription,
    nextActive: Boolean,
    timezone: String,
    now: Instant = Instant.now(),
): Boolean {
    if (subscription.isActive || !nextActive) return false
    if (subscription.subscriptionMode != "once" || subscription.expiryAction != "delete") return false
    val expiryDay = subscriptionExpiryDay(subscription, timezone) ?: return false
    val today = calendarDayFromInstant(now, timezone).formatted
    return expiryDay < today
}
