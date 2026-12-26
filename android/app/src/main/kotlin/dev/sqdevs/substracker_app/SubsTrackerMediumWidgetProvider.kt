package dev.sqdevs.substracker_app

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.view.View
import android.widget.RemoteViews

class SubsTrackerMediumWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val snapshot = WidgetSnapshotHelper.load(context)
        val rowIds = listOf(
            Triple(R.id.widget_row_1, R.id.widget_row_1_name, R.id.widget_row_1_badge),
            Triple(R.id.widget_row_2, R.id.widget_row_2_name, R.id.widget_row_2_badge),
            Triple(R.id.widget_row_3, R.id.widget_row_3_name, R.id.widget_row_3_badge)
        )

        for (appWidgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_medium)
            if (snapshot != null) {
                views.setTextViewText(
                    R.id.widget_medium_summary,
                    "月均 ${snapshot.formatMonthlyRecurring()} · 临期 ${snapshot.expiringSoonCount}"
                )
                for (i in rowIds.indices) {
                    val (rowId, nameId, badgeId) = rowIds[i]
                    val item = snapshot.upcomingItems.getOrNull(i)
                    if (item != null) {
                        views.setViewVisibility(rowId, View.VISIBLE)
                        val label = if (item.amountText.isNotEmpty()) {
                            "${item.name}  ${item.amountText}"
                        } else {
                            item.name
                        }
                        views.setTextViewText(nameId, label)
                        views.setTextViewText(
                            badgeId,
                            WidgetSnapshotHelper.formatDaysBadge(item.daysRemaining)
                        )
                        views.setOnClickPendingIntent(
                            rowId,
                            WidgetSnapshotHelper.deepLinkIntent(
                                context,
                                item.deepLink,
                                appWidgetId * 100 + i + 10
                            )
                        )
                    } else {
                        views.setViewVisibility(rowId, View.GONE)
                    }
                }
                if (snapshot.upcomingItems.isEmpty()) {
                    views.setViewVisibility(R.id.widget_medium_empty, View.VISIBLE)
                } else {
                    views.setViewVisibility(R.id.widget_medium_empty, View.GONE)
                }
            } else {
                views.setTextViewText(R.id.widget_medium_summary, "打开 App 同步订阅数据")
                views.setViewVisibility(R.id.widget_medium_empty, View.VISIBLE)
                for ((rowId, _, _) in rowIds) {
                    views.setViewVisibility(rowId, View.GONE)
                }
            }

            views.setOnClickPendingIntent(
                R.id.widget_medium_header,
                WidgetSnapshotHelper.deepLinkIntent(
                    context,
                    "substracker://dashboard",
                    appWidgetId * 100 + 1
                )
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
