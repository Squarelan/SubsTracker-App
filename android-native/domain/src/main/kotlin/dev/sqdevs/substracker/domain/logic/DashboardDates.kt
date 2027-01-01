package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.Subscription
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.time.Instant

enum class DashboardPriceState { UNPRICED, ZERO, PRICED;
    companion object {
        fun parse(raw: String?): DashboardPriceState? = when (raw?.trim()?.lowercase()) {
            "unpriced" -> UNPRICED; "zero" -> ZERO; "priced" -> PRICED; else -> null
        }
    }
}

fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
fun JsonObject.dbl(key: String): Double? = (this[key] as? JsonPrimitive)?.doubleOrNull?.takeIf { it.isFinite() }
fun JsonObject.intVal(key: String): Int? = (this[key] as? JsonPrimitive)?.intOrNull
fun JsonObject.boolVal(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull

data class DashboardUpcomingEntry(
    val name: String,
    val subscriptionId: String?,
    val amount: Double?,
    val amountCNY: Double?,
    val currency: String,
    val rawRenewalDate: String?,
    val rawDaysUntilRenewal: Int?,
    val priceState: DashboardPriceState?,
    val customType: String?,
    val subscriptionMode: String,
    val canRenew: Boolean?,
    val raw: JsonObject,
) {
    companion object {
        fun fromJson(json: JsonObject): DashboardUpcomingEntry = DashboardUpcomingEntry(
            name = json.str("name") ?: "已失效订阅",
            subscriptionId = json.str("subscriptionId") ?: json.str("subId") ?: json.str("subID"),
            amount = json.dbl("amount"), amountCNY = json.dbl("amountCNY"),
            currency = (json.str("currency") ?: "CNY").uppercase(),
            rawRenewalDate = json.str("renewalDate") ?: json.str("expiryDate"),
            rawDaysUntilRenewal = json.intVal("daysUntilRenewal") ?: json.intVal("daysRemaining"),
            priceState = DashboardPriceState.parse(json.str("priceState")),
            customType = json.str("customType"),
            subscriptionMode = json.str("subscriptionMode") ?: "cycle",
            canRenew = json.boolVal("canRenew"), raw = json,
        )
    }
}

data class DashboardPaymentEntry(
    val name: String,
    val subscriptionId: String?,
    val paymentId: String?,
    val amount: Double?,
    val amountCNY: Double?,
    val currency: String,
    val rawPaymentDate: String?,
    val note: String,
    val priceState: DashboardPriceState?,
    val subscriptionPurged: Boolean,
    val raw: JsonObject,
) {
    companion object {
        fun fromJson(json: JsonObject): DashboardPaymentEntry = DashboardPaymentEntry(
            name = json.str("name") ?: "已失效订阅",
            subscriptionId = json.str("subscriptionId") ?: json.str("subId") ?: json.str("subID"),
            paymentId = json.str("paymentId") ?: json.str("id"),
            amount = json.dbl("amount"), amountCNY = json.dbl("amountCNY"),
            currency = (json.str("currency") ?: "CNY").uppercase(),
            rawPaymentDate = json.str("paymentDate") ?: json.str("date"),
            note = json.str("note") ?: "",
            priceState = DashboardPriceState.parse(json.str("priceState")),
            subscriptionPurged = json.boolVal("subscriptionPurged") == true, raw = json,
        )
    }
}

data class UpcomingDisplayResult(
    val subtitle: String, val dateText: String? = null, val days: Int? = null,
    val dateDisagreesWithServer: Boolean = false, val isOutOfWindow: Boolean = false,
)

fun resolveUpcomingDisplay(
    entry: DashboardUpcomingEntry, timezone: String, now: Instant, snapshotFreshSameDay: Boolean = true,
): UpcomingDisplayResult {
    val targetDay = resolveCalendarDay(entry.rawRenewalDate, timezone)
    if (targetDay != null) {
        val today = calendarDayFromInstant(now, timezone)
        val days = today.daysUntil(targetDay)
        return UpcomingDisplayResult(
            dateText = targetDay.formatted, days = days,
            subtitle = "${targetDay.formatted} · ${formatExpiryCountdown(days)}",
            dateDisagreesWithServer = entry.rawDaysUntilRenewal != null && entry.rawDaysUntilRenewal != days,
            isOutOfWindow = days < 0 || days > 7,
        )
    }
    if (snapshotFreshSameDay && entry.rawDaysUntilRenewal != null) {
        val days = entry.rawDaysUntilRenewal
        return UpcomingDisplayResult(formatExpiryCountdown(days), days = days, isOutOfWindow = days < 0 || days > 7)
    }
    return UpcomingDisplayResult("到期日待确认")
}

fun formatPaymentSubtitle(entry: DashboardPaymentEntry, timezone: String): String {
    val day = resolveCalendarDay(entry.rawPaymentDate, timezone)
    val dateText = day?.formatted ?: "支付日待确认"
    return if (entry.note.isNotEmpty()) "$dateText · ${entry.note}" else dateText
}

fun formatDashboardPrice(
    priceState: DashboardPriceState?, amount: Double?, currency: String, matchedSubscription: Subscription? = null,
): String = when (priceState) {
    DashboardPriceState.UNPRICED -> "未定价"
    DashboardPriceState.ZERO -> formatAmount(0.0, currency)
    DashboardPriceState.PRICED -> if (amount != null && amount > 0) formatAmount(amount, currency) else "价格待确认"
    null -> when {
        amount != null && amount > 0 -> formatAmount(amount, currency)
        matchedSubscription?.amount == null && matchedSubscription != null -> "未定价"
        matchedSubscription != null -> formatAmount(matchedSubscription.amount, matchedSubscription.currency)
        else -> "价格待确认"
    }
}

fun DashboardStats.upcomingEntries() = upcomingRenewals.map { DashboardUpcomingEntry.fromJson(it) }
fun DashboardStats.paymentEntries() = recentPayments.map { DashboardPaymentEntry.fromJson(it) }
