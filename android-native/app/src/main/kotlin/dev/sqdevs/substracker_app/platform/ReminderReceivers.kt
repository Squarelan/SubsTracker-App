package dev.sqdevs.substracker_app.platform

import android.Manifest
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import dev.sqdevs.substracker.data.db.ReminderLedgerEntity
import dev.sqdevs.substracker_app.MainActivity
import dev.sqdevs.substracker_app.NativeWidgetInstaller
import dev.sqdevs.substracker_app.NativeWidgetStore
import dev.sqdevs.substracker_app.R
import dev.sqdevs.substracker_app.SubsTrackerApplication
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

class ReminderAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val deepLink = intent.getStringExtra("deepLink") ?: "substracker://dashboard"
        val title = intent.getStringExtra("title") ?: "订阅提醒"
        val body = intent.getStringExtra("body") ?: "有一条订阅需要处理"
        val serverId = intent.getStringExtra("serverId")
        val subscriptionId = intent.getStringExtra("subscriptionId")
        val ruleId = intent.getStringExtra("ruleId")
        val ledgerKey = intent.getStringExtra("ledgerKey")
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
            Build.VERSION.SDK_INT >= 33) return
        val pending = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val app = context.applicationContext as? SubsTrackerApplication
                if (app != null) {
                    // Old occurrences must not fire after switching instances, logout, removal or
                    // subscription deletion: verify active instance and subscription presence.
                    if (!serverId.isNullOrBlank() && app.graph.profiles.activeServerId() != serverId) return@launch
                    val subId = subscriptionId
                    if (!subId.isNullOrBlank()) {
                        val cached = app.graph.http.cached(serverId ?: app.graph.profiles.activeServerId() ?: "")
                        if (cached != null && cached.subscriptions.none { it.id == subId }) return@launch
                    }
                }
                val existingLedger = if (app != null && !ledgerKey.isNullOrBlank()) app.graph.dao.reminderLedgerEntry(ledgerKey) else null
                if (existingLedger?.firedAt != null) return@launch // same occurrence already delivered
                AndroidSchedulerGateway.ensureChannel(context)
                val uri = runCatching { Uri.parse(deepLink) }.getOrNull() ?: Uri.parse("substracker://dashboard")
                val open = Intent(Intent.ACTION_VIEW, uri).apply {
                    setPackage(context.packageName)
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                }
                val pi = PendingIntent.getActivity(
                    context, (intent.getIntExtra("requestCode", 1000) + 20_000),
                    open, AndroidSchedulerGateway.pendingFlags(),
                )
                val notification = NotificationCompat.Builder(context, AndroidSchedulerGateway.CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_stat_substracker)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setAutoCancel(true)
                    .setContentIntent(pi)
                    .build()
                val delivered = runCatching {
                    NotificationManagerCompat.from(context).notify((subscriptionId.hashCode() xor serverId.hashCode()) and 0x7fffffff, notification)
                }.isSuccess
                // Only record the occurrence as fired after the system accepted the notification,
                // so a blocked/failed delivery can be retried instead of being silently swallowed.
                if (delivered && app != null && !ledgerKey.isNullOrBlank()) {
                    val now = System.currentTimeMillis()
                    app.graph.dao.putReminderLedger(ReminderLedgerEntity(
                        key = ledgerKey, serverId = serverId ?: existingLedger?.serverId ?: "",
                        subscriptionId = subscriptionId ?: existingLedger?.subscriptionId ?: "",
                        ruleId = ruleId ?: existingLedger?.ruleId ?: "legacy",
                        scheduledAt = existingLedger?.scheduledAt ?: now, requestedAt = existingLedger?.requestedAt ?: now,
                        firedAt = now, planVersion = existingLedger?.planVersion ?: 1,
                    ))
                }
            } finally { pending.finish() }
        }
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            // First post-upgrade frame must not expose a pre-upgrade widget snapshot.
            NativeWidgetStore.clear(context)
            NativeWidgetInstaller.updateAll(context)
        }
        val pending = goAsync()
        val app = context.applicationContext as? SubsTrackerApplication
        if (app == null) { pending.finish(); return }
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val status = app.graph.scheduler.reconcile()
                NativeWidgetInstaller.updateAll(context)
                val prefs = context.getSharedPreferences("native_reminder_plan", Context.MODE_PRIVATE)
                prefs.edit().putInt("last_plan_count", status.planned).putString("last_plan_time", status.lastRun).apply()
            } finally { pending.finish() }
        }
    }
}
