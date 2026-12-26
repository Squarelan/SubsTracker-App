package dev.sqdevs.substracker_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews

class SubsTrackerSmallWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val snapshot = WidgetSnapshotHelper.load(context)
        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_small)
            if (snapshot != null) {
                views.setTextViewText(R.id.widget_small_amount, snapshot.formatMonthlyRecurring())
                views.setTextViewText(
                    R.id.widget_small_counts,
                    "活跃 ${snapshot.activeCount} · 临期 ${snapshot.expiringSoonCount}"
                )
                val first = snapshot.upcomingItems.firstOrNull()
                if (first != null) {
                    val badge = WidgetSnapshotHelper.formatDaysBadge(first.daysRemaining)
                    views.setTextViewText(R.id.widget_small_next, "${first.name} · $badge")
                } else {
                    views.setTextViewText(R.id.widget_small_next, "暂无即将到期")
                }
            } else {
                views.setTextViewText(R.id.widget_small_amount, "¥0")
                views.setTextViewText(R.id.widget_small_counts, "打开 App 同步数据")
                views.setTextViewText(R.id.widget_small_next, "SubsTracker")
            }

            views.setOnClickPendingIntent(
                R.id.widget_small_root,
                WidgetSnapshotHelper.deepLinkIntent(
                    context,
                    "substracker://dashboard",
                    appWidgetId * 10 + 1
                )
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
