package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.net.URLEncoder
import java.time.Instant
import java.time.temporal.ChronoUnit

@Serializable
data class WidgetUpcomingItem(
    val id: String = "", val name: String = "", val daysRemaining: Int = 0,
    val expiryDate: String = "", val amountText: String = "", val currency: String = "CNY",
    val isOverdue: Boolean = false, val deepLink: String = "",
    val iconMode: String? = null, val iconValue: String? = null, val iconColor: String? = null,
)

@Serializable
data class WidgetSnapshot(
    val schemaVersion: Int = 1, val updatedAt: String = "", val timezone: String = "Asia/Shanghai",
    val currencySymbol: String = "¥", val monthlyRecurring: Double = 0.0, val monthlyPaid: Double = 0.0,
    val activeCount: Int = 0, val expiringSoonCount: Int = 0,
    val upcomingItems: List<WidgetUpcomingItem> = emptyList(),
    val serverId: String? = null, val serverName: String? = null, val isPrivate: Boolean = false,
) {
    fun formatMonthlyRecurring(): String = if (isPrivate) "***" else String.format(java.util.Locale.US, "%s%.0f", currencySymbol, monthlyRecurring)
    fun toJsonString(): String = json.encodeToString(this)

    companion object {
        private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
        fun empty(timezone: String = "Asia/Shanghai") = WidgetSnapshot(updatedAt = "", timezone = timezone)
        fun decode(raw: String?): WidgetSnapshot? {
            if (raw.isNullOrBlank()) return null
            return runCatching { json.decodeFromString<WidgetSnapshot>(raw) }.getOrNull()
        }

        fun fromAppData(
            bootstrap: BootstrapData,
            dashboard: DashboardStats? = null,
            now: Instant = Instant.now(),
            serverId: String? = null,
            serverName: String? = null,
            hideSensitiveDetails: Boolean = false,
        ): WidgetSnapshot {
            val timezone = bootstrap.timezone.ifBlank { dashboard?.timezone ?: "Asia/Shanghai" }
            val active = bootstrap.subscriptions.filter {
                it.isActive && it.canScheduleExpiry && !it.isLifetime && !it.isUnknownMode && it.lifecycleState == "normal"
            }
            val withDays = active.mapNotNull { sub ->
                val raw = sub.effectiveExpiryRaw ?: return@mapNotNull null
                val instant = parseExpiryInstant(raw, zoneOrDefault(timezone)) ?: return@mapNotNull null
                val days = daysBetweenInTimezone(now, instant, timezone)
                if (sub.isOnce && days < 0) null else sub to days
            }.sortedBy { it.second }
            val expiring = dashboard?.activeSubscriptions?.expiringSoon ?: withDays.count { it.second in 0..7 }
            val query = if (!serverId.isNullOrEmpty()) "?serverId=${URLEncoder.encode(serverId, Charsets.UTF_8)}" else ""
            val items = withDays.take(5).map { (sub, days) ->
                val choice = sub.iconState?.icon
                val icon = if (hideSensitiveDetails) ResolvedSubscriptionIcon("symbol", "lock", "gray")
                else resolveSubscriptionIcon(listOf(sub.name, sub.customType, sub.category), choice)
                WidgetUpcomingItem(
                    id = sub.id,
                    name = if (hideSensitiveDetails) "已锁定订阅" else sub.name,
                    daysRemaining = days,
                    expiryDate = sub.effectiveExpiryRaw?.let { resolveCalendarDay(it, timezone)?.formatted } ?: "",
                    amountText = if (hideSensitiveDetails && sub.amount != null) "***" else formatAmount(sub.amount, sub.currency),
                    currency = sub.currency.uppercase(), isOverdue = days < 0,
                    deepLink = "substracker://sub/${URLEncoder.encode(sub.id, Charsets.UTF_8)}$query",
                    iconMode = icon.mode, iconValue = icon.value, iconColor = icon.color,
                )
            }
            return WidgetSnapshot(
                schemaVersion = 1, updatedAt = now.toString(), timezone = timezone,
                currencySymbol = "¥", monthlyRecurring = dashboard?.recurringExpense?.monthly ?: 0.0,
                monthlyPaid = dashboard?.monthlyExpense?.amount ?: 0.0,
                activeCount = dashboard?.activeSubscriptions?.active
                    ?: bootstrap.subscriptions.count { it.isActive && it.lifecycleState == "normal" },
                expiringSoonCount = expiring, upcomingItems = items,
                serverId = serverId, serverName = serverName, isPrivate = hideSensitiveDetails,
            )
        }
    }
}

fun formatDaysBadge(days: Int): String = when {
    days < 0 -> "逾期${-days}天"; days == 0 -> "今天"; days == 1 -> "明天"; else -> "${days}天"
}
