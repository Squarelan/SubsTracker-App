package dev.sqdevs.substracker_app

import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Outline
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val DEVICE_OPS_CHANNEL = "dev.sqdevs.substracker/device_ops"
        private const val NETWORK_EVENTS_CHANNEL = "dev.sqdevs.substracker/network_events"
    }

    private var isAppLocked: Boolean = false
    private var privacyOverlay: FrameLayout? = null
    private var privacyBrandMark: ImageView? = null
    private var privacyOverlayDark: Boolean? = null
    private var networkEventsChannel: MethodChannel? = null
    private var connectivityManager: ConnectivityManager? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    @Volatile private var networkLostSeen: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
    }

    override fun onPause() {
        applyPrivacyProtection()
        super.onPause()
    }

    override fun onStop() {
        applyPrivacyProtection()
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        updatePrivacyProtectionState()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            updatePrivacyProtectionState()
        } else {
            applyPrivacyProtection()
        }
    }

    private fun applyPrivacyProtection() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val contentRoot = findViewById<ViewGroup>(android.R.id.content) ?: return
        val isDark = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        if (privacyOverlay == null) {
            val sizePx = (64 * resources.displayMetrics.density).toInt()
            val radiusPx = sizePx * 0.235f
            val iconView = ImageView(this).apply {
                setImageResource(R.drawable.brand_mark)
                scaleType = ImageView.ScaleType.FIT_CENTER
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                outlineProvider = object : ViewOutlineProvider() {
                    override fun getOutline(view: View, outline: Outline) {
                        outline.setRoundRect(0, 0, view.width, view.height, radiusPx)
                    }
                }
                clipToOutline = true
                layoutParams = FrameLayout.LayoutParams(sizePx, sizePx, Gravity.CENTER)
            }
            privacyBrandMark = iconView
            privacyOverlay = FrameLayout(this).apply {
                isClickable = true
                isFocusable = true
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                layoutParams = FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
                )
                addView(iconView)
            }
        }
        val overlay = privacyOverlay ?: return
        if (privacyOverlayDark != isDark) {
            privacyOverlayDark = isDark
            overlay.setBackgroundColor(
                if (isDark) Color.parseColor("#0B0C0F") else Color.parseColor("#F5F6FA")
            )
            privacyBrandMark?.setImageResource(R.drawable.brand_mark)
        }
        if (overlay.parent == null) {
            contentRoot.addView(overlay)
        }
        overlay.bringToFront()
        overlay.visibility = View.VISIBLE
    }

    private fun clearPrivacyProtection() {
        privacyOverlay?.visibility = View.GONE
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    private fun updatePrivacyProtectionState() {
        if (!isAppLocked && hasWindowFocus()) {
            clearPrivacyProtection()
        } else if (isAppLocked) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            privacyOverlay?.visibility = View.GONE
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        networkEventsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NETWORK_EVENTS_CHANNEL
        )
        registerNetworkRecoveryCallback()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_OPS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAppLocked" -> {
                        isAppLocked = call.argument<Boolean>("locked") == true
                        runOnUiThread { updatePrivacyProtectionState() }
                        result.success(null)
                    }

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

                    "canInstallPackages" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }

                    "getSupportedAbis" -> {
                        result.success(Build.SUPPORTED_ABIS.toList())
                    }

                    "verifyApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARG", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        result.success(UpdatePackageVerifier.verify(this, path))
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_ARG", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        val file = File(path)
                        if (!file.exists()) {
                            result.error("NOT_FOUND", "APK file not found: $path", null)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            val permIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            try {
                                startActivity(permIntent)
                            } catch (_: Exception) {
                                startActivity(appDetailsIntent().addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            }
                            result.success("permission_required")
                            return@setMethodCallHandler
                        }
                        try {
                            val authority = "$packageName.fileprovider"
                            val contentUri = FileProvider.getUriForFile(this, authority, file)
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(contentUri, "application/vnd.android.package-archive")
                                addFlags(
                                    Intent.FLAG_ACTIVITY_NEW_TASK or
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                                )
                            }
                            startActivity(installIntent)
                            result.success("launched")
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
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

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        unregisterNetworkRecoveryCallback()
        networkEventsChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        unregisterNetworkRecoveryCallback()
        networkEventsChannel = null
        super.onDestroy()
    }

    private fun registerNetworkRecoveryCallback() {
        if (networkCallback != null) return
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onLost(network: Network) {
                networkLostSeen = true
            }

            override fun onUnavailable() {
                networkLostSeen = true
            }

            override fun onAvailable(network: Network) {
                if (networkLostSeen) {
                    networkLostSeen = false
                    runOnUiThread {
                        networkEventsChannel?.invokeMethod("networkRegained", null)
                    }
                }
            }

            override fun onCapabilitiesChanged(
                network: Network,
                networkCapabilities: NetworkCapabilities
            ) {
                if (networkLostSeen &&
                    networkCapabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                ) {
                    networkLostSeen = false
                    runOnUiThread {
                        networkEventsChannel?.invokeMethod("networkRegained", null)
                    }
                }
            }
        }
        try {
            cm.registerDefaultNetworkCallback(cb)
            connectivityManager = cm
            networkCallback = cb
        } catch (_: Exception) {
        }
    }

    private fun unregisterNetworkRecoveryCallback() {
        val cb = networkCallback ?: return
        try {
            connectivityManager?.unregisterNetworkCallback(cb)
        } catch (_: Exception) {
        }
        networkCallback = null
        connectivityManager = null
        networkLostSeen = false
    }

    private fun appDetailsIntent(): Intent =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
            data = Uri.parse("package:$packageName")
        }
}
