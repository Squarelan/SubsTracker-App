package dev.sqdevs.substracker_app

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.Locale

data class WidgetUpcomingItemData(
    val name: String,
    val daysRemaining: Int,
    val expiryDate: String,
    val amountText: String,
    val isOverdue: Boolean,
    val deepLink: String
)

data class WidgetSnapshotData(
    val timezone: String,
    val updatedAt: String,
    val currencySymbol: String,
    val monthlyRecurring: Double,
    val activeCount: Int,
    val expiringSoonCount: Int,
    val isPrivate: Boolean,
    val upcomingItems: List<WidgetUpcomingItemData>
) {
    fun formatMonthlyRecurring(): String =
        if (isPrivate) "***" else String.format(Locale.US, "%s%.0f", currencySymbol, monthlyRecurring)
}

object WidgetSnapshotHelper {
    private const val PREFERENCES = "HomeWidgetPreferences"
    private const val SNAPSHOT_KEY = "substracker_widget_snapshot"

    private fun computeDaysRemaining(expiryDate: String, timezone: String, fallback: Int): Int {
        if (expiryDate.length < 10) return fallback
        return try {
            val zone = try {
                ZoneId.of(timezone)
            } catch (_: Exception) {
                ZoneId.systemDefault()
            }
            val today = LocalDate.now(zone)
            val target = LocalDate.parse(expiryDate.substring(0, 10))
            ChronoUnit.DAYS.between(today, target).toInt()
        } catch (_: Exception) {
            fallback
        }
    }

    fun load(context: Context): WidgetSnapshotData? {
        val prefs = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
        val raw = prefs.getString(SNAPSHOT_KEY, null) ?: return null
        if (raw.isBlank()) return null
        return try {
            val json = JSONObject(raw)
            val timezone = json.optString("timezone", "Asia/Shanghai")
            val isPrivate = json.optBoolean("isPrivate", false)
            val arr = json.optJSONArray("upcomingItems")
            val items = mutableListOf<WidgetUpcomingItemData>()
            if (arr != null) {
                for (i in 0 until minOf(arr.length(), 5)) {
                    val obj = arr.optJSONObject(i) ?: continue
                    val expiryDate = obj.optString("expiryDate", "")
                    val fallbackDays = obj.optInt("daysRemaining", 0)
                    val dynamicDays = computeDaysRemaining(expiryDate, timezone, fallbackDays)
                    val rawName = obj.optString("name", "")
                    val rawAmount = obj.optString("amountText", "")
                    items.add(
                        WidgetUpcomingItemData(
                            name = if (isPrivate) "已锁定订阅" else rawName,
                            daysRemaining = dynamicDays,
                            expiryDate = expiryDate,
                            amountText = if (isPrivate && rawAmount.isNotEmpty()) "***" else rawAmount,
                            isOverdue = dynamicDays < 0,
                            deepLink = obj.optString("deepLink", "substracker://dashboard")
                        )
                    )
                }
            }
            WidgetSnapshotData(
                timezone = timezone,
                updatedAt = json.optString("updatedAt", ""),
                currencySymbol = json.optString("currencySymbol", "¥"),
                monthlyRecurring = json.optDouble("monthlyRecurring", 0.0),
                activeCount = json.optInt("activeCount", 0),
                expiringSoonCount = json.optInt("expiringSoonCount", 0),
                isPrivate = isPrivate,
                upcomingItems = items
            )
        } catch (_: Exception) {
            null
        }
    }

    fun formatDaysBadge(days: Int): String = when {
        days < 0 -> "逾期${-days}天"
        days == 0 -> "今天"
        days == 1 -> "明天"
        else -> "${days}天"
    }

    fun deepLinkIntent(context: Context, uriString: String, requestCode: Int): PendingIntent {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uriString)).apply {
            setPackage(context.packageName)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        return PendingIntent.getActivity(context, requestCode, intent, flags)
    }
}
