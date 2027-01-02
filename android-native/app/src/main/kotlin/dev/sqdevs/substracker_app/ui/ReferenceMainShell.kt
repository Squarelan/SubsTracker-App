package dev.sqdevs.substracker_app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.automirrored.rounded.ViewSidebar
import androidx.compose.material.icons.rounded.BarChart
import androidx.compose.material.icons.rounded.Dns
import androidx.compose.material.icons.rounded.Layers
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.SaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.EmptyState
import dev.sqdevs.substracker.design.components.ReferenceHairline
import dev.sqdevs.substracker.design.components.ReferenceSection
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.LocalAppChromeHost
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalChromeBackdropSource
import dev.sqdevs.substracker.design.glass.LocalDebugWindowWidthDp
import dev.sqdevs.substracker.design.glass.LocalDockCollapse
import dev.sqdevs.substracker.design.glass.LocalFoldInfo
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.LocalGlassForegroundDark
import dev.sqdevs.substracker.design.glass.LocalMiuixBackdrop
import dev.sqdevs.substracker.design.glass.LocalNavigationPreferences
import dev.sqdevs.substracker.design.glass.ReferenceWorkspace
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.glass.isMiuixLiquidGlassRuntimeAvailable
import dev.sqdevs.substracker.design.glass.rememberGlassBackdropSource
import top.yukonga.miuix.kmp.blur.layerBackdrop
import top.yukonga.miuix.kmp.blur.rememberLayerBackdrop
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.SafeConfig
import dev.sqdevs.substracker.domain.model.Subscription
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
import dev.sqdevs.substracker_app.AppUiState
import dev.sqdevs.substracker_app.AppViewModel
import dev.sqdevs.substracker_app.BuildConfig
import dev.sqdevs.substracker_app.LoginPrefill
import dev.sqdevs.substracker_app.SubsTrackerApplication
import dev.sqdevs.substracker_app.activeProfile
import dev.sqdevs.substracker_app.displayName
import dev.sqdevs.substracker_app.platform.UpdateApkVerifier

/**
 * 1:1 iPhone & iPadOS adaptive shell (`IOS_PARITY` mode only).
 * Uses `ReferenceWorkspace.resolveWithFold` to project 1 / 2 / 3 columns purely from
 * available width, font scale, and fold posture over the single `AppNavigator` state.
 */
@Composable
fun ReferenceMainShell(
    state: AppUiState,
    vm: AppViewModel,
    nav: AppNavigator,
    stateHolder: SaveableStateHolder,
    actions: SubscriptionActions,
    timezone: String,
    subscriptions: List<Subscription>,
    categories: List<String>,
    config: SafeConfig,
    serverName: String,
) {
    val context = LocalContext.current
    val app = context.applicationContext as SubsTrackerApplication
    val capability = state.bootstrap?.subscriptionModesCapability
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    val density = LocalDensity.current
    val largeFont = density.fontScale >= 1.5f
    val fold = LocalFoldInfo.current

    // iOS-semantic vector icons (stacked cards, ascending bars, bullet list, gear)
    val tabIcons = mapOf(
        DockId.SUBSCRIPTIONS to Icons.Rounded.Layers,
        DockId.DASHBOARD to Icons.Rounded.BarChart,
        DockId.LOGS to Icons.AutoMirrored.Rounded.FormatListBulleted,
        DockId.SETTINGS to Icons.Rounded.Settings,
    )
    val dockItems = state.navPrefs.visibleOrder.map { id ->
        DockItem(id, state.navPrefs.labelFor(id), tabIcons.getValue(id))
    }
    val selectedIdx = dockItems.indexOfFirst { it.id == nav.currentTab }
    var overlaySidebarOpen by remember { mutableStateOf(false) }
    var channelDirty by remember { mutableStateOf(false) }
    var pendingChannelGuardAction by remember { mutableStateOf<(() -> Unit)?>(null) }
    fun guardChannelLeave(action: () -> Unit) {
        if (channelDirty && nav.currentTab == DockId.SETTINGS && nav.selectedSettingsSection == "channels") {
            pendingChannelGuardAction = action
        } else action()
    }
    val chrome = ShellChrome(
        dockItems = dockItems,
        selectedDockIndex = selectedIdx,
        prefs = state.navPrefs,
        glassEnabled = state.glassEnabled,
        reduceMotion = state.reduceMotion,
        scrollToTopTick = nav.scrollToTopTick,
        onDockSelect = { idx -> dockItems.getOrNull(idx)?.let { guardChannelLeave { nav.selectTab(it.id) } } },
        onDockReselect = { idx -> dockItems.getOrNull(idx)?.let { guardChannelLeave { nav.reselectTab(it.id) } } },
    )
    val dockCollapseState = remember { mutableFloatStateOf(0f) }
    val dockEnvironment = remember(state.glassEnabled, state.reduceMotion, state.themeMode, state.themePreset) {
        detectGlassEnvironment(context, state.glassEnabled, state.reduceMotion)
    }
    val dockSource = rememberGlassBackdropSource(state.glassEnabled && !state.reduceMotion, dockEnvironment.tier)

    @Composable
    fun SidebarButton(onClick: () -> Unit) {
        Box(
            Modifier.size(44.dp).clip(CircleShape)
                .background(if (AppTheme.isDark) Color(0xCC2C2C2E) else Color(0xE6FFFFFF))
                .clickable(role = Role.Button, onClick = onClick)
                .semantics { contentDescription = "工作区侧栏" }
                .testTag("iosref-sidebar-toggle"),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.AutoMirrored.Rounded.ViewSidebar, "工作区侧栏", tint = palette.label, modifier = Modifier.size(20.dp))
        }
    }

    @Composable
    fun WorkspaceSidebar(
        widthDp: Int,
        onClose: () -> Unit,
    ) {
        val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
        Column(
            Modifier.width(widthDp.dp).fillMaxHeight()
                .background(if (AppTheme.isDark) Color(0xFF141416) else Color(0xFFF6F6FA))
                .padding(top = statusTop + 8.dp, bottom = navBottom + 12.dp, start = 12.dp, end = 12.dp)
                .verticalScroll(rememberScrollState()),
        ) {
            Row(
                Modifier.fillMaxWidth().height(48.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text("SubsTracker", color = palette.label, fontSize = 18.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                SidebarButton(onClick = onClose)
            }
            Spacer(Modifier.height(10.dp))
            Text("工作区", color = palette.secondaryLabel, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 8.dp, bottom = 6.dp))
            dockItems.forEach { item ->
                val isSelected = item.id == nav.currentTab
                Row(
                    Modifier.fillMaxWidth()
                        .padding(horizontal = IosReferenceTokens.SidebarCapsuleInsetH, vertical = IosReferenceTokens.SidebarCapsuleInsetV)
                        .clip(CircleShape)
                        .background(if (isSelected) palette.sidebarSelectedFill else Color.Transparent)
                        .selectable(selected = isSelected, role = Role.Tab) {
                            guardChannelLeave {
                                if (isSelected) nav.reselectTab(item.id) else nav.selectTab(item.id)
                                overlaySidebarOpen = false
                            }
                        }
                        .padding(horizontal = 12.dp, vertical = 11.dp)
                        .testTag("sidebar_tab_${item.id.wire}"),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(item.icon, null, tint = if (isSelected) palette.accent else palette.label, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(12.dp))
                    Text(
                        item.label,
                        color = if (isSelected) palette.accent else palette.label,
                        fontSize = 15.sp,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            Spacer(Modifier.height(24.dp))
            Text("当前实例", color = palette.secondaryLabel, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 8.dp, bottom = 6.dp))
            val profile = state.activeProfile()
            val pName = profile?.name?.trim().orEmpty().ifBlank { serverName }
            val host = profile?.baseUrl?.removePrefix("https://")?.removePrefix("http://")?.trimEnd('/').orEmpty()
            Row(
                Modifier.fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(palette.groupedSurface)
                    .clickable { vm.showLogin(); overlaySidebarOpen = false }
                    .padding(horizontal = 12.dp, vertical = 10.dp)
                    .testTag("sidebar_server_picker_button"),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Rounded.Dns, null, tint = palette.accent, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(pName, color = palette.label, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (host.isNotBlank() && !pName.equals(host, ignoreCase = true)) {
                        Text(host, color = palette.secondaryLabel, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
    }

    @Composable
    fun RightPanePlaceholder(title: String, message: String) {
        ScreenScaffold(
            title = title, subtitle = null, collapse = 1f, largeTitle = false,
            glassEnabled = state.glassEnabled, reduceMotion = state.reduceMotion,
            showDock = false, navPrefs = state.navPrefs,
        ) { padding ->
            Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                EmptyState(title, message)
            }
        }
    }

    @Composable
    fun SubscriptionDetailHost(
        id: String?,
        showBack: Boolean,
        showDock: Boolean,
        onBackOverride: (() -> Unit)? = null,
    ) {
        val sub = id?.let { targetId -> subscriptions.firstOrNull { it.id == targetId } }
        if (id == null) {
            RightPanePlaceholder("选择一项订阅", "点选左侧订阅查看详情、续订或管理提醒规则。")
        } else {
            val backAction: () -> Unit = onBackOverride ?: { nav.pop() }
            SubscriptionDetailScreen(
                subscriptionId = id, sub = sub, serverName = serverName, timezone = timezone,
                chrome = chrome, actions = actions,
                onBack = backAction,
                onEdit = { nav.push(AppRoute.SubscriptionEdit(it.id)) },
                onRefresh = { vm.refreshDetail(id) },
                onDeleted = {
                    if (nav.selectedSubscriptionId == id) nav.selectSubscriptionInSplit(null)
                    backAction()
                },
                showBack = showBack,
                showDockInDetail = showDock,
            )
        }
    }

    @Composable
    fun SettingsDetailHost(section: String) {
        when (section) {
            "account" -> AccountScreen(
                username = state.activeProfile()?.username ?: "",
                lockEnabled = state.lockPolicy.lockEnabled,
                credentialAvailable = state.lockPolicy.credentialAvailable,
                lockToggleBusy = state.lockToggleBusy,
                chrome = chrome, onBack = { nav.pop() },
                onChangeCredentials = { u, p, cb -> vm.changeCredentials(u, p) { ok, msg -> cb(ok, msg) } },
                onToggleLock = { vm.requestLockEnabled(it) },
            )
            "schedule" -> ScheduleScreen(
                timezone = config.timezone,
                notificationHours = config.notificationHours,
                notifyEveryAllowedHour = config.notifyEveryAllowedHour,
                chrome = chrome, onBack = { nav.pop() },
                onSave = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "时区与时段已保存" else "保存失败") } },
            )
            "channels" -> {
                val cid = nav.selectedChannelId
                if (cid.isNullOrBlank()) {
                    RightPanePlaceholder("选择通知渠道", "从左侧列表选择一个渠道进行配置或测试发送。")
                } else {
                    ChannelDetailScreen(
                        channelId = cid, config = config, serverName = serverName, chrome = chrome,
                        onBack = { guardChannelLeave { nav.selectedChannelId = null } },
                        onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "渠道配置已保存" else "保存失败") } },
                        onTest = { type, overrides, cb -> vm.testChannel(type, overrides) { ok, msg -> cb(ok, msg) } },
                        onDirtyChange = { channelDirty = it },
                    )
                }
            }
            "local-notify" -> LocalNotifyScreen(
                permissionState = state.permissionState, schedulerStatus = state.schedulerStatus,
                lockEnabled = state.lockPolicy.lockEnabled, serverName = serverName, chrome = chrome,
                onBack = { nav.pop() },
                onRefresh = { vm.refreshPermissionState(); vm.reconcileScheduler() },
                onReconcile = { vm.reconcileScheduler() },
                onOpenNotificationSettings = { vm.openNotificationSettings() },
                onOpenExactAlarmSettings = { vm.openExactAlarmSettings() },
                onOpenBatterySettings = { vm.openBatterySettings() },
                onSendTestNotification = { vm.sendTestNotification() },
                onRefreshWidget = { vm.refreshWidget() },
            )
            "appearance" -> AppearanceScreen(
                navPrefs = state.navPrefs, themePreset = state.themePreset, themeMode = state.themeMode,
                glassEnabled = state.glassEnabled, reduceMotion = state.reduceMotion,
                savedPreset = state.savedNavPreset, savedPresetName = state.savedNavPresetName,
                chrome = chrome, onBack = { nav.pop() },
                onApply = { navp, preset, mode, glass, reduce ->
                    vm.applyNavigation(navp); vm.setTheme(preset, mode, glass, reduce); vm.showSnackbar("外观与导航已应用")
                },
                onSavePreset = { p, n -> vm.saveNavPresetWithName(p, n) },
                onDeletePreset = { vm.deleteNavPreset() },
            )
            "mcp" -> McpScreen(
                config = config, baseUrl = state.activeProfile()?.baseUrl ?: "", serverName = serverName,
                chrome = chrome, onBack = { nav.pop() },
                onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "配置已保存" else "保存失败") } },
            )
            "backup" -> BackupScreen(
                serverId = state.activeServerId ?: "", serverName = serverName, config = config,
                chrome = chrome, onBack = { nav.pop() },
                onExport = { includeSecrets, cb -> vm.exportBackup(includeSecrets) { cb(it) } },
                onImport = { text, mode, inc, cb -> vm.importBackup(text, mode, inc) { ok, msg -> cb(ok, msg) } },
            )
            "history" -> SubscriptionHistoryScreen(
                stateName = "trashed", serverName = serverName, timezone = timezone, chrome = chrome,
                onBack = { nav.pop() },
                load = { seg, cursor, q, cb -> vm.loadHistory(seg, cursor, q, cb) },
                onRestore = { id, rev, cb -> vm.restoreFromHistory(id, rev) { ok, msg -> cb(ok, msg) } },
            )
            "update" -> UpdateScreen(
                currentVersion = BuildConfig.VERSION_NAME, currentBuild = BuildConfig.VERSION_CODE,
                serverVersion = state.serverVersion, update = state.update, chrome = chrome,
                onBack = { nav.pop() },
                onCheck = { vm.checkForUpdate(it) },
                onIgnore = { vm.ignoreUpdate(it) },
                onDownload = { name, url, checksumUrl -> vm.downloadUpdate(name, url, checksumUrl) },
                onInstall = { path, cb ->
                    val res = UpdateApkVerifier.verify(app, path)
                    if (res.ok) { vm.installDownloadedUpdate(); cb(true, null) } else cb(false, res.reason)
                },
            )
            "glass-lab" -> GlassLabScreen(chrome = chrome, onBack = { nav.pop() })
            else -> RightPanePlaceholder("设置", "从左侧选择一项设置。")
        }
    }

    CompositionLocalProvider(
        LocalAppChromeHost provides true,
        LocalChromeBackdropSource provides dockSource,
        LocalNavigationPreferences provides state.navPrefs,
        LocalDockCollapse provides dockCollapseState,
        LocalGlassEnvironment provides dockEnvironment,
        LocalGlassForegroundDark provides !AppTheme.isDark,
    ) {
        BoxWithConstraints(
            Modifier.fillMaxSize().background(if (LocalDebugWindowWidthDp.current != null) Color(0xFFD1D1D6) else palette.groupedBackground),
            contentAlignment = Alignment.Center,
        ) {
            val debugW = LocalDebugWindowWidthDp.current
            val wDp = debugW?.coerceAtMost(maxWidth.value.toInt()) ?: maxWidth.value.toInt()
            val rootModifier = if (debugW != null) Modifier.width(wDp.dp).fillMaxHeight().background(palette.groupedBackground) else Modifier.fillMaxSize()
            Box(rootModifier) {
            val metrics = ReferenceWorkspace.resolveWithFold(wDp, fold, large = largeFont)
            val cols = metrics.columns
            val route = nav.currentRoute
            val showPersistentSidebar = cols.count == 3 && nav.sidebarVisibleIntent
            val showSidebarToggle = !showPersistentSidebar && cols.count >= 2
            val leadingToggle: (@Composable () -> Unit)? = if (showSidebarToggle) {
                {
                    SidebarButton {
                        if (cols.count == 3) nav.sidebarVisibleIntent = true
                        else overlaySidebarOpen = true
                    }
                }
            } else null

            val isModalFormRoute = route is AppRoute.SubscriptionNew ||
                route is AppRoute.SubscriptionEdit || route is AppRoute.SubscriptionClone

            if (cols.count == 1) {
                val showingProjectedDetail = route == AppRoute.Subscriptions && nav.selectedSubscriptionId != null
                if (showingProjectedDetail) {
                    BackHandler(enabled = true) { nav.selectSubscriptionInSplit(null) }
                }
                val showPhoneDock = route == AppRoute.Subscriptions || route == AppRoute.Dashboard ||
                    route == AppRoute.Logs || route == AppRoute.Settings || route is AppRoute.SubscriptionDetail
                val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
                val enableMiuixLiquidDock = isMiuixLiquidGlassRuntimeAvailable() &&
                    dockEnvironment.tier.allowsRefraction &&
                    state.glassEnabled &&
                    !state.reduceMotion
                val miuixBackdrop = if (enableMiuixLiquidDock) {
                    rememberLayerBackdrop {
                        drawRect(palette.groupedBackground)
                        drawContent()
                    }
                } else null
                Box(Modifier.fillMaxSize()) {
                    val saveKey = (state.activeServerId ?: "") + ":iosref:" + route.key + (if (showingProjectedDetail) ":sel" else "")
                    Box(Modifier.fillMaxSize().then(if (miuixBackdrop != null) Modifier.layerBackdrop(miuixBackdrop) else Modifier)) {
                    stateHolder.SaveableStateProvider(saveKey) {
                        when {
                            showingProjectedDetail -> SubscriptionDetailHost(
                                id = nav.selectedSubscriptionId,
                                showBack = true,
                                showDock = true,
                                onBackOverride = { nav.selectSubscriptionInSplit(null) },
                            )
                            route == AppRoute.Subscriptions -> SubscriptionsScreen(
                                subscriptions = subscriptions, categories = categories, timezone = timezone,
                                serverName = serverName, lastSyncAt = state.lastSyncAt, syncing = state.syncing,
                                offline = state.offline, syncError = state.syncError, chrome = chrome, actions = actions,
                                onRefresh = { vm.refreshAll() }, onAdd = { nav.push(AppRoute.SubscriptionNew) },
                                onOpen = { id -> nav.selectSubscriptionInSplit(id) },
                                onOpenServers = { vm.showLogin() },
                                onOpenHistory = { nav.push(AppRoute.History(it)) },
                                hiddenTabs = DockId.canonicalOrder.filter { it in state.navPrefs.hidden },
                                onOpenHiddenTab = { nav.openHiddenTab(it) },
                                showDock = true,
                                selectedId = nav.selectedSubscriptionId,
                                searchRequestTick = nav.searchRequestTick,
                                onSearchRequestConsumed = { nav.clearSearchRequest() },
                            )
                            route is AppRoute.SubscriptionDetail -> SubscriptionDetailHost(
                                id = route.id, showBack = true, showDock = true,
                            )
                            route == AppRoute.Dashboard -> DashboardScreen(
                                stats = state.dashboard, loading = state.dashboardLoading, error = state.dashboardError,
                                timezone = timezone, serverName = serverName, subscriptions = subscriptions, chrome = chrome,
                                onRefresh = { vm.refreshDashboard() },
                                onOpenSubscription = { nav.push(AppRoute.SubscriptionDetail(it)) },
                                showDock = true,
                            )
                            route == AppRoute.Logs -> LogsScreen(
                                serverName = serverName, timezone = timezone, chrome = chrome,
                                loadNotify = { subId, channel, status, cursor, cb -> vm.loadNotifyLogs(subId, channel, status, cursor, cb) },
                                loadScheduler = { cb -> vm.loadSchedulerLogs(cb) },
                                showDock = true,
                            )
                            route == AppRoute.Settings -> SettingsHomeScreen(
                                profiles = state.profiles, activeServerId = state.activeServerId,
                                activeName = serverName, activeBaseUrl = state.activeProfile()?.baseUrl ?: "",
                                activeUsername = state.activeProfile()?.username ?: "",
                                lastSyncAt = state.lastSyncAt, syncing = state.syncing, offline = state.offline,
                                serverVersion = state.serverVersion, appVersion = BuildConfig.VERSION_NAME,
                                lockEnabled = state.lockPolicy.lockEnabled,
                                updateAvailable = state.update.info?.hasUpdate == true && state.update.ignoredVersion != state.update.info?.latestVersion,
                                chrome = chrome, onRefresh = { vm.refreshAll() },
                                onAddInstance = { vm.showLogin(LoginPrefill(null, "", "", "", false, true)) },
                                onSwitchInstance = { vm.switchServer(it) },
                                onEditInstance = { p -> vm.showLogin(LoginPrefill(p.id, p.name, p.baseUrl, p.username, true, true)) },
                                onRemoveInstance = { vm.removeProfile(it.id) },
                                onOpenAccount = { nav.push(AppRoute.Account) },
                                onOpenSchedule = { nav.push(AppRoute.Schedule) },
                                onOpenChannels = { nav.push(AppRoute.Channels) },
                                onOpenMcp = { nav.push(AppRoute.Mcp) },
                                onOpenBackup = { nav.push(AppRoute.Backup) },
                                onOpenLocalNotify = { nav.push(AppRoute.LocalNotify) },
                                onOpenArchivedTrash = { nav.push(AppRoute.History("trashed")) },
                                onOpenAppearance = { nav.push(AppRoute.Appearance) },
                                onOpenUpdate = { nav.push(AppRoute.Update) },
                                onOpenGlassLab = { nav.push(AppRoute.GlassLab) },
                                onLogout = { vm.logoutCurrent() }, onLogoutAll = { vm.logoutAll() },
                                onOpenQaComparison = if (QaFeatureEntry.isAvailable) {
                                    { QaFeatureEntry.openComparison(context, state.lastSessionDiagnostic) }
                                } else null,
                                qaBuildTag = QaFeatureEntry.buildTag,
                                showDock = true,
                                isDefaultPassword = config.isDefaultPassword,
                                enabledNotifierCount = config.enabledNotifiers.size,
                            )
                            route is AppRoute.History -> SubscriptionHistoryScreen(
                                stateName = route.stateName, serverName = serverName, timezone = timezone, chrome = chrome,
                                onBack = { nav.pop() },
                                load = { seg, cursor, q, cb -> vm.loadHistory(seg, cursor, q, cb) },
                                onRestore = { id, rev, cb -> vm.restoreFromHistory(id, rev) { ok, msg -> cb(ok, msg) } },
                            )
                            route == AppRoute.Account -> SettingsDetailHost("account")
                            route == AppRoute.Schedule -> SettingsDetailHost("schedule")
                            route == AppRoute.Channels -> ChannelsScreen(
                                config = config, serverName = serverName, chrome = chrome, onBack = { nav.pop() },
                                onOpenChannel = { nav.push(AppRoute.ChannelDetail(it)) },
                                onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "配置已保存" else "保存失败") } },
                            )
                            route is AppRoute.ChannelDetail -> ChannelDetailScreen(
                                channelId = route.id, config = config, serverName = serverName, chrome = chrome,
                                onBack = { nav.pop() },
                                onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "渠道配置已保存" else "保存失败") } },
                                onTest = { type, overrides, cb -> vm.testChannel(type, overrides) { ok, msg -> cb(ok, msg) } },
                            )
                            route == AppRoute.Mcp -> SettingsDetailHost("mcp")
                            route == AppRoute.Backup -> SettingsDetailHost("backup")
                            route == AppRoute.LocalNotify -> SettingsDetailHost("local-notify")
                            route == AppRoute.Appearance -> SettingsDetailHost("appearance")
                            route == AppRoute.Update -> SettingsDetailHost("update")
                            route == AppRoute.GlassLab -> SettingsDetailHost("glass-lab")
                            route == AppRoute.SubscriptionNew -> SubscriptionFormScreen(
                                editingId = null, existing = null, cloneSource = null, categories = categories,
                                timezone = timezone, capability = capability, chrome = chrome,
                                onBack = { nav.pop() },
                                onSaved = { s, warning ->
                                    vm.showSnackbar(warning ?: "订阅已创建")
                                    s?.id?.let { nav.selectSubscriptionInSplit(it) }
                                    nav.pop()
                                },
                                onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                                onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                                onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                                serverId = state.activeServerId ?: "",
                            )
                            route is AppRoute.SubscriptionEdit -> {
                                val sub = subscriptions.firstOrNull { it.id == route.id }
                                SubscriptionFormScreen(
                                    editingId = route.id, existing = sub, cloneSource = null, categories = categories,
                                    timezone = timezone, capability = capability, chrome = chrome,
                                    onBack = { nav.pop() },
                                    onSaved = { _, warning -> vm.showSnackbar(warning ?: "订阅已保存"); nav.pop() },
                                    onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                                    onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                                    onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                                    serverId = state.activeServerId ?: "",
                                )
                            }
                            route is AppRoute.SubscriptionClone -> {
                                val src = subscriptions.firstOrNull { it.id == route.id }
                                SubscriptionFormScreen(
                                    editingId = null, existing = null, cloneSource = src, categories = categories,
                                    timezone = timezone, capability = capability, chrome = chrome,
                                    onBack = { nav.pop() },
                                    onSaved = { s, warning ->
                                        vm.showSnackbar(warning ?: "副本已创建")
                                        s?.id?.let { nav.selectSubscriptionInSplit(it) }
                                        nav.pop()
                                    },
                                    onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                                    onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                                    onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                                    serverId = state.activeServerId ?: "",
                                )
                            }
                            else -> Unit
                        }
                    }
                    }
                    if (showPhoneDock) {
                        Box(
                            Modifier.align(Alignment.BottomCenter)
                                .padding(bottom = navBottom + if (state.navPrefs.floating) state.navPrefs.bottomGap.dp else 0.dp)
                        ) {
                            CompositionLocalProvider(
                                LocalBackdropSource provides dockSource,
                                LocalMiuixBackdrop provides miuixBackdrop,
                            ) {
                                LiquidDock(
                                    items = dockItems,
                                    selectedIndex = selectedIdx,
                                    onSelect = { idx -> dockItems.getOrNull(idx)?.let { nav.selectTab(it.id) } },
                                    onReselect = { idx -> dockItems.getOrNull(idx)?.let { nav.reselectTab(it.id) } },
                                    prefs = state.navPrefs,
                                    searchPlacement = state.navPrefs.search,
                                    onSearch = { nav.requestSearch() },
                                )
                            }
                        }
                    }
                }
            } else {
                // TWO-COLUMN (P03, P18) OR THREE-COLUMN (P01, P02, P07, P09, P20, P21)
                val railW = if (showPersistentSidebar) cols.rail.coerceAtLeast(220) else 0
                val splitListW = if (cols.list > 0) cols.list else 360
                Row(Modifier.fillMaxSize()) {
                    if (showPersistentSidebar) {
                        WorkspaceSidebar(widthDp = railW, onClose = { nav.sidebarVisibleIntent = false })
                        Box(Modifier.width(1.dp).fillMaxHeight().background(palette.separator))
                    }
                    when (nav.currentTab) {
                        DockId.DASHBOARD -> {
                            // P07/P08: Dashboard uses full canvas with NO empty middle column.
                            Box(Modifier.weight(1f).fillMaxHeight()) {
                                val dashDetail = route as? AppRoute.SubscriptionDetail
                                if (dashDetail != null) {
                                    SubscriptionDetailHost(id = dashDetail.id, showBack = true, showDock = false)
                                } else {
                                    DashboardScreen(
                                        stats = state.dashboard, loading = state.dashboardLoading, error = state.dashboardError,
                                        timezone = timezone, serverName = serverName, subscriptions = subscriptions, chrome = chrome,
                                        onRefresh = { vm.refreshDashboard() },
                                        onOpenSubscription = { nav.push(AppRoute.SubscriptionDetail(it)) },
                                        leadingNavigationIcon = leadingToggle,
                                        showDock = false,
                                    )
                                }
                            }
                        }
                        DockId.LOGS -> {
                            // P09-P11: Split list + detail inside LogsScreen.
                            Box(Modifier.weight(1f).fillMaxHeight()) {
                                LogsScreen(
                                    serverName = serverName, timezone = timezone, chrome = chrome,
                                    loadNotify = { subId, channel, status, cursor, cb -> vm.loadNotifyLogs(subId, channel, status, cursor, cb) },
                                    loadScheduler = { cb -> vm.loadSchedulerLogs(cb) },
                                    leadingNavigationIcon = leadingToggle,
                                    showDock = false,
                                    splitModeOverride = true,
                                    selectedNotifyId = nav.selectedNotifyLogId,
                                    selectedSchedulerId = nav.selectedSchedulerLogId,
                                    onSelectNotifyId = { nav.selectedNotifyLogId = it },
                                    onSelectSchedulerId = { nav.selectedSchedulerLogId = it },
                                )
                            }
                        }
                        DockId.SETTINGS -> {
                            // P20/P21: Middle column = settings directory OR channels list with back button.
                            Box(Modifier.width(splitListW.dp).fillMaxHeight()) {
                                if (nav.inChannelsSublist) {
                                    ChannelsScreen(
                                        config = config, serverName = serverName, chrome = chrome,
                                        onBack = { guardChannelLeave { nav.inChannelsSublist = false; nav.selectedChannelId = null } },
                                        onOpenChannel = { cid -> guardChannelLeave { nav.selectedChannelId = cid } },
                                        onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "配置已保存" else "保存失败") } },
                                    )
                                } else {
                                    SettingsHomeScreen(
                                        profiles = state.profiles, activeServerId = state.activeServerId,
                                        activeName = serverName, activeBaseUrl = state.activeProfile()?.baseUrl ?: "",
                                        activeUsername = state.activeProfile()?.username ?: "",
                                        lastSyncAt = state.lastSyncAt, syncing = state.syncing, offline = state.offline,
                                        serverVersion = state.serverVersion, appVersion = BuildConfig.VERSION_NAME,
                                        lockEnabled = state.lockPolicy.lockEnabled,
                                        updateAvailable = state.update.info?.hasUpdate == true && state.update.ignoredVersion != state.update.info?.latestVersion,
                                        chrome = chrome, onRefresh = { vm.refreshAll() },
                                        onAddInstance = { vm.showLogin(LoginPrefill(null, "", "", "", false, true)) },
                                        onSwitchInstance = { vm.switchServer(it) },
                                        onEditInstance = { p -> vm.showLogin(LoginPrefill(p.id, p.name, p.baseUrl, p.username, true, true)) },
                                        onRemoveInstance = { vm.removeProfile(it.id) },
                                        onOpenAccount = { nav.selectedSettingsSection = "account" },
                                        onOpenSchedule = { nav.selectedSettingsSection = "schedule" },
                                        onOpenChannels = { nav.selectedSettingsSection = "channels"; nav.inChannelsSublist = true },
                                        onOpenMcp = { nav.selectedSettingsSection = "mcp" },
                                        onOpenBackup = { nav.selectedSettingsSection = "backup" },
                                        onOpenLocalNotify = { nav.selectedSettingsSection = "local-notify" },
                                        onOpenArchivedTrash = { nav.selectedSettingsSection = "history" },
                                        onOpenAppearance = { nav.selectedSettingsSection = "appearance" },
                                        onOpenUpdate = { nav.selectedSettingsSection = "update" },
                                        onOpenGlassLab = { nav.selectedSettingsSection = "glass-lab" },
                                        onLogout = { vm.logoutCurrent() }, onLogoutAll = { vm.logoutAll() },
                                        onOpenQaComparison = if (QaFeatureEntry.isAvailable) {
                                            { QaFeatureEntry.openComparison(context, state.lastSessionDiagnostic) }
                                        } else null,
                                        qaBuildTag = QaFeatureEntry.buildTag,
                                        leadingNavigationIcon = leadingToggle,
                                        showDock = false,
                                        isDefaultPassword = config.isDefaultPassword,
                                        enabledNotifierCount = config.enabledNotifiers.size,
                                        selectedSection = nav.selectedSettingsSection,
                                    )
                                }
                            }
                            Box(Modifier.width(1.dp).fillMaxHeight().background(palette.separator))
                            Box(Modifier.weight(1f).fillMaxHeight()) {
                                SettingsDetailHost(nav.selectedSettingsSection)
                            }
                        }
                        DockId.SUBSCRIPTIONS -> {
                            // P01-P05, P12-P19, P22: Middle list + Right detail (pure projection of selectedSubscriptionId).
                            val activeSubId = nav.selectedSubscriptionId
                            Box(Modifier.width(splitListW.dp).fillMaxHeight()) {
                                SubscriptionsScreen(
                                    subscriptions = subscriptions, categories = categories, timezone = timezone,
                                    serverName = serverName, lastSyncAt = state.lastSyncAt, syncing = state.syncing,
                                    offline = state.offline, syncError = state.syncError, chrome = chrome, actions = actions,
                                    onRefresh = { vm.refreshAll() }, onAdd = { nav.push(AppRoute.SubscriptionNew) },
                                    onOpen = { id -> nav.selectSubscriptionInSplit(id) },
                                    onOpenServers = { vm.showLogin() },
                                    onOpenHistory = { nav.push(AppRoute.History(it)) },
                                    hiddenTabs = DockId.canonicalOrder.filter { it in state.navPrefs.hidden },
                                    onOpenHiddenTab = { nav.openHiddenTab(it) },
                                    showDock = false,
                                    selectedId = activeSubId,
                                    searchRequestTick = nav.searchRequestTick,
                                    onSearchRequestConsumed = { nav.clearSearchRequest() },
                                    leadingNavigationIcon = leadingToggle,
                                    allowTwoLineTitle = true,
                                )
                            }
                            Box(Modifier.width(1.dp).fillMaxHeight().background(palette.separator))
                            Box(Modifier.weight(1f).fillMaxHeight()) {
                                SubscriptionDetailHost(id = activeSubId, showBack = false, showDock = false)
                            }
                        }
                    }
                }
            }

            // Centered modal sheet for Create / Edit / Clone on wide split windows (P12/P13)
            if (cols.count >= 2 && isModalFormRoute) {
                Box(
                    Modifier.fillMaxSize().background(Color.Black.copy(alpha = if (AppTheme.isDark) 0.56f else 0.34f))
                        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = { nav.pop() }),
                    contentAlignment = Alignment.Center,
                ) {
                    val maxW = metrics.editorFormMaxWidth.dp
                    Box(
                        Modifier.padding(24.dp).width(maxW).fillMaxHeight(0.88f)
                            .clip(RoundedCornerShape(24.dp))
                            .background(palette.groupedBackground)
                            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = {}),
                    ) {
                        when (route) {
                            AppRoute.SubscriptionNew -> SubscriptionFormScreen(
                                editingId = null, existing = null, cloneSource = null, categories = categories,
                                timezone = timezone, capability = capability, chrome = chrome,
                                onBack = { nav.pop() },
                                onSaved = { s, warning ->
                                    vm.showSnackbar(warning ?: "订阅已创建")
                                    s?.id?.let { nav.selectSubscriptionInSplit(it) }
                                    nav.pop()
                                },
                                onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                                onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                                onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                                serverId = state.activeServerId ?: "",
                            )
                            is AppRoute.SubscriptionEdit -> {
                                val sub = subscriptions.firstOrNull { it.id == route.id }
                                SubscriptionFormScreen(
                                    editingId = route.id, existing = sub, cloneSource = null, categories = categories,
                                    timezone = timezone, capability = capability, chrome = chrome,
                                    onBack = { nav.pop() },
                                    onSaved = { _, warning -> vm.showSnackbar(warning ?: "订阅已保存"); nav.pop() },
                                    onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                                    onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                                    onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                                    serverId = state.activeServerId ?: "",
                                )
                            }
                            is AppRoute.SubscriptionClone -> {
                                val src = subscriptions.firstOrNull { it.id == route.id }
                                SubscriptionFormScreen(
                                    editingId = null, existing = null, cloneSource = src, categories = categories,
                                    timezone = timezone, capability = capability, chrome = chrome,
                                    onBack = { nav.pop() },
                                    onSaved = { s, warning ->
                                        vm.showSnackbar(warning ?: "副本已创建")
                                        s?.id?.let { nav.selectSubscriptionInSplit(it) }
                                        nav.pop()
                                    },
                                    onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                                    onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                                    onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                                    serverId = state.activeServerId ?: "",
                                )
                            }
                            else -> Unit
                        }
                    }
                }
            }

            // Overlay workspace sidebar for 2-column mode (P03/P18)
            if (overlaySidebarOpen && cols.count == 2) {
                Box(
                    Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.28f))
                        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, onClick = { overlaySidebarOpen = false }),
                ) {
                    WorkspaceSidebar(widthDp = 248, onClose = { overlaySidebarOpen = false })
                }
            }
            pendingChannelGuardAction?.let { pending ->
                AppDialog(
                    show = true,
                    title = "放弃未保存的渠道修改？",
                    summary = "当前渠道配置有未保存草稿。取消将保留当前选中项与已输入内容。",
                    confirmText = "放弃修改",
                    dismissText = "继续编辑",
                    destructive = true,
                    onConfirm = {
                        pendingChannelGuardAction = null
                        channelDirty = false
                        pending()
                    },
                    onDismiss = { pendingChannelGuardAction = null },
                )
            }
            }
        }
    }
}
