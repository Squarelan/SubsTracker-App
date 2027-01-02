package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.Box
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.test.then
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.ActiveSubscriptionsSummary
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.MonthlyExpense
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import dev.sqdevs.substracker.domain.model.UpdateUiState
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.PermissionState
import dev.sqdevs.substracker.domain.port.SchedulerStatus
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
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionActions
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionDetailScreen
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionFormScreen
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionHistoryScreen
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionsScreen
import dev.sqdevs.substracker_app.ui.GlassLabScreen
import kotlinx.serialization.json.buildJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import top.yukonga.miuix.kmp.basic.Scaffold

class TopBarLayoutTest {
    @get:Rule val rule = createComposeRule()

    private val zone = "Asia/Shanghai"
    private val prefs = NavigationPreferences.DEFAULT
    private val dock = listOf(
        DockItem(DockId.SUBSCRIPTIONS, "订阅", Icons.Rounded.Subscriptions),
        DockItem(DockId.DASHBOARD, "仪表盘", Icons.Rounded.Dashboard),
        DockItem(DockId.LOGS, "日志", Icons.Rounded.Article),
        DockItem(DockId.SETTINGS, "设置", Icons.Rounded.Settings),
    )
    private val chrome = ShellChrome(
        dockItems = dock, selectedDockIndex = 0, prefs = prefs,
        glassEnabled = false, reduceMotion = true,
    )
    private val sub = Subscription(
        id = "top-s1", name = "Netflix 家庭组", subscriptionMode = "cycle", customType = "流媒体",
        category = "影音", expiryDate = "2099-12-31", expiryDay = "2099-12-31", amount = 68.0,
        currency = "CNY", isActive = true, revision = 2,
    )
    private val ops = SubscriptionActions(
        onEdit = {}, onClone = {}, onDelete = { _, cb -> cb(true, null) }, onToggle = { _, _, cb -> cb(true, null) },
        onRenew = { _, _, cb -> cb(true, null) }, onTestNotify = { _, cb -> cb(true, null) },
        onChangeIcon = { _, _, _, cb -> cb(true, null) }, onResolveIcon = { _, _, _, _, cb -> cb(true, null) },
        onUpdatePayment = { _, _, _, cb -> cb(true, null) }, onDeletePayment = { _, _, cb -> cb(true, null) },
        onReplaceReminders = { _, _, cb -> cb(true, null, null) }, onAcknowledge = { _, _, cb -> cb(true, null) },
        onApplyPreset = { _, cb -> cb(true, null) },
    )
    private val profiles = listOf(ServerProfile("srv-a", "家庭实例", "https://subs.example.test", "admin", null))

    private data class PageSpec(val id: String, val firstLevel: Boolean, val actions: List<String>)

    private val pages = listOf(
        PageSpec("subscriptions", true, listOf("新建订阅", "筛选", "更多")),
        PageSpec("dashboard", true, listOf("刷新仪表盘")),
        PageSpec("logs", true, listOf("刷新日志")),
        PageSpec("settings", true, listOf("刷新设置", "实例管理")),
        PageSpec("detail", false, listOf("更多", "编辑订阅")),
        PageSpec("form", false, listOf("保存订阅")),
        PageSpec("history", false, emptyList()),
        PageSpec("account", false, emptyList()),
        PageSpec("schedule", false, listOf("保存时区与时段")),
        PageSpec("channels", false, emptyList()),
        PageSpec("channel", false, emptyList()),
        PageSpec("appearance", false, listOf("恢复默认")),
        PageSpec("mcp", false, emptyList()),
        PageSpec("backup", false, emptyList()),
        PageSpec("localnotify", false, emptyList()),
        PageSpec("update", false, listOf("检查更新")),
        PageSpec("glasslab", false, emptyList()),
    )

    @Composable
    private fun Host(content: @Composable () -> Unit) {
        SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
            Scaffold(
                modifier = Modifier.fillMaxSize(), containerColor = Color.Transparent,
                contentWindowInsets = androidx.compose.foundation.layout.WindowInsets(0, 0, 0, 0),
            ) { _ -> Box(Modifier.fillMaxSize()) { content() } }
        }
    }

    @Composable
    private fun Page(id: String) {
        val config = dev.sqdevs.substracker.domain.model.SafeConfig(buildJsonObject { })
        when (id) {
            "subscriptions" -> SubscriptionsScreen(
                subscriptions = listOf(sub), categories = listOf("影音"), timezone = zone, serverName = "家庭实例",
                lastSyncAt = null, syncing = false, offline = false, syncError = null,
                chrome = chrome.copy(prefs = prefs.copy(search = dev.sqdevs.substracker.domain.model.DockSearch.DETACHED)),
                actions = ops, onRefresh = {}, onAdd = {}, onOpen = {}, onOpenServers = {}, onOpenHistory = {},
            )
            "dashboard" -> DashboardScreen(
                stats = DashboardStats(monthlyExpense = MonthlyExpense(1.0, 2.0, "up"), activeSubscriptions = ActiveSubscriptionsSummary(1, 1, 0), timezone = zone),
                loading = false, error = null, timezone = zone, serverName = "家庭实例",
                subscriptions = listOf(sub), chrome = chrome, onRefresh = {}, onOpenSubscription = {},
            )
            "logs" -> LogsScreen(
                serverName = "家庭实例", timezone = zone, chrome = chrome,
                loadNotify = { _, _, _, _, cb -> cb(ApiResult.Success(dev.sqdevs.substracker.domain.model.NotifyLogsPage())) },
                loadScheduler = { cb -> cb(ApiResult.Success(emptyList())) },
            )
            "settings" -> SettingsHomeScreen(
                profiles = profiles, activeServerId = "srv-a", activeName = "家庭实例",
                activeBaseUrl = "https://subs.example.test", activeUsername = "admin",
                lastSyncAt = null, syncing = false, offline = false, serverVersion = "1.2.3",
                appVersion = "2.0.0-native.preview.6", lockEnabled = false, updateAvailable = false, chrome = chrome,
                onRefresh = {}, onAddInstance = {}, onSwitchInstance = {}, onEditInstance = {}, onRemoveInstance = {},
                onOpenAccount = {}, onOpenSchedule = {}, onOpenChannels = {}, onOpenMcp = {}, onOpenBackup = {},
                onOpenLocalNotify = {}, onOpenAppearance = {}, onOpenUpdate = {}, onOpenGlassLab = {},
                onLogout = {}, onLogoutAll = {},
            )
            "detail" -> SubscriptionDetailScreen(
                subscriptionId = sub.id, sub = sub, serverName = "家庭实例", timezone = zone, chrome = chrome,
                actions = ops, onBack = {}, onEdit = {}, onRefresh = {}, onDeleted = {},
            )
            "form" -> SubscriptionFormScreen(
                editingId = null, existing = null, cloneSource = null, categories = listOf("影音"), timezone = zone,
                capability = SubscriptionModesCapability(), chrome = chrome, onBack = {}, onSaved = { _, _ -> },
                onCreate = { _, _, _ -> }, onUpdate = { _, _, _, _, _ -> }, onCreateCategory = { _, _ -> },
            )
            "history" -> SubscriptionHistoryScreen(
                stateName = "trashed", serverName = "家庭实例", timezone = zone, chrome = chrome, onBack = {},
                load = { _, _, _, cb -> cb(ApiResult.Success(dev.sqdevs.substracker.domain.model.SubscriptionHistoryPage())) },
                onRestore = { _, _, cb -> cb(true, null) },
            )
            "account" -> AccountScreen(
                username = "admin", lockEnabled = false, credentialAvailable = true, lockToggleBusy = false,
                chrome = chrome, onBack = {}, onChangeCredentials = { _, _, cb -> cb(true, null) }, onToggleLock = {},
            )
            "schedule" -> ScheduleScreen(
                timezone = zone, notificationHours = listOf("09:00"), notifyEveryAllowedHour = false,
                chrome = chrome, onBack = {}, onSave = { _, cb -> cb(true, null) },
            )
            "channels" -> ChannelsScreen(
                config = config, serverName = "家庭实例", chrome = chrome, onBack = {}, onOpenChannel = {},
                onSaveConfig = { _, cb -> cb(true, null) },
            )
            "channel" -> ChannelDetailScreen(
                channelId = "telegram", config = config, serverName = "家庭实例", chrome = chrome, onBack = {},
                onSaveConfig = { _, cb -> cb(true, null) }, onTest = { _, _, cb -> cb(true, null) },
            )
            "appearance" -> AppearanceScreen(
                navPrefs = prefs, themePreset = AppThemePreset.VERCEL_BLACK, themeMode = "light",
                glassEnabled = false, reduceMotion = true, savedPreset = null, savedPresetName = null,
                chrome = chrome, onBack = {}, onApply = { _, _, _, _, _ -> }, onSavePreset = { _, _ -> }, onDeletePreset = {},
            )
            "mcp" -> McpScreen(config = config, baseUrl = "https://subs.example.test", serverName = "家庭实例", chrome = chrome, onBack = {}, onSaveConfig = { _, cb -> cb(true, null) })
            "backup" -> BackupScreen(serverId = "srv-a", serverName = "家庭实例", config = config, chrome = chrome, onBack = {}, onExport = { _, cb -> cb(null) }, onImport = { _, _, _, cb -> cb(true, null) })
            "localnotify" -> LocalNotifyScreen(
                permissionState = PermissionState(true, true, true), schedulerStatus = SchedulerStatus(),
                lockEnabled = false, serverName = "家庭实例", chrome = chrome, onBack = {}, onRefresh = {},
                onReconcile = {}, onOpenNotificationSettings = {}, onOpenExactAlarmSettings = {}, onOpenBatterySettings = {},
                onSendTestNotification = {}, onRefreshWidget = {},
            )
            "update" -> UpdateScreen(
                currentVersion = "2.0.0-native.preview.6", currentBuild = 3006, serverVersion = "1.2.3",
                update = UpdateUiState(), chrome = chrome, onBack = {}, onCheck = {}, onIgnore = {}, onDownload = { _, _, _ -> }, onInstall = { _, cb -> cb(false, null) },
            )
            "glasslab" -> GlassLabScreen(chrome = chrome, onBack = {})
        }
    }

    private fun forcedDensity(widthDp: Int, heightDp: Int): Float {
        val dm = InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics
        return minOf(dm.density, dm.widthPixels / widthDp.toFloat(), dm.heightPixels / heightDp.toFloat())
    }

    @Test fun allPagesPlaceBackOnLeftAndBusinessActionsOnRightWithStableSpacing() {
        var current by mutableStateOf("subscriptions")
        rule.setContent {
            Host {
                DeviceConfigurationOverride(
                    DeviceConfigurationOverride.ForcedSize(DpSize(1280.dp, 800.dp))
                ) {
                    SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") { Page(current) }
                }
            }
        }
        rule.waitForIdle()
        val density = forcedDensity(1280, 800)
        val rootBounds = rule.onRoot().fetchSemanticsNode().boundsInRoot
        val rootWidth = rootBounds.width
        val rootLeft = rootBounds.left
        val rootTop = rootBounds.top
        for (spec in pages) {
            current = spec.id
            rule.waitForIdle()
            if (spec.firstLevel) {
                val back = rule.onAllNodesWithContentDescription("返回").fetchSemanticsNodes()
                assertTrue("${spec.id}: first-level page must not show back", back.isEmpty())
            } else {
                val backNode = rule.onNodeWithContentDescription("返回").assertIsDisplayed().assertHasClickAction()
                val b = backNode.fetchSemanticsNode().boundsInRoot
                val touch = b.width / density
                assertTrue("${spec.id}: back touch target ${touch}dp < 48dp", touch >= 47.5f)
                assertTrue("${spec.id}: back must sit on left, center=${b.center.x - rootLeft}/${rootWidth}", (b.center.x - rootLeft) < rootWidth / 4f)
                assertTrue("${spec.id}: back must be in top row, top=${(b.top - rootTop) / density}dp", (b.top - rootTop) / density < 200f)
            }
            val actionBounds = spec.actions.map { label ->
                val node = rule.onNodeWithContentDescription(label).assertIsDisplayed().assertHasClickAction()
                val b = node.fetchSemanticsNode().boundsInRoot
                val w = b.width / density
                val h = b.height / density
                assertTrue("${spec.id}/$label touch target ${w}x${h}dp < 48dp", w >= 47.5f && h >= 47.5f)
                assertTrue("${spec.id}/$label must sit on right side", (b.center.x - rootLeft) > rootWidth * 0.55f)
                if (!spec.firstLevel) {
                    val backTop = rule.onNodeWithContentDescription("返回").fetchSemanticsNode().boundsInRoot.top
                    assertTrue("${spec.id}/$label must share back top row", kotlin.math.abs(b.top - backTop) < 2f)
                }
                b
            }
            val sorted = actionBounds.sortedBy { it.left }
            for (i in 1 until sorted.size) {
                val gapDp = (sorted[i].left - sorted[i - 1].right) / density
                assertTrue("${spec.id}: action visual/touch gap ${gapDp}dp outside 8-12dp", gapDp >= 7.5f && gapDp <= 12.5f)
            }
        }
    }

    @Test fun collapseScrollingKeepsBackAndSaveAtSamePosition() {
        var current by mutableStateOf("form")
        rule.setContent {
            Host { DeviceConfigurationOverride(DeviceConfigurationOverride.ForcedSize(DpSize(1080.dp, 800.dp))) { Page(current) } }
        }
        rule.waitForIdle()
        val density = forcedDensity(1080, 800)
        val beforeBack = rule.onNodeWithContentDescription("返回").fetchSemanticsNode().boundsInRoot
        val beforeSave = rule.onNodeWithContentDescription("保存订阅").fetchSemanticsNode().boundsInRoot
        rule.onRoot().performTouchInput { swipeUp() }
        rule.waitForIdle()
        val afterBack = rule.onNodeWithContentDescription("返回").fetchSemanticsNode().boundsInRoot
        val afterSave = rule.onNodeWithContentDescription("保存订阅").fetchSemanticsNode().boundsInRoot
        assertTrue("back moved while scrolling: $beforeBack -> $afterBack", kotlin.math.abs(beforeBack.top - afterBack.top) < 1f)
        assertTrue("save moved while scrolling: $beforeSave -> $afterSave", kotlin.math.abs(beforeSave.top - afterSave.top) < 1f)
        assertTrue("touch target >=48dp", beforeBack.width / density >= 47.5f)
        assertEquals(beforeBack.top, beforeSave.top, 2f)
    }

    @Test fun narrowLargeFontSubscriptionsMovesSecondaryActionsIntoMoreMenu() {
        rule.setContent {
            Host {
                DeviceConfigurationOverride(
                    DeviceConfigurationOverride.ForcedSize(DpSize(360.dp, 640.dp)) then
                        DeviceConfigurationOverride.FontScale(2f)
                ) {
                    SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
                        Page("subscriptions")
                    }
                }
            }
        }
        rule.waitForIdle()
        // Primary add stays visible; secondary search/filter/more are collapsed into one More button.
        rule.onNodeWithContentDescription("新建订阅").assertIsDisplayed().assertHasClickAction()
        rule.onNodeWithContentDescription("更多操作").assertIsDisplayed().assertHasClickAction()
        val filterNodes = rule.onAllNodesWithContentDescription("筛选").fetchSemanticsNodes()
        assertTrue("secondary filter must be collapsed in compact/2x header", filterNodes.isEmpty())
        rule.onNodeWithContentDescription("更多操作").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("筛选").assertIsDisplayed()
        // Search moved to the dock inline/detached key (v1.1.0 parity); it is not a header overflow item.
        rule.onNodeWithText("搜索").assertDoesNotExist()
    }
}
