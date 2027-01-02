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
import androidx.room.withTransaction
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
        val deepLink = intent.getStringExtra("deepLink") ?: AppDeepLinks.dashboardUri()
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
                val app = context.applicationContext as? SubsTrackerApplication ?: return@launch
                // Re-validate the whole occurrence before claiming: active instance, live session,
                // cached subscription still active, effective rule still enabled, and current plan.
                val effectiveServer = serverId ?: app.graph.profiles.activeServerId()
                if (effectiveServer.isNullOrBlank() || app.graph.profiles.activeServerId() != effectiveServer) return@launch
                if (app.graph.sessions.readSession(effectiveServer) == null) return@launch
                val cached = app.graph.http.cached(effectiveServer) ?: return@launch
                val sub = subscriptionId?.let { id -> cached.subscriptions.firstOrNull { it.id == id } } ?: return@launch
                if (!sub.isActive || sub.lifecycleState != "normal") return@launch
                val effectiveRuleId = ruleId ?: "legacy"
                val validRule = when {
                    sub.reminderRules.isNotEmpty() ->
                        sub.reminderRules.any { it.id == effectiveRuleId && it.isEnabled && it.acknowledgedAt.isNullOrBlank() }
                    effectiveRuleId == "legacy" || effectiveRuleId == "default" -> true
                    else -> false
                }
                if (!validRule) return@launch
                val planGeneration = intent.getStringExtra("planGeneration")
                val currentGeneration = context.getSharedPreferences("native_reminder_plan", Context.MODE_PRIVATE)
                    .getString("plan_generation", null)
                if (planGeneration.isNullOrBlank() || currentGeneration.isNullOrBlank() || planGeneration != currentGeneration) return@launch
                if (ledgerKey.isNullOrBlank()) return@launch
                val dao = app.graph.dao
                val db = app.graph.database
                val now = System.currentTimeMillis()
                val scheduledAt = intent.getLongExtra("scheduledAtMillis", now)
                val claimed = db.withTransaction {
                    val existing = dao.reminderLedgerEntry(ledgerKey)
                    if (existing?.firedAt != null && existing.firedAt!! > 0L) {
                        false
                    } else {
                        if (existing == null) {
                            dao.putReminderLedger(ReminderLedgerEntity(
                                key = ledgerKey, serverId = effectiveServer, subscriptionId = sub.id,
                                ruleId = effectiveRuleId, scheduledAt = scheduledAt,
                                requestedAt = now, firedAt = null, planVersion = 1,
                            ))
                        }
                        dao.claimReminderLedger(ledgerKey, now, now - 60_000L) == 1
                    }
                }
                if (!claimed) return@launch // duplicate/concurrent delivery or already delivered
                AndroidSchedulerGateway.ensureChannel(context)
                val uri = runCatching { Uri.parse(AppDeepLinks.toActiveUri(deepLink)) }.getOrNull()
                    ?: Uri.parse(AppDeepLinks.dashboardUri())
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
                    NotificationManagerCompat.from(context).notify((subscriptionId.hashCode() xor effectiveServer.hashCode()) and 0x7fffffff, notification)
                }.isSuccess
                if (delivered) {
                    val deliveredAt = System.currentTimeMillis()
                    db.withTransaction {
                        dao.completeReminderLedger(ledgerKey, deliveredAt)
                        val intervalStateKey = intent.getStringExtra("intervalStateKey")
                        if (!intervalStateKey.isNullOrBlank()) {
                            // Separate "last sent occurrence" state for interval throttling; never
                            // shares the per-occurrence dedupe key.
                            if (dao.reminderLedgerEntry(intervalStateKey) == null) {
                                dao.putReminderLedger(ReminderLedgerEntity(
                                    key = intervalStateKey, serverId = effectiveServer, subscriptionId = sub.id,
                                    ruleId = effectiveRuleId, scheduledAt = scheduledAt,
                                    requestedAt = now, firedAt = scheduledAt, planVersion = 1,
                                ))
                            } else {
                                dao.bumpReminderInterval(intervalStateKey, scheduledAt)
                            }
                        }
                    }
                } else {
                    // Failed delivery stays retryable: release the claim.
                    dao.releaseReminderLedger(ledgerKey)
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
