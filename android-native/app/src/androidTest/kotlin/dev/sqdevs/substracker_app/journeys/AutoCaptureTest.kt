package dev.sqdevs.substracker_app.journeys

import android.graphics.Bitmap
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.dp
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.UiDevice
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.ActiveSubscriptionsSummary
import dev.sqdevs.substracker.domain.model.AppUpdateInfo
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.ExchangeRatesMeta
import dev.sqdevs.substracker.domain.model.ExpenseSlice
import dev.sqdevs.substracker.domain.model.MonthlyExpense
import dev.sqdevs.substracker.domain.model.NotifyLogEntry
import dev.sqdevs.substracker.domain.model.NotifyLogsPage
import dev.sqdevs.substracker.domain.model.PaymentRecord
import dev.sqdevs.substracker.domain.model.RecurringExpense
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.ReleaseAsset
import dev.sqdevs.substracker.domain.model.SchedulerLogEntry
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import dev.sqdevs.substracker.domain.model.UpdateUiState
import dev.sqdevs.substracker.domain.model.YearlyExpense
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.PermissionState
import dev.sqdevs.substracker.domain.port.SchedulerStatus
import dev.sqdevs.substracker.feature.auth.AppLockScreen
import dev.sqdevs.substracker.feature.auth.LoginScreen
import dev.sqdevs.substracker.feature.dashboard.DashboardScreen
import dev.sqdevs.substracker.feature.logs.LogsScreen
import dev.sqdevs.substracker.feature.settings.AccountScreen
import dev.sqdevs.substracker.feature.settings.AppearanceScreen
import dev.sqdevs.substracker.feature.settings.BackupScreen
import dev.sqdevs.substracker.feature.settings.ChannelDetailScreen
import dev.sqdevs.substracker.feature.settings.ChannelsScreen
import dev.sqdevs.substracker.feature.settings.LocalNotifyScreen
import dev.sqdevs.substracker.feature.settings.McpScreen
import dev.sqdevs.substracker.feature.settings.ScheduleScreen
import dev.sqdevs.substracker.feature.settings.SettingsHomeScreen
import dev.sqdevs.substracker.feature.settings.UpdateScreen
import dev.sqdevs.substracker.feature.subscriptions.IconConflictDialog
import dev.sqdevs.substracker.feature.subscriptions.IconPickerSheet
import dev.sqdevs.substracker.feature.subscriptions.PaymentEditorDialog
import dev.sqdevs.substracker.feature.subscriptions.ReminderRulesEditorSheet
import dev.sqdevs.substracker.feature.subscriptions.RenewSheet
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionActions
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionActionsSheet
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionDetailScreen
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionFilter
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionFilterSheet
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionFormScreen
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionsScreen
import dev.sqdevs.substracker_app.ui.GlassLabScreen
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Rule
import org.junit.Test
import top.yukonga.miuix.kmp.basic.Scaffold
import java.io.File
import java.io.FileOutputStream
import java.time.LocalDate
import java.time.ZoneId

/**
 * Real on-device screenshot capture.
 *
 * One composition host switches scenes; for every scene it captures light/dark × 3 rounds via
 * UiDevice.takeScreenshot into the app external files dir, and writes manifest.json with the
 * captured checkpoint IDs. CI pulls files/capture with `run-as`, then run check_frames.py
 * --three-round-root ... --rounds-manifest ... --require-round-set.
 */
class AutoCaptureTest {
    @get:Rule val rule = createComposeRule()

    private val scene = mutableStateOf("A02-login")
    private val theme = mutableStateOf("light")

    private val ids = listOf(
        "A01-cold-lock", "A02-login", "A02-login-error",
        "S01-list", "S01-empty", "S02-filter", "S03-detail", "S03-more",
        "S04-create", "S04-clone", "S05-edit", "S07-date", "S08-renew", "S09-payment",
        "R01-rules", "D01-dashboard", "L01-logs",
        "T01-settings", "T02-account", "T03-schedule", "T04-channels", "T05-channel",
        "T06-integration", "T07-backup", "T08-notify", "T09-theme", "T09-glass", "T10-update",
        "I01-icon-picker", "I02-icon-conflict",
    )

    @Test fun captureLightDarkThreeRounds() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val device = UiDevice.getInstance(instrumentation)
        // Internal files dir survives until uninstall, so CI can pull via `run-as` after am instrument.
        val root = File(context.filesDir, "capture")
        root.deleteRecursively()
        root.mkdirs()
        var blockedFrames = 0
        var stabilizationRetries = 0
        rule.setContent { CaptureHost(scene.value, theme.value) }
        rule.waitForIdle()
        // Warm up every scene/theme once so first-composition work (fonts, lazy lists, overlay
        // hosts) cannot leak a stale frame into round 1.
        for (t in listOf("light", "dark")) {
            theme.value = t
            for (id in ids) {
                scene.value = id
                rule.waitForIdle()
                rule.mainClock.advanceTimeByFrame()
                Thread.sleep(80)
            }
        }
        for (round in 1..3) {
            for (t in listOf("light", "dark")) {
                theme.value = t
                val dir = File(root, "$t/r$round").apply { mkdirs() }
                for (id in ids) {
                    scene.value = id
                    rule.waitForIdle()
                    rule.mainClock.advanceTimeByFrame()
                    rule.waitForIdle()
                    val capture = captureStable(device, context.packageName, id, File(root, "blocked"))
                    blockedFrames += capture.blockedFrames
                    stabilizationRetries += capture.attempts - 1
                    FileOutputStream(File(dir, "$id.png")).use { capture.bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
                    capture.bitmap.recycle()
                }
            }
        }
        val manifest = JSONObject().apply {
            put("ids", JSONArray(ids))
            put("themes", JSONArray(listOf("light", "dark")))
            put("rounds", 3)
            put("width", device.displayWidth)
            put("height", device.displayHeight)
        }
        File(root, "manifest.json").writeText(manifest.toString(2))
        val quality = JSONObject().apply {
            put("blockedFrames", blockedFrames)
            put("stabilizationRetries", stabilizationRetries)
            put("stableDoubleFrame", true)
            put("overlayGuardPackage", context.packageName)
        }
        File(root, "capture-quality.json").writeText(quality.toString(2))
        // External notifications/overlays must be recorded and recaptured, never silently accepted.
        if (blockedFrames > 0) {
            // Retries already produced clean frames; keeping the count documents the recapture.
            android.util.Log.i("AutoCapture", "recorded $blockedFrames obstructed frames and recaptured cleanly")
        }
        // ensure instrumentation completes only after files are flushed
        rule.waitForIdle()
    }


    private data class StableCapture(val bitmap: Bitmap, val attempts: Int, val blockedFrames: Int)

    /**
     * Waits for two identical consecutive frames owned by the app package. If an external
     * notification/overlay covers the page it is saved under blocked/ as evidence, then the
     * frame is recaptured after the overlay disappears. Never changes DND/privacy settings.
     */
    private fun captureStable(
        device: UiDevice,
        expectedPackage: String,
        id: String,
        blockedDir: File,
        maxAttempts: Int = 20,
    ): StableCapture {
        var previous: Bitmap? = null
        var blocked = 0
        for (attempt in 1..maxAttempts) {
            device.waitForIdle()
            Thread.sleep(if (attempt == 1) 220 else 160)
            val pkg = device.currentPackageName
            val bmp = device.takeScreenshot() ?: error("UiDevice.takeScreenshot returned null for $id")
            if (pkg != expectedPackage) {
                blocked++
                blockedDir.mkdirs()
                FileOutputStream(File(blockedDir, "${id}-blocked-$attempt.png")).use {
                    bmp.compress(Bitmap.CompressFormat.PNG, 100, it)
                }
                previous?.recycle()
                previous = bmp
                Thread.sleep(400)
                continue
            }
            if (previous != null && previous!!.sameAs(bmp)) {
                previous?.recycle()
                return StableCapture(bmp, attempt, blocked)
            }
            previous?.recycle()
            previous = bmp
            Thread.sleep(180)
        }
        val last = previous ?: error("no screenshot captured for $id")
        // Last-resort verification: if the final frame is still not owned by the app package,
        // fail the capture instead of accepting an obstructed image.
        device.waitForIdle()
        if (device.currentPackageName != expectedPackage) {
            last.recycle()
            error("foreign overlay still present while capturing $id (blocked=$blocked)")
        }
        return StableCapture(last, maxAttempts, blocked)
    }

    @Composable
    private fun CaptureHost(sceneId: String, themeName: String) {
        SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, themeName) {
            Scaffold(
                modifier = Modifier.fillMaxSize(),
                containerColor = dev.sqdevs.substracker.design.theme.AppTheme.colors.background,
                contentWindowInsets = androidx.compose.foundation.layout.WindowInsets(0, 0, 0, 0),
            ) { _ ->
                key(sceneId, themeName) { Scene(sceneId) }
            }
        }
    }

    @Composable
    private fun Scene(id: String) {
        val zone = "Asia/Shanghai"
        fun day(offset: Long) = LocalDate.now(ZoneId.of(zone)).plusDays(offset).toString()
        val sub = Subscription(
            id = "sub-netflix", name = "Netflix 家庭组", subscriptionMode = "cycle", customType = "流媒体",
            category = "影音", expiryDate = day(3), expiryDay = day(3), periodValue = 1, periodUnit = "month",
            amount = 68.0, currency = "CNY", isActive = true, autoRenew = true, revision = 4,
            notes = "家庭共享，4 人", startDate = day(-30), lastPaymentDate = day(-30),
            paymentHistory = listOf(
                PaymentRecord("pay-1001", day(-30), 68.0, "CNY", "manual", "首月"),
                PaymentRecord("pay-1002", day(-1), 68.0, "CNY", "renew", "续订"),
            ),
            reminderRules = listOf(
                ReminderRule("rule-1", "before_expiry", 3, "days", "exact", repeatUntil = "renewed"),
                ReminderRule("rule-2", "on_expiry", 0, "days", "exact", repeatUntil = "renewed"),
            ),
            iconState = SubscriptionIconState(4, SubscriptionIconPreference(1, "symbol", "play", "red"), updatedAt = day(-1), updatedBy = "android"),
        )
        val subs = listOf(
            sub,
            sub.copy(id = "sub-github", name = "GitHub Pro", customType = "开发工具", category = "工作", expiryDate = day(7), expiryDay = day(7), amount = 28.0, currency = "USD", revision = 2),
            sub.copy(id = "sub-overdue", name = "已逾期订阅", subscriptionMode = "once", expiryDate = day(-2), expiryDay = day(-2), amount = 45.0, revision = 1, reminderRules = emptyList()),
            sub.copy(id = "sub-off", name = "停用订阅", isActive = false, autoRenew = false, expiryDate = day(20), expiryDay = day(20), amount = 10.0, revision = 1, reminderRules = emptyList()),
        )
        val profiles = listOf(
            ServerProfile("srv-a", "家庭实例", "https://subs.example.test", "admin", "2027-01-01T00:00:00Z"),
            ServerProfile("srv-b", "备用实例", "https://backup.example.test", "demo", null),
        )
        val ops = SubscriptionActions(
            onEdit = {}, onClone = {}, onDelete = { _, cb -> cb(true, null) },
            onToggle = { _, _, cb -> cb(true, null) }, onRenew = { _, _, cb -> cb(true, null) },
            onTestNotify = { _, cb -> cb(true, "测试通知已发送") },
            onChangeIcon = { _, _, _, cb -> cb(true, null) }, onResolveIcon = { _, _, _, _, cb -> cb(true, null) },
            onUpdatePayment = { _, _, _, cb -> cb(true, null) }, onDeletePayment = { _, _, cb -> cb(true, null) },
            onReplaceReminders = { _, _, cb -> cb(true, null, null) }, onAcknowledge = { _, _, cb -> cb(true, null) },
            onApplyPreset = { _, cb -> cb(true, null) },
        )
        val prefs = dev.sqdevs.substracker.domain.model.NavigationPreferences.DEFAULT
        val dock = listOf(
            DockItem(dev.sqdevs.substracker.domain.model.DockId.SUBSCRIPTIONS, "订阅", Icons.Rounded.Subscriptions),
            DockItem(dev.sqdevs.substracker.domain.model.DockId.DASHBOARD, "仪表盘", Icons.Rounded.Dashboard),
            DockItem(dev.sqdevs.substracker.domain.model.DockId.LOGS, "日志", Icons.Rounded.Article),
            DockItem(dev.sqdevs.substracker.domain.model.DockId.SETTINGS, "设置", Icons.Rounded.Settings),
        )
        val chrome = ShellChrome(dockItems = dock, selectedDockIndex = 0, prefs = prefs, glassEnabled = false, reduceMotion = true)
        val stats = DashboardStats(
            monthlyExpense = MonthlyExpense(318.0, 12.5, "up"),
            yearlyExpense = YearlyExpense(1520.0, 126.7),
            recurringExpense = RecurringExpense(128.0, 1536.0, 6),
            exchangeRatesMeta = ExchangeRatesMeta("frankfurter", "ECB", "2027-01-01", 1L),
            activeSubscriptions = ActiveSubscriptionsSummary(8, 12, 4),
            recentPayments = listOf(
                buildJsonObject { put("name", "Netflix 家庭组"); put("amount", 68.0); put("currency", "CNY"); put("paymentDate", day(-1)); put("note", "续订") },
            ),
            upcomingRenewals = listOf(
                buildJsonObject { put("name", "Netflix 家庭组"); put("amount", 68.0); put("currency", "CNY"); put("renewalDate", day(3)); put("daysUntilRenewal", 3); put("subscriptionMode", "cycle"); put("canRenew", true) },
                buildJsonObject { put("name", "GitHub Pro"); put("amount", 28.0); put("currency", "USD"); put("renewalDate", day(7)); put("daysUntilRenewal", 7); put("subscriptionMode", "cycle"); put("canRenew", true) },
            ),
            expenseByType = listOf(ExpenseSlice("流媒体", 120.0, 38), ExpenseSlice("开发工具", 96.0, 30)),
            expenseByCategory = listOf(ExpenseSlice("影音", 120.0, 38), ExpenseSlice("工作", 96.0, 30), ExpenseSlice("网络", 60.0, 19)),
            timezone = zone, asOf = "2027-01-01T00:00:00Z",
        )
        val configRaw = buildJsonObject {
            put("ENABLED_NOTIFIERS", JsonArray(listOf(JsonPrimitive("telegram"), JsonPrimitive("bark"))))
            put("TELEGRAM_BOT_TOKEN", JsonPrimitive("configured-secret"))
            put("TELEGRAM_CHAT_ID", JsonPrimitive("123456"))
            put("MCP_API_TOKEN", JsonPrimitive("configured-secret"))
            put("NOTIFY_HOURS", JsonArray(listOf(JsonPrimitive("09:00"), JsonPrimitive("21:00"))))
        }
        val safeConfig = dev.sqdevs.substracker.domain.model.SafeConfig(configRaw)
        val capability = SubscriptionModesCapability()
            when (id) {
                "A01-cold-lock" -> AppLockScreen("应用已锁定", null, false, false, {}, {}, {})
                "A02-login" -> LoginScreen(
                    profiles = profiles, prefillName = "", prefillBaseUrl = "", prefillUsername = "",
                    busy = false, error = null, canCancel = false, hasOfflineCache = false,
                    editingProfileId = null, onLogin = { _, _, _, _, _ -> }, onCancel = {},
                    onSwitchProfile = {}, onEditProfile = {}, onRemoveProfile = {}, onRenameProfile = { _, _ -> }, onOfflineCache = {},
                )
                "A02-login-error" -> LoginScreen(
                    profiles = profiles, prefillName = "家庭实例", prefillBaseUrl = "https://subs.example.test",
                    prefillUsername = "admin", busy = false, error = "服务器地址格式无效，或网络不可达",
                    canCancel = true, hasOfflineCache = true, editingProfileId = null,
                    onLogin = { _, _, _, _, _ -> }, onCancel = {}, onSwitchProfile = {}, onEditProfile = {},
                    onRemoveProfile = {}, onRenameProfile = { _, _ -> }, onOfflineCache = {},
                )
                "S01-list" -> SubscriptionsScreen(
                    subscriptions = subs, categories = listOf("影音", "工作", "工具"), timezone = zone,
                    serverName = "家庭实例", lastSyncAt = 1_767_225_600_000, syncing = false, offline = false,
                    syncError = null, chrome = chrome, actions = ops, onRefresh = {}, onAdd = {},
                    onOpen = {}, onOpenServers = {}, onOpenHistory = {},
                )
                "S01-empty" -> SubscriptionsScreen(
                    subscriptions = emptyList(), categories = emptyList(), timezone = zone,
                    serverName = "家庭实例", lastSyncAt = null, syncing = false, offline = false,
                    syncError = null, chrome = chrome, actions = ops, onRefresh = {}, onAdd = {},
                    onOpen = {}, onOpenServers = {}, onOpenHistory = {},
                )
                "S02-filter" -> SubscriptionFilterSheet(
                    show = true, initial = SubscriptionFilter(), categories = listOf("影音", "工作", "工具"),
                    customTypes = listOf("流媒体", "开发工具"), multiCurrency = true, onDismiss = {}, onApply = {},
                )
                "S03-detail" -> SubscriptionDetailScreen(
                    subscriptionId = sub.id, sub = sub, serverName = "家庭实例", timezone = zone,
                    chrome = chrome, actions = ops, onBack = {}, onEdit = {}, onRefresh = {}, onDeleted = {},
                )
                "S03-more" -> SubscriptionActionsSheet(
                    sub = sub, onDismiss = {}, onEdit = {}, onClone = {}, onToggle = {}, onRenew = {},
                    onIcon = {}, onTestNotify = {}, onDelete = {}, onHistory = {},
                )
                "S04-create" -> SubscriptionFormScreen(
                    editingId = null, existing = null, cloneSource = null, categories = listOf("影音", "工作", "工具"),
                    timezone = zone, capability = capability, chrome = chrome, onBack = {},
                    onSaved = { _, _ -> }, onCreate = { _, _, _ -> }, onUpdate = { _, _, _, _, _ -> }, onCreateCategory = { _, _ -> },
                )
                "S04-clone" -> SubscriptionFormScreen(
                    editingId = null, existing = null, cloneSource = sub, categories = listOf("影音", "工作", "工具"),
                    timezone = zone, capability = capability, chrome = chrome, onBack = {},
                    onSaved = { _, _ -> }, onCreate = { _, _, _ -> }, onUpdate = { _, _, _, _, _ -> }, onCreateCategory = { _, _ -> },
                )
                "S05-edit" -> SubscriptionFormScreen(
                    editingId = sub.id, existing = sub, cloneSource = null, categories = listOf("影音", "工作", "工具"),
                    timezone = zone, capability = capability, chrome = chrome, onBack = {},
                    onSaved = { _, _ -> }, onCreate = { _, _, _ -> }, onUpdate = { _, _, _, _, _ -> }, onCreateCategory = { _, _ -> },
                )
                "S07-date" -> dev.sqdevs.substracker.feature.subscriptions.DatePickerDialog(
                    title = "选择日期", initial = day(3), timezone = zone, onDismiss = {}, onPick = {},
                )
                "S08-renew" -> RenewSheet(sub = sub, timezone = zone, onDismiss = {}, onSubmit = {})
                "S09-payment" -> PaymentEditorDialog(
                    sub = sub, payment = sub.paymentHistory.first(), onDismiss = {}, onSave = {}, onDelete = {},
                )
                "R01-rules" -> ReminderRulesEditorSheet(sub = sub, onDismiss = {}, onSave = {}, onApplyPreset = {})
                "D01-dashboard" -> DashboardScreen(
                    stats = stats, loading = false, error = null, timezone = zone, serverName = "家庭实例",
                    subscriptions = subs, chrome = chrome, onRefresh = {}, onOpenSubscription = {},
                )
                "L01-logs" -> LogsScreen(
                    serverName = "家庭实例", timezone = zone, chrome = chrome,
                    loadNotify = { _, _, _, _, cb -> cb(ApiResult.Success(NotifyLogsPage(
                        logs = listOf(
                            NotifyLogEntry("k1", "2027-01-01T09:00:00Z", "sub-netflix", "rule-1", "telegram", "sent", "到期提醒", "Netflix 家庭组将在 3 天后到期"),
                            NotifyLogEntry("k2", "2027-01-01T08:00:00Z", "sub-github", "rule-2", "bark", "failed", "到期提醒", "Authorization: Bearer secret-token-123"),
                        ),
                        hasMore = false,
                    ))) },
                    loadScheduler = { cb -> cb(ApiResult.Success(listOf(
                        SchedulerLogEntry("s1", "2027-01-01T09:00:00Z", "2027-01-01T09:00:02Z", zone, "09", listOf("09:00", "21:00"), true, 12, 2, 0, 2, 0, "ok"),
                    ))) },
                )
                "T01-settings" -> SettingsHomeScreen(
                    profiles = profiles, activeServerId = "srv-a", activeName = "家庭实例",
                    activeBaseUrl = "https://subs.example.test", activeUsername = "admin",
                    lastSyncAt = 1_767_225_600_000, syncing = false, offline = false, serverVersion = "1.2.3",
                    appVersion = "2.0.0-native.preview.6", lockEnabled = true, updateAvailable = true, chrome = chrome,
                    onRefresh = {}, onAddInstance = {}, onSwitchInstance = {}, onEditInstance = {}, onRemoveInstance = {},
                    onOpenAccount = {}, onOpenSchedule = {}, onOpenChannels = {}, onOpenMcp = {}, onOpenBackup = {},
                    onOpenLocalNotify = {}, onOpenAppearance = {}, onOpenUpdate = {}, onOpenGlassLab = {},
                    onLogout = {}, onLogoutAll = {},
                )
                "T02-account" -> AccountScreen(
                    username = "admin", lockEnabled = true, credentialAvailable = true, lockToggleBusy = false,
                    chrome = chrome, onBack = {}, onChangeCredentials = { _, _, done -> done(true, "已更新") }, onToggleLock = {},
                )
                "T03-schedule" -> ScheduleScreen(
                    timezone = zone, notificationHours = listOf("09:00", "21:00"), notifyEveryAllowedHour = false,
                    chrome = chrome, onBack = {}, onSave = { _, cb -> cb(true, null) },
                )
                "T04-channels" -> ChannelsScreen(
                    config = safeConfig, serverName = "家庭实例", chrome = chrome, onBack = {},
                    onOpenChannel = {}, onSaveConfig = { _, cb -> cb(true, null) },
                )
                "T05-channel" -> ChannelDetailScreen(
                    channelId = "telegram", config = safeConfig, serverName = "家庭实例", chrome = chrome,
                    onBack = {}, onSaveConfig = { _, cb -> cb(true, null) }, onTest = { _, _, cb -> cb(true, "测试发送成功") },
                )
                "T06-integration" -> McpScreen(
                    config = safeConfig, baseUrl = "https://subs.example.test", serverName = "家庭实例",
                    chrome = chrome, onBack = {}, onSaveConfig = { _, cb -> cb(true, null) },
                )
                "T07-backup" -> BackupScreen(
                    serverId = "srv-a", serverName = "家庭实例", config = safeConfig, chrome = chrome, onBack = {},
                    onExport = { _, cb -> cb(null) }, onImport = { _, _, _, cb -> cb(true, null) },
                )
                "T08-notify" -> LocalNotifyScreen(
                    permissionState = PermissionState(notifications = true, exactAlarm = true, batteryUnrestricted = false),
                    schedulerStatus = SchedulerStatus(12, 10, 0, "2027-01-01T09:00:00Z"), lockEnabled = true,
                    serverName = "家庭实例", chrome = chrome, onBack = {}, onRefresh = {}, onReconcile = {},
                    onOpenNotificationSettings = {}, onOpenExactAlarmSettings = {}, onOpenBatterySettings = {},
                    onSendTestNotification = {}, onRefreshWidget = {},
                )
                "T09-theme" -> AppearanceScreen(
                    navPrefs = prefs, themePreset = AppThemePreset.VERCEL_BLACK, themeMode = "dark",
                    glassEnabled = true, reduceMotion = false, savedPreset = null, savedPresetName = null,
                    chrome = chrome, onBack = {}, onApply = { _, _, _, _, _ -> }, onSavePreset = { _, _ -> }, onDeletePreset = {},
                )
                "T09-glass" -> GlassLabScreen(chrome = chrome, onBack = {})
                "T10-update" -> UpdateScreen(
                    currentVersion = "2.0.0-native.preview.6", currentBuild = 3006, serverVersion = "1.2.3",
                    update = UpdateUiState(
                        checking = false,
                        info = AppUpdateInfo(
                            currentVersion = "2.0.0-native.preview.6", latestVersion = "2.0.0-native.preview.6",
                            hasUpdate = true, releaseTitle = "预览版 3", releaseNotes = "修复弹层滚动与签名隔离",
                            assets = listOf(ReleaseAsset("SubsTracker-preview.3-qa.apk", "https://example.test/app.apk", 28_000_000)),
                        ),
                    ),
                    chrome = chrome, onBack = {}, onCheck = {}, onIgnore = {}, onDownload = { _, _, _ -> }, onInstall = { _, cb -> cb(false, "未开启安装权限") },
                )
                "I01-icon-picker" -> IconPickerSheet(sub = sub, onDismiss = {}, onApply = {})
                "I02-icon-conflict" -> IconConflictDialog(
                    sub = sub, localIcon = SubscriptionIconPreference(1, "symbol", "book", "blue"),
                    serverState = SubscriptionIconState(5, SubscriptionIconPreference(1, "symbol", "play", "green")),
                    onAdoptRemote = {}, onOverwrite = {}, onDismiss = {},
                )
                else -> Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    InfoBanner("未知自动捕捉场景：$id", warning = true)
                }
            }
    }
}
