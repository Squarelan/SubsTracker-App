package dev.sqdevs.substracker_app

import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val DEVICE_OPS_CHANNEL = "dev.sqdevs.substracker/device_ops"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_OPS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "checkHealth" -> {
                        val notifEnabled =
                            NotificationManagerCompat.from(this).areNotificationsEnabled()
                        val exactAllowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val alarmManager =
                                getSystemService(Context.ALARM_SERVICE) as? AlarmManager
                            alarmManager?.canScheduleExactAlarms() ?: true
                        } else {
                            true
                        }
                        val ignoringBattery =
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                val powerManager =
                                    getSystemService(Context.POWER_SERVICE) as? PowerManager
                                powerManager?.isIgnoringBatteryOptimizations(packageName) ?: true
                            } else {
                                true
                            }
                        result.success(
                            mapOf(
                                "notificationsEnabled" to notifEnabled,
                                "exactAlarmsAllowed" to exactAllowed,
                                "ignoringBatteryOptimizations" to ignoringBattery
                            )
                        )
                    }

                    "openSettings" -> {
                        val target = call.argument<String>("target") ?: "notifications"
                        openTargetSettings(target)
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun openTargetSettings(target: String) {
        val intent = when (target) {
            "exact_alarm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                    data = Uri.parse("package:$packageName")
                }
            } else {
                appDetailsIntent()
            }

            "battery" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                }
            } else {
                appDetailsIntent()
            }

            else -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                }
            } else {
                appDetailsIntent()
            }
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(intent)
        } catch (_: Exception) {
            try {
                startActivity(appDetailsIntent().addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } catch (_: Exception) {
            }
        }
    }

    private fun appDetailsIntent(): Intent =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:$packageName")
        }
}
