package dev.sqdevs.substracker_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import dev.sqdevs.substracker_app.platform.AppDeepLinks
import dev.sqdevs.substracker.domain.logic.WidgetSnapshot
import dev.sqdevs.substracker.domain.logic.formatDaysBadge

object NativeWidgetStore {
    private const val PREFS = "native_widget_snapshot_v1"
    private const val KEY = "snapshot_json"

    fun save(context: Context, snapshot: WidgetSnapshot) {
        val safe = if (snapshot.isPrivate) {
            snapshot.copy(
                serverId = null, serverName = null, currencySymbol = "¥",
                monthlyRecurring = 0.0, monthlyPaid = 0.0, activeCount = 0, expiringSoonCount = 0,
                upcomingItems = emptyList(), isPrivate = true,
            )
        } else snapshot
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, safe.toJsonString()).apply()
    }

    fun load(context: Context): WidgetSnapshot? =
        WidgetSnapshot.decode(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null))

    fun clear(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(KEY).apply()
    }

    fun deepLinkIntent(context: Context, uriString: String, requestCode: Int): PendingIntent {
        val activeUriString = AppDeepLinks.toActiveUri(uriString)
        val uri = runCatching { Uri.parse(activeUriString) }.getOrDefault(Uri.parse(AppDeepLinks.dashboardUri()))
        if (!uri.scheme.equals(AppDeepLinks.activeScheme, ignoreCase = true)) {
            return deepLinkIntent(context, AppDeepLinks.dashboardUri(), requestCode)
        }
        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            setPackage(context.packageName)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else PendingIntent.FLAG_UPDATE_CURRENT
        return PendingIntent.getActivity(context, requestCode, intent, flags)
    }
}

class SubsTrackerSmallWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val snapshot = NativeWidgetStore.load(context)
        for (appWidgetId in appWidgetIds) {
            appWidgetManager.updateAppWidget(appWidgetId, WidgetViews.small(context, snapshot, appWidgetId))
        }
    }
}

class SubsTrackerMediumWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        val snapshot = NativeWidgetStore.load(context)
        for (appWidgetId in appWidgetIds) {
            appWidgetManager.updateAppWidget(appWidgetId, WidgetViews.medium(context, snapshot, appWidgetId))
        }
    }
}

/** Pure RemoteViews builders, separated so instrumentation can inflate and assert privacy/tap targets. */
object WidgetViews {
    fun small(context: Context, snapshot: WidgetSnapshot?, appWidgetId: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_small)
        if (snapshot != null) {
            if (snapshot.isPrivate) {
                views.setTextViewText(R.id.widget_small_amount, "***")
                views.setTextViewText(R.id.widget_small_counts, "已锁定")
                views.setTextViewText(R.id.widget_small_next, "打开应用查看")
            } else {
                views.setTextViewText(R.id.widget_small_amount, snapshot.formatMonthlyRecurring())
                views.setTextViewText(R.id.widget_small_counts, "活跃 ${snapshot.activeCount} · 临期 ${snapshot.expiringSoonCount}")
                val first = snapshot.upcomingItems.firstOrNull()
                views.setTextViewText(
                    R.id.widget_small_next,
                    if (first != null) "${first.name} · ${formatDaysBadge(first.daysRemaining)}" else "暂无即将到期",
                )
            }
        } else {
            views.setTextViewText(R.id.widget_small_amount, "—")
            views.setTextViewText(R.id.widget_small_counts, "打开应用以同步")
            views.setTextViewText(R.id.widget_small_next, "SubsTracker")
        }
        views.setOnClickPendingIntent(
            R.id.widget_small_root,
            NativeWidgetStore.deepLinkIntent(context, "substracker://dashboard", appWidgetId * 10 + 1),
        )
        return views
    }

    fun medium(context: Context, snapshot: WidgetSnapshot?, appWidgetId: Int): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_medium)
        val rows = listOf(
            Triple(R.id.widget_row_1, R.id.widget_row_1_name, R.id.widget_row_1_badge),
            Triple(R.id.widget_row_2, R.id.widget_row_2_name, R.id.widget_row_2_badge),
            Triple(R.id.widget_row_3, R.id.widget_row_3_name, R.id.widget_row_3_badge),
        )
        if (snapshot != null) {
            if (snapshot.isPrivate) {
                views.setTextViewText(R.id.widget_medium_summary, "已锁定 · 打开应用查看")
                rows.forEach { (rowId, _, _) -> views.setViewVisibility(rowId, View.GONE) }
                views.setViewVisibility(R.id.widget_medium_empty, View.VISIBLE)
                views.setTextViewText(R.id.widget_medium_empty, "已锁定订阅")
            } else {
                views.setTextViewText(R.id.widget_medium_summary, "月均 ${snapshot.formatMonthlyRecurring()} · 临期 ${snapshot.expiringSoonCount}")
                rows.forEachIndexed { i, (rowId, nameId, badgeId) ->
                    val item = snapshot.upcomingItems.getOrNull(i)
                    if (item != null) {
                        views.setViewVisibility(rowId, View.VISIBLE)
                        views.setTextViewText(nameId, if (item.amountText.isNotEmpty()) "${item.name}  ${item.amountText}" else item.name)
                        views.setTextViewText(badgeId, formatDaysBadge(item.daysRemaining))
                        views.setOnClickPendingIntent(rowId, NativeWidgetStore.deepLinkIntent(context, item.deepLink, appWidgetId * 100 + i + 10))
                    } else {
                        views.setViewVisibility(rowId, View.GONE)
                    }
                }
                views.setViewVisibility(R.id.widget_medium_empty, if (snapshot.upcomingItems.isEmpty()) View.VISIBLE else View.GONE)
                if (snapshot.upcomingItems.isEmpty()) views.setTextViewText(R.id.widget_medium_empty, "暂无即将到期")
            }
        } else {
            views.setTextViewText(R.id.widget_medium_summary, "打开应用以同步")
            views.setViewVisibility(R.id.widget_medium_empty, View.VISIBLE)
            rows.forEach { (rowId, _, _) -> views.setViewVisibility(rowId, View.GONE) }
        }
        views.setOnClickPendingIntent(R.id.widget_medium_header, NativeWidgetStore.deepLinkIntent(context, "substracker://dashboard", appWidgetId * 100 + 1))
        return views
    }
}
