package dev.sqdevs.substracker.domain.model

import dev.sqdevs.substracker.domain.logic.SubscriptionMode

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive

@Serializable
data class AuthSession(
    val token: String = "",
    val expiresAt: String? = null,
    val expiresInSeconds: Int = 2_592_000,
)

@Serializable
data class ServerProfile(
    val id: String = "",
    val name: String = "",
    val baseUrl: String = "",
    val username: String = "",
    val lastSyncedAt: String? = null,
) {
    companion object {
        fun normalizeBaseUrl(raw: String): String {
            var trimmed = raw.trim()
            if (trimmed.isEmpty()) return ""
            if (!trimmed.startsWith("http://") && !trimmed.startsWith("https://")) {
                trimmed = "https://$trimmed"
            }
            return trimmed.trimEnd('/')
        }
    }
}

@Serializable
data class PaymentRecord(
    val id: String = "",
    val date: String = "",
    val amount: Double = 0.0,
    val currency: String = "CNY",
    val type: String = "manual",
    val note: String = "",
    val periodStart: String? = null,
    val periodEnd: String? = null,
)

@Serializable
data class ReminderRule(
    val id: String = "",
    val type: String = "before_expiry",
    val value: Int = 0,
    val unit: String = "days",
    val matchMode: String? = null,
    val repeatInWindow: String? = null,
    val repeatInterval: Int? = null,
    val repeatUntil: String = "renewed",
    val isEnabled: Boolean = true,
    val createdAt: String? = null,
    val acknowledgedAt: String? = null,
)

@Serializable
data class ReminderRuleTemplate(
    val id: String = "",
    val name: String = "",
    val rules: List<ReminderRule> = emptyList(),
)

@Serializable
data class SubscriptionIconPreference(
    val v: Int = 1,
    val mode: String = "auto",
    val value: String? = null,
    val color: String? = null,
) {
    val isAutoDefault: Boolean get() = mode == "auto" && value == null && color == null
}

@Serializable
data class SubscriptionIconState(
    val revision: Int = 0,
    val icon: SubscriptionIconPreference = SubscriptionIconPreference(),
    val updatedAt: String? = null,
    val updatedBy: String? = null,
)

@Serializable
data class Subscription(
    val id: String = "",
    val name: String = "",
    val subscriptionMode: String = "cycle",
    val customType: String = "",
    val category: String = "",
    val startDate: String? = null,
    val expiryDate: String? = null,
    val expiryDay: String? = null,
    val periodValue: Int? = 1,
    val periodUnit: String? = "month",
    val endOfMonth: Boolean = false,
    val notes: String = "",
    val amount: Double? = null,
    val currency: String = "CNY",
    val lastPaymentDate: String? = null,
    val paymentHistory: List<PaymentRecord> = emptyList(),
    val isActive: Boolean = true,
    val autoRenew: Boolean = true,
    val useLunar: Boolean = false,
    val expiryAction: String? = null,
    val retentionDays: Int? = null,
    val lifecycleState: String = "normal",
    val revision: Int = 0,
    val processedAt: String? = null,
    val purgeAt: String? = null,
    val reminderRules: List<ReminderRule> = emptyList(),
    val reminderRulesSummary: String? = null,
    val reminderUnit: String? = null,
    val reminderValue: Int? = null,
    val iconState: SubscriptionIconState? = null,
) {
    val mode: SubscriptionMode get() = SubscriptionMode.parse(subscriptionMode)
    val isUnknownMode: Boolean get() = mode == SubscriptionMode.UNKNOWN
    val isOnce: Boolean get() = mode == SubscriptionMode.ONCE
    val isLifetime: Boolean get() = mode == SubscriptionMode.LIFETIME
    val isRecurring: Boolean
        get() = lifecycleState == "normal" && (mode == SubscriptionMode.CYCLE || mode == SubscriptionMode.RESET)
    val canRenew: Boolean get() = isRecurring
    val canScheduleExpiry: Boolean
        get() = lifecycleState == "normal" && isActive && !isLifetime && !isUnknownMode &&
            (expiryDay?.takeIf { it.isNotBlank() } ?: expiryDate?.takeIf { it.isNotBlank() }) != null
    val canRestore: Boolean get() = lifecycleState == "archived" || lifecycleState == "trashed"
    val expiryLabel: String
        get() = when {
            isLifetime -> "永久有效"
            isUnknownMode -> "暂不支持"
            !expiryDay.isNullOrBlank() -> expiryDay!!
            !expiryDate.isNullOrBlank() -> expiryDate.substringBefore('T')
            else -> "日期待确认"
        }
    val periodLabel: String
        get() = when {
            isLifetime -> "永久"
            isOnce -> "一次性"
            isUnknownMode -> "暂不支持"
            else -> {
                val unitText = when (periodUnit) {
                    "day" -> "天"
                    "year" -> "年"
                    else -> "个月"
                }
                when {
                    periodValue == 1 && periodUnit == "month" -> "每月"
                    periodValue == 3 && periodUnit == "month" -> "每季"
                    periodValue == 6 && periodUnit == "month" -> "每半年"
                    periodValue == 1 && periodUnit == "year" -> "每年"
                    else -> "每 ${periodValue ?: 1} $unitText"
                }
            }
        }
    val effectiveExpiryRaw: String? get() = if (isLifetime) null else (expiryDay?.takeIf { it.isNotBlank() } ?: expiryDate)
    val displayCurrency: String get() = currency.uppercase()
    val priceState: PriceState
        get() = when {
            amount == null -> PriceState.UNPRICED
            amount == 0.0 -> PriceState.ZERO
            else -> PriceState.PRICED
        }
}

enum class PriceState { UNPRICED, ZERO, PRICED }

@Serializable
data class SubscriptionHistoryPage(
    val state: String = "trashed",
    val items: List<Subscription> = emptyList(),
    val nextCursor: String? = null,
    val serverNow: String? = null,
    val retentionDays: Int = 7,
    val timezone: String = "Asia/Shanghai",
)

data class SubscriptionModesCapability(
    val version: Int = 1,
    val modes: List<String> = listOf("cycle", "reset", "once", "lifetime"),
    val actions: List<String> = listOf("delete", "archive", "keep"),
    val retentionDays: Int = 7,
    val automationReady: Boolean = false,
    val serverNow: String? = null,
    val timezone: String? = null,
) {
    val supportsOnce: Boolean get() = modes.contains("once")
    val supportsLifetime: Boolean get() = modes.contains("lifetime")
}

@Serializable
data class BootstrapData(
    val version: String = "",
    val serverTime: String = "",
    val timezone: String = "Asia/Shanghai",
    val config: JsonObject = JsonObject(emptyMap()),
    val categories: List<String> = emptyList(),
    val subscriptions: List<Subscription> = emptyList(),
    val capabilities: JsonObject = JsonObject(emptyMap()),
    val upgradeNotice: String? = null,
) {
    val safeConfig: SafeConfig get() = SafeConfig(config)
    val supportsSubscriptionIcons: Boolean
        get() {
            val value = capabilities["subscriptionIcons"] ?: return false
            val p = value as? JsonPrimitive ?: return false
            return p.booleanOrNull ?: true
        }
    val subscriptionModesCapability: SubscriptionModesCapability?
        get() {
            val obj = capabilities["subscriptionModes"] as? JsonObject ?: return null
            val version = obj["version"]?.jsonPrimitive?.intOrNull ?: return null
            if (version < 1) return null
            fun stringList(key: String, fallback: List<String>): List<String> =
                (obj[key] as? kotlinx.serialization.json.JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull } ?: fallback
            return SubscriptionModesCapability(
                version = version,
                modes = stringList("modes", listOf("cycle", "reset", "once", "lifetime")),
                actions = stringList("actions", listOf("delete", "archive", "keep")),
                retentionDays = obj["retentionDays"]?.jsonPrimitive?.intOrNull ?: 7,
                automationReady = obj["automationReady"]?.jsonPrimitive?.booleanOrNull == true,
                serverNow = obj["serverNow"]?.jsonPrimitive?.contentOrNull,
                timezone = obj["timezone"]?.jsonPrimitive?.contentOrNull,
            )
        }
}

data class SafeConfig(val raw: JsonObject) {
    private fun str(key: String, default: String = ""): String =
        raw[key]?.jsonPrimitive?.contentOrNull ?: default
    private fun bool(key: String, default: Boolean = false): Boolean =
        raw[key]?.jsonPrimitive?.booleanOrNull ?: default
    private fun int(key: String, default: Int = 0): Int =
        raw[key]?.jsonPrimitive?.intOrNull ?: default
    val adminUsername: String get() = str("ADMIN_USERNAME", "admin")
    val timezone: String get() = str("TIMEZONE", "Asia/Shanghai")
    val themeMode: String get() = str("THEME_MODE", "system")
    val showLunar: Boolean get() = bool("SHOW_LUNAR")
    val notifyEveryAllowedHour: Boolean get() = bool("NOTIFY_EVERY_ALLOWED_HOUR")
    val mcpEnabled: Boolean get() = bool("MCP_ENABLED", true)
    val mcpEnvTokenConfigured: Boolean get() = bool("MCP_ENV_TOKEN_CONFIGURED")
    val barkDeeplinkEnabled: Boolean get() = bool("BARK_DEEPLINK_ENABLED") || str("BARK_DEEPLINK_ENABLED") == "true"
    val debugLogs: Boolean get() = bool("DEBUG_LOGS")
    val isDefaultPassword: Boolean get() = bool("IS_DEFAULT_PASSWORD")
    val paymentHistoryLimit: Int get() = int("PAYMENT_HISTORY_LIMIT", 100)
    val notificationHours: List<String>
        get() = (raw["NOTIFICATION_HOURS"] as? kotlinx.serialization.json.JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull } ?: emptyList()
    val enabledNotifiers: List<String>
        get() = (raw["ENABLED_NOTIFIERS"] as? kotlinx.serialization.json.JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull } ?: emptyList()
    val reminderRuleTemplates: List<ReminderRuleTemplate>
        get() {
            val container = (raw["config"] as? JsonObject) ?: raw
            val arr = container["REMINDER_RULE_TEMPLATES"] as? kotlinx.serialization.json.JsonArray ?: return emptyList()
            return arr.mapNotNull { item ->
                val obj = item as? JsonObject ?: return@mapNotNull null
                val name = obj["name"]?.jsonPrimitive?.contentOrNull?.trim().orEmpty()
                if (name.isEmpty()) return@mapNotNull null
                val rulesArr = obj["rules"] as? kotlinx.serialization.json.JsonArray ?: return@mapNotNull null
                val parsedRules = rulesArr.mapNotNull { rEl ->
                    val ro = rEl as? JsonObject ?: return@mapNotNull null
                    val type = ro["type"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                    ReminderRule(
                        id = ro["id"]?.jsonPrimitive?.contentOrNull ?: "",
                        type = type,
                        value = ro["value"]?.jsonPrimitive?.intOrNull ?: 0,
                        unit = ro["unit"]?.jsonPrimitive?.contentOrNull ?: "days",
                        matchMode = ro["matchMode"]?.jsonPrimitive?.contentOrNull,
                        repeatInWindow = ro["repeatInWindow"]?.jsonPrimitive?.contentOrNull,
                        repeatInterval = ro["repeatInterval"]?.jsonPrimitive?.intOrNull,
                        repeatUntil = ro["repeatUntil"]?.jsonPrimitive?.contentOrNull ?: "renewed",
                        isEnabled = ro["isEnabled"]?.jsonPrimitive?.booleanOrNull ?: true,
                        createdAt = ro["createdAt"]?.jsonPrimitive?.contentOrNull,
                        acknowledgedAt = ro["acknowledgedAt"]?.jsonPrimitive?.contentOrNull,
                    )
                }
                ReminderRuleTemplate(
                    id = obj["id"]?.jsonPrimitive?.contentOrNull ?: "",
                    name = name,
                    rules = parsedRules,
                )
            }
        }
    fun isSecretConfigured(fieldKey: String): Boolean = bool("${fieldKey}_CONFIGURED")
}

@Serializable
data class MonthlyExpense(val amount: Double = 0.0, val trend: Double = 0.0, val trendDirection: String = "flat")

@Serializable
data class YearlyExpense(val amount: Double = 0.0, val monthlyAverage: Double = 0.0)

@Serializable
data class RecurringExpense(val monthly: Double = 0.0, val yearly: Double = 0.0, val pricedCount: Int = 0)

@Serializable
data class ExchangeRatesMeta(val source: String = "", val provider: String? = null, val date: String? = null, val updatedAt: Long? = null)

@Serializable
data class ActiveSubscriptionsSummary(val active: Int = 0, val total: Int = 0, val expiringSoon: Int = 0)

@Serializable
data class ExpenseSlice(val label: String = "未分类", val amount: Double = 0.0, val percentage: Int = 0)

@Serializable
data class DashboardStats(
    val monthlyExpense: MonthlyExpense = MonthlyExpense(),
    val yearlyExpense: YearlyExpense = YearlyExpense(),
    val recurringExpense: RecurringExpense = RecurringExpense(),
    val exchangeRatesMeta: ExchangeRatesMeta = ExchangeRatesMeta(),
    val activeSubscriptions: ActiveSubscriptionsSummary = ActiveSubscriptionsSummary(),
    val recentPayments: List<JsonObject> = emptyList(),
    val upcomingRenewals: List<JsonObject> = emptyList(),
    val expenseByType: List<ExpenseSlice> = emptyList(),
    val expenseByCategory: List<ExpenseSlice> = emptyList(),
    val schedulerStatus: JsonObject? = null,
    val schedulerStatusHistory: List<JsonObject> = emptyList(),
    val timezone: String = "Asia/Shanghai",
    val asOf: String? = null,
)

@Serializable
data class NotifyLogEntry(
    val key: String = "",
    val timestamp: String = "",
    val subId: String = "",
    val ruleId: String? = null,
    val channel: String = "",
    val status: String = "failed",
    val title: String? = null,
    val content: String? = null,
    val error: String? = null,
)

@Serializable
data class NotifyLogsPage(
    val logs: List<NotifyLogEntry> = emptyList(),
    val cursor: String? = null,
    val hasMore: Boolean = false,
    val truncated: Boolean = false,
)

@Serializable
data class SchedulerLogEntry(
    val key: String = "",
    val startedAt: String = "",
    val finishedAt: String = "",
    val timezone: String = "UTC",
    val currentHour: String = "",
    val configuredHours: List<String> = emptyList(),
    val inWindow: Boolean = false,
    val checkedCount: Int = 0,
    val matchedCount: Int = 0,
    val dedupedCount: Int = 0,
    val sentCount: Int = 0,
    val autoRenewedCount: Int = 0,
    val status: String = "ok",
    val attempted: Int? = null,
    val successCount: Int? = null,
    val failedCount: Int? = null,
    val reason: String? = null,
    val extra: JsonObject? = null,
)

@Serializable
data class IconRestoreStats(val applied: Int = 0, val skipped: Int = 0, val conflicts: Int = 0, val failed: Int = 0)

@Serializable
data class RestoreResult(
    val message: String = "恢复完成",
    val subscriptions: Int = 0,
    val reminderRules: Int = 0,
    val categories: Int = 0,
    val configRestored: Boolean = false,
    val secretsApplied: Boolean = false,
    val icons: IconRestoreStats? = null,
)

data class ReleaseAsset(val name: String = "", val downloadUrl: String = "", val sizeBytes: Long = 0)
data class AppUpdateInfo(
    val currentVersion: String = "",
    val latestVersion: String = "",
    val hasUpdate: Boolean = false,
    val releaseTitle: String = "",
    val releaseNotes: String = "",
    val releaseUrl: String = "",
    val assets: List<ReleaseAsset> = emptyList(),
)

data class UpdateUiState(
    val checking: Boolean = false,
    val info: AppUpdateInfo? = null,
    val error: String? = null,
    val ignoredVersion: String? = null,
    val lastCheckedAt: Long? = null,
    val downloading: Boolean = false,
    val progress: Float = 0f,
    val downloadedPath: String? = null,
    val verifyError: String? = null,
)

data class IconConflictException(val messageText: String, val serverState: SubscriptionIconState? = null) : Exception(messageText)

data class NotificationLogsQuery(
    val subId: String? = null,
    val channel: String? = null,
    val status: String? = null,
    val limit: Int = 50,
    val cursor: String? = null,
)
