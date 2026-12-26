package dev.sqdevs.substracker_app

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import org.json.JSONObject
import java.util.Locale

data class WidgetUpcomingItemData(
    val name: String,
    val daysRemaining: Int,
    val amountText: String,
    val isOverdue: Boolean,
    val deepLink: String
)

data class WidgetSnapshotData(
    val currencySymbol: String,
    val monthlyRecurring: Double,
    val activeCount: Int,
    val expiringSoonCount: Int,
    val upcomingItems: List<WidgetUpcomingItemData>
) {
    fun formatMonthlyRecurring(): String =
        String.format(Locale.US, "%s%.0f", currencySymbol, monthlyRecurring)
}

object WidgetSnapshotHelper {
    private const val PREFERENCES = "HomeWidgetPreferences"
    private const val SNAPSHOT_KEY = "substracker_widget_snapshot"

    fun load(context: Context): WidgetSnapshotData? {
        val prefs = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
        val raw = prefs.getString(SNAPSHOT_KEY, null) ?: return null
        return try {
            val json = JSONObject(raw)
            val arr = json.optJSONArray("upcomingItems")
            val items = mutableListOf<WidgetUpcomingItemData>()
            if (arr != null) {
                for (i in 0 until minOf(arr.length(), 5)) {
                    val obj = arr.optJSONObject(i) ?: continue
                    items.add(
                        WidgetUpcomingItemData(
                            name = obj.optString("name", ""),
                            daysRemaining = obj.optInt("daysRemaining", 0),
                            amountText = obj.optString("amountText", ""),
                            isOverdue = obj.optBoolean("isOverdue", false),
                            deepLink = obj.optString("deepLink", "substracker://dashboard")
                        )
                    )
                }
            }
            WidgetSnapshotData(
                currencySymbol = json.optString("currencySymbol", "¥"),
                monthlyRecurring = json.optDouble("monthlyRecurring", 0.0),
                activeCount = json.optInt("activeCount", 0),
                expiringSoonCount = json.optInt("expiringSoonCount", 0),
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
