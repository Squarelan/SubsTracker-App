package dev.sqdevs.substracker_app.platform

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings as AndroidSettings
import androidx.activity.result.ActivityResultLauncher
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.db.ReminderLedgerEntity
import dev.sqdevs.substracker.domain.logic.ScheduledLocalReminder
import dev.sqdevs.substracker.domain.logic.buildLocalReminderPlan
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.BiometricGateway
import dev.sqdevs.substracker.domain.port.PermissionState
import dev.sqdevs.substracker.domain.port.SchedulerGateway
import dev.sqdevs.substracker.domain.port.SchedulerStatus
import dev.sqdevs.substracker.data.store.DataStoreSettingsStore
import dev.sqdevs.substracker.domain.port.UpdateDownloadGateway
import dev.sqdevs.substracker_app.MainActivity
import dev.sqdevs.substracker_app.R
import dev.sqdevs.substracker_app.SubsTrackerApplication
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.time.Instant

class AndroidBiometricGateway(private val app: Context) : BiometricGateway {
    var activity: FragmentActivity? = null

    override fun canAuthenticate(): Boolean {
        val manager = BiometricManager.from(app)
        val authenticators = BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
        return manager.canAuthenticate(authenticators) == BiometricManager.BIOMETRIC_SUCCESS
    }

    override fun authenticate(title: String, subtitle: String, onResult: (Boolean, String?) -> Unit) {
        val host = activity
        if (host == null) { onResult(false, "当前无法显示系统验证"); return }
        if (!canAuthenticate()) { onResult(false, "设备未配置可用的生物识别或锁屏凭据"); return }
        val executor = ContextCompat.getMainExecutor(host)
        val prompt = BiometricPrompt(host, executor, object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                onResult(false, errString.toString())
            }
            override fun onAuthenticationFailed() { }
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                onResult(true, null)
            }
        })
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle(subtitle)
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            .setConfirmationRequired(false)
            .build()
        prompt.authenticate(info)
    }
}

class AndroidSchedulerGateway(private val context: Context) : SchedulerGateway {
    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }
    private val prefs = context.getSharedPreferences("native_reminder_plan", Context.MODE_PRIVATE)

    private fun cancelPreviousAlarms() {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val previous = prefs.getStringSet("alarm_entries", emptySet())?.toSet() ?: emptySet()
        previous.forEach { entry ->
            val parts = entry.split('|', limit = 3)
            val code = parts.getOrNull(0)?.toIntOrNull() ?: return@forEach
            val intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
                parts.getOrNull(1)?.let { setAction(it) }
                parts.getOrNull(2)?.let { setData(Uri.parse(it)) }
            }
            val pi = PendingIntent.getBroadcast(context, code, intent, pendingFlags())
            alarmManager?.cancel(pi)
            pi.cancel()
        }
        prefs.edit().putStringSet("alarm_entries", emptySet()).remove("plan_generation").putLong("last_run", System.currentTimeMillis()).apply()
    }

    override suspend fun clearPlan() {
        cancelPreviousAlarms()
    }

    override suspend fun requestPermissionsState(): PermissionState {
        val notifications = NotificationManagerCompat.from(context).areNotificationsEnabled()
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val exact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) alarms?.canScheduleExactAlarms() ?: false else true
        val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val battery = power?.isIgnoringBatteryOptimizations(context.packageName) ?: true
        return PermissionState(notifications, exact, battery)
    }

    override fun openNotificationSettings() {
        val intent = Intent(AndroidSettings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(AndroidSettings.EXTRA_APP_PACKAGE, context.packageName)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }

    override fun openExactAlarmSettings() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val intent = Intent(AndroidSettings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:${context.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { context.startActivity(intent) }
        }
    }

    override fun openBatterySettings() {
        val intent = Intent(AndroidSettings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }

    override fun sendTestNotification() {
        ensureChannel(context)
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
            Build.VERSION.SDK_INT >= 33) return
        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_substracker)
            .setContentTitle("SubsTracker 测试通知")
            .setContentText("本地通知通道正常")
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .build()
        runCatching { NotificationManagerCompat.from(context).notify(9001, notification) }
    }

    override suspend fun reconcile(): SchedulerStatus {
        ensureChannel(context)
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        val app = context.applicationContext as? SubsTrackerApplication ?: return SchedulerStatus()
        val graph = app.graph
        val activeId = graph.profiles.activeServerId()
        if (activeId == null) {
            cancelPreviousAlarms(); return SchedulerStatus(lastRun = Instant.now().toString())
        }
        val cached = graph.dao.cache(activeId, "bootstrap")?.json
        if (cached == null) {
            cancelPreviousAlarms(); return SchedulerStatus(lastRun = Instant.now().toString())
        }
        val bootstrapData = runCatching { json.decodeFromString(BootstrapData.serializer(), cached) }.getOrNull()
        if (bootstrapData == null) {
            cancelPreviousAlarms(); return SchedulerStatus(lastRun = Instant.now().toString())
        }
        fun cancelPrevious() { cancelPreviousAlarms() }
        // Migrated legacy preference can disable local scheduling without affecting server push.
        if (!DataStoreSettingsStore(context).loadBoolean("subs_local_notifications_enabled", true)) {
            cancelPrevious()
            return SchedulerStatus(planned = 0, scheduled = 0, failed = 0, lastRun = Instant.now().toString())
        }
        val now = Instant.now()
        val ledger = graph.dao.reminderLedger(activeId)
        val consumedOnceKeys = ledger.asSequence()
            .filter { it.key.startsWith("once:") && (it.firedAt ?: 0L) > 0L }
            .map { it.key.removePrefix("once:") }.toSet()
        val lastEmittedByIntervalKey = ledger.asSequence()
            .filter { it.key.startsWith("interval:") && (it.firedAt ?: 0L) > 0L }
            .associate { it.key.removePrefix("interval:") to Instant.ofEpochMilli(it.firedAt!!) }
        val plan = buildLocalReminderPlan(
            subscriptions = bootstrapData.subscriptions,
            notificationHours = bootstrapData.safeConfig.notificationHours,
            timezone = bootstrapData.timezone,
            now = now,
            maxSlots = 120,
            notifyEveryAllowedHour = bootstrapData.safeConfig.notifyEveryAllowedHour,
            serverId = activeId,
            consumedOnceKeys = consumedOnceKeys,
            lastEmittedByIntervalKey = lastEmittedByIntervalKey,
        )
        cancelPrevious()
        val planGeneration = java.util.UUID.randomUUID().toString()
        prefs.edit().putString("plan_generation", planGeneration).apply()
        var scheduled = 0
        val failed = mutableListOf<Int>()
        val newEntries = mutableSetOf<String>()
        val maxCode = 2000
        plan.forEachIndexed { index, reminder ->
            val code = 1000 + (index % maxCode)
            // Per-occurrence dedupe key: interval rules must never share one ledger key across
            // 09:00/11:00/13:00 occurrences, otherwise the first delivery swallows the rest.
            val ledgerKey = reminder.onceKey?.let { "once:$it" }
                ?: reminder.occurrenceKey?.let { "occ:$it" }
                ?: reminder.intervalKey?.let { "interval:$it|${reminder.scheduledAt.epochSecond}" }
                ?: "sched:${reminder.serverId ?: ""}|${reminder.subscriptionId}|${reminder.scheduledAt.epochSecond}"
            val intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
                action = "${context.packageName}.REMINDER.${reminder.serverId ?: ""}.${reminder.subscriptionId}.${reminder.ruleId ?: "legacy"}.${reminder.scheduledAt.epochSecond}"
                data = Uri.parse(AppDeepLinks.toActiveUri("substracker://reminder/${Uri.encode(reminder.subscriptionId)}/${reminder.scheduledAt.epochSecond}"))
                putExtra("title", reminder.title)
                putExtra("body", reminder.body)
                putExtra("deepLink", AppDeepLinks.toActiveUri(reminder.deepLink))
                putExtra("serverId", reminder.serverId)
                putExtra("subscriptionId", reminder.subscriptionId)
                putExtra("ruleId", reminder.ruleId)
                putExtra("ledgerKey", ledgerKey)
                putExtra("planGeneration", planGeneration)
                putExtra("scheduledAtMillis", reminder.scheduledAt.toEpochMilli())
                reminder.intervalKey?.let { putExtra("intervalStateKey", "interval:$it") }
                putExtra("requestCode", code)
            }
            val pi = PendingIntent.getBroadcast(context, code, intent, pendingFlags())
            val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) alarmManager?.canScheduleExactAlarms() == true else true
            val ok = runCatching {
                if (canExact) alarmManager?.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, reminder.scheduledAt.toEpochMilli(), pi)
                else alarmManager?.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, reminder.scheduledAt.toEpochMilli(), pi)
            }.isSuccess
            if (ok) {
                scheduled++; newEntries += "$code|${intent.action}|${intent.data}"
                val existing = graph.dao.reminderLedgerEntry(ledgerKey)
                if (existing == null) {
                    graph.dao.putReminderLedger(ReminderLedgerEntity(
                        key = ledgerKey, serverId = activeId, subscriptionId = reminder.subscriptionId,
                        ruleId = reminder.ruleId ?: "legacy", scheduledAt = reminder.scheduledAt.toEpochMilli(),
                        requestedAt = now.toEpochMilli(), firedAt = null, planVersion = 1,
                    ))
                }
            } else failed += index
        }
        prefs.edit().putStringSet("alarm_entries", newEntries).putLong("last_run", System.currentTimeMillis()).apply()
        return SchedulerStatus(planned = plan.size, scheduled = scheduled, failed = failed.size, lastRun = Instant.now().toString())
    }

    companion object {
        const val CHANNEL_ID = "substracker_reminders"
        fun pendingFlags(): Int =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            else PendingIntent.FLAG_UPDATE_CURRENT

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            val channel = NotificationChannel(CHANNEL_ID, "订阅提醒", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "服务端推送、本地计划与测试通知"
            }
            manager.createNotificationChannel(channel)
        }
    }
}

class AndroidUpdateDownloadGateway(private val context: Context) : UpdateDownloadGateway {
    override suspend fun fetchText(url: String): ApiResult<String> {
        if (!url.startsWith("https://")) return ApiResult.Invalid(message = "仅允许 HTTPS 地址")
        return kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            runCatching {
                val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 15000; readTimeout = 20000; instanceFollowRedirects = false
                }
                if (conn.responseCode !in 200..299) return@withContext ApiResult.Failure("下载校验文件失败 (HTTP ${conn.responseCode})", conn.responseCode)
                ApiResult.Success(conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText().take(2_000_000) })
            }.getOrElse { ApiResult.Offline }
        }
    }

    override suspend fun downloadAndVerify(assetName: String, url: String, expectedSha256: String): ApiResult<String> {
        if (!url.startsWith("https://")) return ApiResult.Invalid(message = "仅允许 HTTPS 下载")
        val dir = File(context.cacheDir, "updates").apply { mkdirs() }
        val target = File(dir, assetName.replace(Regex("[^A-Za-z0-9._-]"), "_").ifEmpty { "update.apk" })
        val part = File(target.absolutePath + ".part")
        return runCatching {
            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15000; readTimeout = 30000; instanceFollowRedirects = false
            }
            if (conn.responseCode !in 200..299) return ApiResult.Failure("下载失败 (HTTP ${conn.responseCode})", conn.responseCode)
            val digest = MessageDigest.getInstance("SHA-256")
            conn.inputStream.use { input ->
                part.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val n = input.read(buffer); if (n < 0) break
                        total += n
                        if (total > 300L * 1024 * 1024) return ApiResult.Failure("安装包超过 300MB 限制")
                        output.write(buffer, 0, n); digest.update(buffer, 0, n)
                    }
                }
            }
            val actual = digest.digest().joinToString("") { "%02x".format(it) }
            if (!actual.equals(expectedSha256, true)) { part.delete(); return ApiResult.Invalid(message = "SHA-256 校验失败，已删除下载文件") }
            if (target.exists()) target.delete()
            part.renameTo(target)
            ApiResult.Success(target.absolutePath)
        }.getOrElse { part.delete(); ApiResult.Offline }
    }

    override fun installApk(path: String) {
        val file = File(path)
        if (!file.exists()) return
        val uri = androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".fileprovider", file)
        val intent = Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }
}
