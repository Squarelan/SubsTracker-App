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
import dev.sqdevs.substracker_app.MainActivity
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
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
            Build.VERSION.SDK_INT >= 33) return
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
        runCatching {
            NotificationManagerCompat.from(context).notify((subscriptionId.hashCode() xor serverId.hashCode()) and 0x7fffffff, notification)
        }
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val app = context.applicationContext as? SubsTrackerApplication
        if (app == null) { pending.finish(); return }
        CoroutineScope(Dispatchers.IO).launch {
            try {
                val status = app.graph.scheduler.reconcile()
                val prefs = context.getSharedPreferences("native_reminder_plan", Context.MODE_PRIVATE)
                prefs.edit().putInt("last_plan_count", status.planned).putString("last_plan_time", status.lastRun).apply()
            } finally { pending.finish() }
        }
    }
}
