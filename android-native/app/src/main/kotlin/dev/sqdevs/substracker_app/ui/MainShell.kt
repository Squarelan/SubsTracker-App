package dev.sqdevs.substracker_app.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.key
import androidx.compose.runtime.saveable.SaveableStateHolder
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.IntOffset
import androidx.compose.foundation.layout.offset
import androidx.compose.material.icons.rounded.Search
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.EmptyState
import dev.sqdevs.substracker.design.components.GlassAction
import androidx.compose.material.icons.rounded.ArrowBack
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.logic.needsExpiredOnceReactivationConfirm
import dev.sqdevs.substracker.domain.model.SafeConfig
import dev.sqdevs.substracker.domain.port.ApiResult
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
import dev.sqdevs.substracker.design.glass.AdaptiveLayout
import dev.sqdevs.substracker.design.glass.FoldLayoutPolicy
import dev.sqdevs.substracker.design.glass.LocalFoldInfo
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalAppChromeHost
import dev.sqdevs.substracker.design.glass.LocalChromeBackdropSource
import dev.sqdevs.substracker.design.glass.LocalNavigationPreferences
import dev.sqdevs.substracker.design.glass.LocalDockCollapse
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.LocalGlassForegroundDark
import dev.sqdevs.substracker.design.glass.rememberReadabilityDark
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.glass.rememberGlassBackdropSource
import dev.sqdevs.substracker.design.glass.SideRail
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker_app.AppUiState
import dev.sqdevs.substracker_app.activeProfile
import kotlin.math.roundToInt
import dev.sqdevs.substracker_app.displayName
import dev.sqdevs.substracker_app.AppViewModel
import dev.sqdevs.substracker_app.BuildConfig
import dev.sqdevs.substracker_app.LoginPrefill
import dev.sqdevs.substracker_app.SubsTrackerApplication
import dev.sqdevs.substracker_app.platform.UpdateApkVerifier
import kotlinx.serialization.json.JsonObject

@Composable
fun MainShell(
    state: AppUiState,
    vm: AppViewModel,
    nav: AppNavigator,
    stateHolder: SaveableStateHolder,
) {
    val context = LocalContext.current
    val app = context.applicationContext as SubsTrackerApplication
    val timezone = state.bootstrap?.timezone?.takeIf { it.isNotBlank() }
        ?: state.dashboard?.timezone?.takeIf { it.isNotBlank() }
        ?: state.bootstrap?.safeConfig?.timezone?.takeIf { it.isNotBlank() }
        ?: "Asia/Shanghai"
    val subscriptions = state.bootstrap?.subscriptions ?: emptyList()
    val categories = state.bootstrap?.categories ?: emptyList()
    val capability = state.bootstrap?.subscriptionModesCapability
    val config = state.bootstrap?.safeConfig ?: SafeConfig(JsonObject(emptyMap()))
    val serverName = state.displayName()

    val visibleOrder = state.navPrefs.visibleOrder
    val icons = mapOf(
        DockId.SUBSCRIPTIONS to Icons.Rounded.Subscriptions,
        DockId.DASHBOARD to Icons.Rounded.Dashboard,
        DockId.LOGS to Icons.Rounded.Article,
        DockId.SETTINGS to Icons.Rounded.Settings,
    )
    val dockItems = visibleOrder.map { id -> DockItem(id, state.navPrefs.labelFor(id), icons.getValue(id)) }
    val selectedIdx = dockItems.indexOfFirst { it.id == nav.currentTab }
    val chrome = ShellChrome(
        dockItems = dockItems,
        selectedDockIndex = selectedIdx,
        prefs = state.navPrefs,
        glassEnabled = state.glassEnabled,
        reduceMotion = state.reduceMotion,
        scrollToTopTick = nav.scrollToTopTick,
        onDockSelect = { idx -> dockItems.getOrNull(idx)?.let { nav.selectTab(it.id) } },
        onDockReselect = { idx -> dockItems.getOrNull(idx)?.let { nav.reselectTab(it.id) } },
    )

    fun notify(msg: String?) { if (!msg.isNullOrBlank()) vm.showSnackbar(msg) }

    var pendingToggleConfirm by remember {
        mutableStateOf<Triple<dev.sqdevs.substracker.domain.model.Subscription, Boolean, (Boolean, String?) -> Unit>?>(null)
    }
    var subSearchActive by remember { mutableStateOf(false) }
    var searchRequestTick by remember { mutableIntStateOf(0) }
    var dockWindowRect by remember { mutableStateOf(android.graphics.Rect()) }
    fun doToggle(sub: dev.sqdevs.substracker.domain.model.Subscription, active: Boolean, deleteConfirmed: Boolean, cb: (Boolean, String?) -> Unit) {
        vm.toggleSubscription(sub.id, active, deleteConfirmed) { ok, msg ->
            vm.showSnackbar(msg ?: if (ok) (if (active) "已启用订阅" else "已停用订阅") else "状态切换失败")
            cb(ok, msg)
        }
    }
    val actions = SubscriptionActions(
        onEdit = { nav.push(AppRoute.SubscriptionEdit(it.id)) },
        onClone = { nav.push(AppRoute.SubscriptionClone(it.id)) },
        onDelete = { sub, cb ->
            vm.deleteSubscription(sub.id) { ok, msg ->
                if (ok) vm.showSnackbar("已删除「${sub.name}」") else vm.showSnackbar(msg ?: "删除失败")
                cb(ok, msg)
            }
        },
        onToggle = { sub, active, cb ->
            if (needsExpiredOnceReactivationConfirm(sub, active, timezone)) {
                pendingToggleConfirm = Triple(sub, active, cb)
            } else {
                doToggle(sub, active, false, cb)
            }
        },
        onRenew = { sub, req, cb ->
            vm.renew(sub.id, req.paymentDate, req.amount, req.multiplier, req.note) { ok, _, msg ->
                vm.showSnackbar(msg ?: if (ok) "续订成功，已读取服务端最新到期日" else "续订失败")
                cb(ok, msg)
            }
        },
        onTestNotify = { sub, cb ->
            vm.testNotify(sub.id) { ok, msg ->
                vm.showSnackbar(msg ?: if (ok) "测试通知已发送" else "测试发送失败")
                cb(ok, msg)
            }
        },
        onChangeIcon = { sub, pref, expected, cb ->
            vm.changeIcon(sub.id, pref, expected, onConflict = { conflict ->
                vm.showSnackbar("图标与远端版本冲突（revision ${conflict?.revision ?: "?"}），请选择采用远端或覆盖")
            }) { ok, msg -> notify(msg); cb(ok, msg) }
        },
        onResolveIcon = { sub, useRemote, local, server, cb ->
            vm.resolveIconConflict(sub.id, useRemote, local, server) { ok, msg ->
                vm.showSnackbar(msg ?: if (ok) "图标冲突已处理" else "处理图标冲突失败")
                cb(ok, msg)
            }
        },
        onUpdatePayment = { sub, paymentId, payload, cb ->
            vm.updatePayment(sub.id, paymentId, payload) { ok, msg ->
                vm.showSnackbar(msg ?: if (ok) "付款记录已更新" else "更新付款记录失败")
                cb(ok, msg)
            }
        },
        onDeletePayment = { sub, paymentId, cb ->
            vm.deletePayment(sub.id, paymentId) { ok, msg ->
                vm.showSnackbar(msg ?: if (ok) "付款记录已删除" else "删除付款记录失败")
                cb(ok, msg)
            }
        },
        onReplaceReminders = { sub, rules, cb ->
            vm.replaceReminders(sub.id, rules) { ok, list, msg ->
                vm.showSnackbar(msg ?: if (ok) "提醒规则已保存" else "保存提醒规则失败")
                cb(ok, list, msg)
            }
        },
        onAcknowledge = { sub, ruleId, cb ->
            vm.acknowledgeRule(sub.id, ruleId) { ok, msg ->
                vm.showSnackbar(msg ?: if (ok) "已确认提醒" else "确认失败")
                cb(ok, msg)
            }
        },
        onApplyPreset = { sub, cb ->
            vm.applyPresetReminders(sub.id) { ok, msg ->
                vm.showSnackbar(msg ?: if (ok) "已应用提醒预设" else "应用预设失败")
                cb(ok, msg)
            }
        },
        pendingIcons = state.pendingIcons,
        iconConflicts = state.iconConflicts,
    )

    if (LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY) {
        ReferenceMainShell(
            state = state,
            vm = vm,
            nav = nav,
            stateHolder = stateHolder,
            actions = actions,
            timezone = timezone,
            subscriptions = subscriptions,
            categories = categories,
            config = config,
            serverName = serverName,
        )
        pendingToggleConfirm?.let { (sub, active, cb) ->
            AppDialog(
                show = true, title = "重新启用已过期订阅？",
                summary = "「${sub.name}」是一次性订阅且到期动作设为自动删除，当前已过期（到期日 ${sub.expiryLabel}，时区 $timezone）。" +
                    "重新启用会让服务端按自动删除策略处理并进入回收站（保留 7 天，历史实付保留）。确认后才会发送 deleteConfirmed=true。",
                confirmText = "确认重新启用", dismissText = "取消", destructive = true,
                onConfirm = {
                    pendingToggleConfirm = null
                    doToggle(sub, active, true, cb)
                },
                onDismiss = { pendingToggleConfirm = null; cb(false, "已取消重新启用") },
            )
        }
        return
    }

    val route = nav.currentRoute
    fun isSubPaneRoute(r: AppRoute): Boolean =
        r is AppRoute.Subscriptions || r is AppRoute.SubscriptionDetail || r is AppRoute.SubscriptionNew ||
            r is AppRoute.SubscriptionEdit || r is AppRoute.SubscriptionClone
    fun isSettingsPaneRoute(r: AppRoute): Boolean = r == AppRoute.Channels || r is AppRoute.ChannelDetail

    @Composable
    fun SubscriptionPaneContent(r: AppRoute) {
        when (r) {
            is AppRoute.SubscriptionDetail -> {
                val sub = subscriptions.firstOrNull { it.id == r.id }
                SubscriptionDetailScreen(
                    subscriptionId = r.id, sub = sub, serverName = serverName, timezone = timezone,
                    chrome = chrome, actions = actions,
                    onBack = { nav.pop() }, onEdit = { nav.push(AppRoute.SubscriptionEdit(it.id)) },
                    onRefresh = { vm.refreshDetail(r.id) }, onDeleted = { nav.pop() },
                )
            }
            AppRoute.SubscriptionNew -> SubscriptionFormScreen(
                editingId = null, existing = null, cloneSource = null, categories = categories,
                timezone = timezone, capability = capability, chrome = chrome,
                onBack = { nav.pop() }, onSaved = { _, warning -> vm.showSnackbar(warning ?: "订阅已创建"); nav.pop() },
                onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
            )
            is AppRoute.SubscriptionEdit -> {
                val sub = subscriptions.firstOrNull { it.id == r.id }
                SubscriptionFormScreen(
                    editingId = r.id, existing = sub, cloneSource = null, categories = categories,
                    timezone = timezone, capability = capability, chrome = chrome,
                    onBack = { nav.pop() }, onSaved = { _, warning -> vm.showSnackbar(warning ?: "订阅已保存"); nav.pop() },
                    onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                    onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                    onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                    serverId = state.activeServerId ?: "",
                )
            }
            is AppRoute.SubscriptionClone -> {
                val src = subscriptions.firstOrNull { it.id == r.id }
                SubscriptionFormScreen(
                    editingId = null, existing = null, cloneSource = src, categories = categories,
                    timezone = timezone, capability = capability, chrome = chrome,
                    onBack = { nav.pop() }, onSaved = { _, warning -> vm.showSnackbar(warning ?: "副本已创建"); nav.pop() },
                    onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                    onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                    onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                    serverId = state.activeServerId ?: "",
                )
            }
            else -> ScreenScaffold(
                title = "订阅详情", subtitle = serverName, collapse = 1f, largeTitle = false,
                glassEnabled = state.glassEnabled, reduceMotion = state.reduceMotion,
                showDock = false, navPrefs = state.navPrefs,
            ) { padding ->
                Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                    EmptyState("选择左侧订阅查看详情", "平板双栏会保持同一选中 ID；返回仍回到订阅页。")
                }
            }
        }
    }

    @Composable
    fun SubscriptionsListPane(
        modifier: Modifier, showDock: Boolean, selectedId: String? = null,
        searchTick: Int = 0, onSearchActive: (Boolean) -> Unit = {},
    ) {
        Box(modifier) {
            SubscriptionsScreen(
                subscriptions = subscriptions, categories = categories, timezone = timezone,
                serverName = serverName, lastSyncAt = state.lastSyncAt, syncing = state.syncing,
                offline = state.offline, syncError = state.syncError, chrome = chrome, actions = actions,
                onRefresh = { vm.refreshAll() }, onAdd = { nav.push(AppRoute.SubscriptionNew) },
                onOpen = { nav.push(AppRoute.SubscriptionDetail(it)) },
                onOpenServers = { vm.showLogin() },
                onOpenHistory = { nav.push(AppRoute.History(it)) },
                hiddenTabs = dev.sqdevs.substracker.domain.model.DockId.canonicalOrder.filter { it in state.navPrefs.hidden },
                onOpenHiddenTab = { nav.openHiddenTab(it) },
                showDock = showDock,
                selectedId = selectedId,
                searchRequestTick = searchTick,
                onSearchActiveChange = onSearchActive,
            )
        }
    }

    @Composable
    fun ChannelsListPane(modifier: Modifier) {
        Box(modifier) {
            ChannelsScreen(
                config = config, serverName = serverName, chrome = chrome, onBack = { nav.pop() },
                onOpenChannel = { nav.push(AppRoute.ChannelDetail(it)) },
                onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "配置已保存" else "保存失败") } },
            )
        }
    }

    @Composable
    fun SettingsPaneContent(r: AppRoute) {
        when (r) {
            is AppRoute.ChannelDetail -> ChannelDetailScreen(
                channelId = r.id, config = config, serverName = serverName, chrome = chrome,
                onBack = { nav.pop() },
                onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "渠道配置已保存" else "保存失败") } },
                onTest = { type, overrides, cb -> vm.testChannel(type, overrides) { ok, msg -> cb(ok, msg) } },
            )
            else -> ScreenScaffold(
                title = "通知渠道", subtitle = serverName, collapse = 1f, largeTitle = false,
                glassEnabled = state.glassEnabled, reduceMotion = state.reduceMotion,
                showDock = false, navPrefs = state.navPrefs,
            ) { padding ->
                Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                    EmptyState("选择左侧渠道查看配置", "平板双栏保持同一渠道 ID；密钥不回显。")
                }
            }
        }
    }

    LaunchedEffect(route) { if (route != AppRoute.Subscriptions) subSearchActive = false }
    val windowConfig = LocalConfiguration.current
    val useSideRailRoot = AdaptiveLayout.shouldUseSideRail(windowConfig.screenWidthDp.toFloat(), windowConfig.screenHeightDp.toFloat())
    val rootDockRoute = route == AppRoute.Subscriptions || route == AppRoute.Dashboard || route == AppRoute.Logs || route == AppRoute.Settings
    val dockNavBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val dockCollapseState = remember { mutableFloatStateOf(0f) }
    val dockEnvironment = remember(state.glassEnabled, state.reduceMotion, state.themeMode, state.themePreset) {
        detectGlassEnvironment(context, state.glassEnabled, state.reduceMotion)
    }
    val dockSource = rememberGlassBackdropSource(state.glassEnabled && !state.reduceMotion, dockEnvironment.tier)
    val preDockVisible = rootDockRoute && !useSideRailRoot && !(nav.currentTab == DockId.SUBSCRIPTIONS && subSearchActive)
    val preHideTarget = state.navPrefs.effectiveScroll == dev.sqdevs.substracker.domain.model.DockScrollMode.HIDE && dockCollapseState.floatValue > 0.35f
    val samplingEnabled = preDockVisible && !preHideTarget && !state.appBackgrounded && state.glassEnabled && !state.reduceMotion
    val adaptiveForegroundDark = rememberReadabilityDark(
        dockSource, !AppTheme.isDark, enabled = samplingEnabled,
    ) { dockWindowRect.takeIf { it.width() > 0 && it.top > 0 } }
    Box(Modifier.fillMaxSize()) {
    CompositionLocalProvider(
        LocalAppChromeHost provides true,
        LocalChromeBackdropSource provides dockSource,
        LocalNavigationPreferences provides state.navPrefs,
        LocalDockCollapse provides dockCollapseState,
        LocalGlassEnvironment provides dockEnvironment,
        LocalGlassForegroundDark provides adaptiveForegroundDark,
    ) {
    Box(Modifier.fillMaxSize()) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val subDual = nav.currentTab == DockId.SUBSCRIPTIONS && isSubPaneRoute(route)
        val settingsDual = nav.currentTab == DockId.SETTINGS && isSettingsPaneRoute(route)
        val fold = LocalFoldInfo.current
        val foldWidths = FoldLayoutPolicy.foldDualPaneWidths(maxWidth.value, fold)
        val foldDualPane = foldWidths != null && (subDual || settingsDual)
        val dualPane = AdaptiveLayout.shouldUseDualPane(
            maxWidth.value, maxHeight.value, subDual || settingsDual,
        ) || foldDualPane
        if (dualPane) {
            if (foldDualPane && foldWidths != null) {
                // Vertical separating hinge: place list and detail on opposite sides of the hinge,
                // never drawing interactive content under it and keeping both panes >= 240dp.
                val (leftWidth, _) = foldWidths
                Row(Modifier.fillMaxSize()) {
                    if (subDual) {
                        SubscriptionsListPane(
                            Modifier.width(leftWidth.dp).fillMaxHeight(), showDock = false,
                            selectedId = (route as? AppRoute.SubscriptionDetail)?.id
                                ?: (route as? AppRoute.SubscriptionEdit)?.id
                                ?: (route as? AppRoute.SubscriptionClone)?.id,
                        )
                        Spacer(Modifier.width(fold.hingeWidthDp.dp))
                        Box(Modifier.weight(1f).fillMaxHeight()) { SubscriptionPaneContent(route) }
                    } else {
                        ChannelsListPane(Modifier.width(leftWidth.dp).fillMaxHeight())
                        Spacer(Modifier.width(fold.hingeWidthDp.dp))
                        Box(Modifier.weight(1f).fillMaxHeight()) { SettingsPaneContent(route) }
                    }
                }
            } else {
                val railWidth = AdaptiveLayout.sideRailWidthForDualPaneDp(maxWidth.value).dp
                Box(Modifier.fillMaxSize()) {
                    Row(Modifier.fillMaxSize().padding(start = railWidth)) {
                        if (subDual) {
                            SubscriptionsListPane(
                                Modifier.weight(0.40f).fillMaxHeight(), showDock = false,
                                selectedId = (route as? AppRoute.SubscriptionDetail)?.id
                                    ?: (route as? AppRoute.SubscriptionEdit)?.id
                                    ?: (route as? AppRoute.SubscriptionClone)?.id,
                            )
                            Box(Modifier.weight(0.60f).fillMaxHeight()) {
                                SubscriptionPaneContent(route)
                            }
                        } else {
                            ChannelsListPane(Modifier.weight(0.42f).fillMaxHeight())
                            Box(Modifier.weight(0.58f).fillMaxHeight()) {
                                SettingsPaneContent(route)
                            }
                        }
                    }
                    SideRail(
                        items = dockItems, selectedIndex = selectedIdx,
                        onSelect = { idx -> dockItems.getOrNull(idx)?.let { nav.selectTab(it.id) } },
                        onReselect = { idx -> dockItems.getOrNull(idx)?.let { nav.reselectTab(it.id) } },
                        expanded = railWidth.value >= 196f,
                        modifier = Modifier.align(Alignment.CenterStart).padding(start = 10.dp),
                    )
                }
            }
        } else {
    AnimatedContent(
        targetState = route,
        contentKey = { it.key },
        modifier = Modifier.fillMaxSize(),
        transitionSpec = {
            val enter = fadeIn(tween(200, easing = FastOutSlowInEasing)) +
                slideInHorizontally(tween(260, easing = FastOutSlowInEasing)) { (it * 0.08f).toInt() } +
                scaleIn(tween(260, easing = FastOutSlowInEasing), initialScale = 0.992f)
            val exit = fadeOut(tween(140)) +
                slideOutHorizontally(tween(180, easing = FastOutSlowInEasing)) { -(it * 0.04f).toInt() } +
                scaleOut(tween(180, easing = FastOutSlowInEasing), targetScale = 0.996f)
            (enter togetherWith exit).using(SizeTransform(clip = false))
        },
        label = "mainRoute",
    ) { route ->
        val saveKey = (state.activeServerId ?: "") + ":" + route.key
        stateHolder.SaveableStateProvider(saveKey) {
            key(saveKey) {
                when (route) {
                AppRoute.Subscriptions -> SubscriptionsListPane(
                    Modifier.fillMaxSize(), showDock = true,
                    searchTick = searchRequestTick, onSearchActive = { subSearchActive = it },
                )
                AppRoute.Dashboard -> DashboardScreen(
                    stats = state.dashboard, loading = state.dashboardLoading, error = state.dashboardError,
                    timezone = timezone, serverName = serverName, subscriptions = subscriptions, chrome = chrome,
                    onRefresh = { vm.refreshDashboard() }, onOpenSubscription = { nav.push(AppRoute.SubscriptionDetail(it)) },
                )
                AppRoute.Logs -> LogsScreen(
                    serverName = serverName, timezone = timezone, chrome = chrome,
                    loadNotify = { subId, channel, status, cursor, cb -> vm.loadNotifyLogs(subId, channel, status, cursor, cb) },
                    loadScheduler = { cb -> vm.loadSchedulerLogs(cb) },
                )
                AppRoute.Settings -> SettingsHomeScreen(
                    profiles = state.profiles, activeServerId = state.activeServerId,
                    activeName = serverName,
                    activeBaseUrl = state.activeProfile()?.baseUrl ?: "",
                    activeUsername = state.activeProfile()?.username ?: "",
                    lastSyncAt = state.lastSyncAt, syncing = state.syncing, offline = state.offline,
                    serverVersion = state.serverVersion,
                    appVersion = BuildConfig.VERSION_NAME,
                    lockEnabled = state.lockPolicy.lockEnabled,
                    updateAvailable = state.update.info?.hasUpdate == true && state.update.ignoredVersion != state.update.info?.latestVersion,
                    chrome = chrome,
                    onRefresh = { vm.refreshAll() },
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
                )
                is AppRoute.SubscriptionDetail -> {
                    val sub = subscriptions.firstOrNull { it.id == route.id }
                    SubscriptionDetailScreen(
                        subscriptionId = route.id, sub = sub, serverName = serverName, timezone = timezone,
                        chrome = chrome, actions = actions,
                        onBack = { nav.pop() }, onEdit = { nav.push(AppRoute.SubscriptionEdit(it.id)) },
                        onRefresh = { vm.refreshDetail(route.id) }, onDeleted = { nav.pop() },
                    )
                }
                AppRoute.SubscriptionNew -> SubscriptionFormScreen(
                    editingId = null, existing = null, cloneSource = null, categories = categories,
                    timezone = timezone, capability = capability, chrome = chrome,
                    onBack = { nav.pop() }, onSaved = { _, warning -> vm.showSnackbar(warning ?: "订阅已创建"); nav.pop() },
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
                        onBack = { nav.pop() }, onSaved = { _, warning -> vm.showSnackbar(warning ?: "订阅已保存"); nav.pop() },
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
                        onBack = { nav.pop() }, onSaved = { _, warning -> vm.showSnackbar(warning ?: "副本已创建"); nav.pop() },
                        onCreate = { payload, icon, cb -> vm.createSubscription(payload, icon) { ok, s, w -> cb(ok, s, w) } },
                        onUpdate = { id, payload, icon, dirty, cb -> vm.updateSubscription(id, payload, icon, dirty) { ok, s, w -> cb(ok, s, w) } },
                        onCreateCategory = { name, cb -> vm.createCategory(name) { ok, msg -> cb(ok, msg) } },
                        serverId = state.activeServerId ?: "",
                    )
                }
                is AppRoute.History -> SubscriptionHistoryScreen(
                    stateName = route.stateName, serverName = serverName, timezone = timezone, chrome = chrome,
                    onBack = { nav.pop() },
                    load = { cursor, q, cb -> vm.loadHistory(route.stateName, cursor, q, cb) },
                    onRestore = { id, revision, cb -> vm.restoreFromHistory(id, revision) { ok, msg -> cb(ok, msg) } },
                )
                AppRoute.Account -> AccountScreen(
                    username = state.activeProfile()?.username ?: "",
                    lockEnabled = state.lockPolicy.lockEnabled,
                    credentialAvailable = state.lockPolicy.credentialAvailable,
                    lockToggleBusy = state.lockToggleBusy,
                    chrome = chrome, onBack = { nav.pop() },
                    onChangeCredentials = { u, p, cb -> vm.changeCredentials(u, p) { ok, msg -> cb(ok, msg) } },
                    onToggleLock = { vm.requestLockEnabled(it) },
                )
                AppRoute.Schedule -> ScheduleScreen(
                    timezone = config.timezone,
                    notificationHours = config.notificationHours,
                    notifyEveryAllowedHour = config.notifyEveryAllowedHour,
                    chrome = chrome, onBack = { nav.pop() },
                    onSave = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "时区与时段已保存" else "保存失败") } },
                )
                AppRoute.Channels -> ChannelsScreen(
                    config = config, serverName = serverName, chrome = chrome, onBack = { nav.pop() },
                    onOpenChannel = { nav.push(AppRoute.ChannelDetail(it)) },
                    onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "配置已保存" else "保存失败") } },
                )
                is AppRoute.ChannelDetail -> ChannelDetailScreen(
                    channelId = route.id, config = config, serverName = serverName, chrome = chrome,
                    onBack = { nav.pop() },
                    onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "渠道配置已保存" else "保存失败") } },
                    onTest = { type, overrides, cb -> vm.testChannel(type, overrides) { ok, msg -> cb(ok, msg) } },
                )
                AppRoute.Mcp -> McpScreen(
                    config = config, baseUrl = state.activeProfile()?.baseUrl ?: "", serverName = serverName,
                    chrome = chrome, onBack = { nav.pop() },
                    onSaveConfig = { payload, cb -> vm.updateConfig(payload) { ok, msg -> cb(ok, msg ?: if (ok) "配置已保存" else "保存失败") } },
                )
                AppRoute.Backup -> BackupScreen(
                    serverId = state.activeServerId ?: "", serverName = serverName, config = config,
                    chrome = chrome, onBack = { nav.pop() },
                    onExport = { includeSecrets, cb -> vm.exportBackup(includeSecrets) { cb(it) } },
                    onImport = { text, mode, inc, cb -> vm.importBackup(text, mode, inc) { ok, msg -> cb(ok, msg) } },
                )
                AppRoute.LocalNotify -> LocalNotifyScreen(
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
                AppRoute.Appearance -> AppearanceScreen(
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
                AppRoute.Update -> UpdateScreen(
                    currentVersion = BuildConfig.VERSION_NAME, currentBuild = BuildConfig.VERSION_CODE,
                    serverVersion = state.serverVersion, update = state.update, chrome = chrome,
                    onBack = { nav.pop() },
                    onCheck = { vm.checkForUpdate(it) },
                    onIgnore = { vm.ignoreUpdate(it) },
                    onDownload = { name, url, checksumUrl -> vm.downloadUpdate(name, url, checksumUrl) },
                    onInstall = { path, cb ->
                        val result = UpdateApkVerifier.verify(app, path)
                        if (result.ok) { vm.installDownloadedUpdate(); cb(true, null) }
                        else cb(false, result.reason)
                    },
                )
                AppRoute.GlassLab -> GlassLabScreen(chrome = chrome, onBack = { nav.pop() })
                }
            }
        }
    }
        }
    }
    // One persistent interactive dock for every route: single composition, interruptible
    // alpha/offset/height animation, no hit-testing while hidden (moved offscreen + no pointer consumer).
    val dockVisible = rootDockRoute && !useSideRailRoot && !(nav.currentTab == DockId.SUBSCRIPTIONS && subSearchActive)
    val collapsed = dockCollapseState.floatValue
    val effectiveScroll = state.navPrefs.effectiveScroll
    val hideTarget = effectiveScroll == dev.sqdevs.substracker.domain.model.DockScrollMode.HIDE && collapsed > 0.35f
    val compactTarget = effectiveScroll == dev.sqdevs.substracker.domain.model.DockScrollMode.COMPACT && collapsed > 0.25f
    val dockMotionMs = if (state.reduceMotion) 0 else 200
    val dockAlpha by animateFloatAsState(if (dockVisible && !hideTarget) 1f else 0f, tween(dockMotionMs), label = "dockAlpha")
    val dockShift by animateDpAsState(if (dockVisible && !hideTarget) 0.dp else 280.dp, tween(dockMotionMs), label = "dockShift")
    val dockHeightDp by animateDpAsState(
        if (compactTarget) (state.navPrefs.height * 0.72f).dp.coerceAtLeast(48.dp) else state.navPrefs.height.dp,
        tween(dockMotionMs), label = "dockHeight",
    )
    val dockInteractive = dockVisible && !hideTarget && dockAlpha > 0.05f
    val searchPlacement = state.navPrefs.search
    val positionPrefs = state.navPrefs.copy(
        height = dockHeightDp.value.roundToInt().coerceAtLeast(48),
        bottomGap = if (state.navPrefs.floating) state.navPrefs.bottomGap else 0,
    )
    val persistentPrefs = if (searchPlacement == DockSearch.DETACHED) positionPrefs.copy(sideMargin = 0, widthPercent = null)
        else positionPrefs.copy(sideMargin = if (state.navPrefs.floating) state.navPrefs.sideMargin else 0)
    val openSearch = {
        searchRequestTick++
        if (nav.currentTab != DockId.SUBSCRIPTIONS) nav.selectTab(DockId.SUBSCRIPTIONS)
    }
    Box(
        Modifier.align(Alignment.BottomCenter)
            .padding(bottom = dockNavBottom + if (state.navPrefs.floating) state.navPrefs.bottomGap.dp else 0.dp)
            .offset { IntOffset(0, dockShift.roundToPx()) }
            .graphicsLayer { alpha = dockAlpha }
            .onGloballyPositioned { coords ->
                val b = coords.boundsInWindow()
                dockWindowRect = android.graphics.Rect(b.left.toInt(), b.top.toInt(), b.right.toInt(), b.bottom.toInt())
            }
            .then(if (dockInteractive) Modifier else Modifier.clearAndSetSemantics {})
    ) {
        CompositionLocalProvider(LocalBackdropSource provides dockSource) {
            if (searchPlacement == DockSearch.DETACHED) {
                val density = LocalDensity.current
                val side = if (state.navPrefs.floating) state.navPrefs.sideMargin.dp else 0.dp
                val screenW = windowConfig.screenWidthDp.dp
                val totalW = if (state.navPrefs.floating && state.navPrefs.widthPercent != null) {
                    (screenW - side * 2) * (state.navPrefs.widthPercent!! / 100f)
                } else screenW - side * 2
                val gap = if (state.navPrefs.floating) 8.dp else 4.dp
                Row(
                    Modifier.width(totalW.coerceAtLeast(120.dp)),
                    verticalAlignment = Alignment.Bottom,
                ) {
                    Box(Modifier.weight(1f)) {
                        LiquidDock(
                            items = dockItems, selectedIndex = selectedIdx,
                            onSelect = { idx -> dockItems.getOrNull(idx)?.let { nav.selectTab(it.id) } },
                            onReselect = { idx -> dockItems.getOrNull(idx)?.let { nav.reselectTab(it.id) } },
                            prefs = persistentPrefs,
                            searchPlacement = DockSearch.DETACHED,
                            onSearch = openSearch,
                        )
                    }
                    Spacer(Modifier.width(gap))
                    GlassAction(
                        Icons.Rounded.Search, "搜索订阅", openSearch,
                        size = dockHeightDp.coerceIn(44.dp, 52.dp),
                    )
                }
            } else {
                LiquidDock(
                    items = dockItems, selectedIndex = selectedIdx,
                    onSelect = { idx -> dockItems.getOrNull(idx)?.let { nav.selectTab(it.id) } },
                    onReselect = { idx -> dockItems.getOrNull(idx)?.let { nav.reselectTab(it.id) } },
                    prefs = persistentPrefs,
                    searchPlacement = searchPlacement,
                    onSearch = if (searchPlacement == DockSearch.INLINE) openSearch else null,
                )
            }
        }
    }
    }
    }
    }
    pendingToggleConfirm?.let { (sub, active, cb) ->
        AppDialog(
            show = true, title = "重新启用已过期订阅？",
            summary = "「${sub.name}」是一次性订阅且到期动作设为自动删除，当前已过期（到期日 ${sub.expiryLabel}，时区 $timezone）。" +
                "重新启用会让服务端按自动删除策略处理并进入回收站（保留 7 天，历史实付保留）。确认后才会发送 deleteConfirmed=true。",
            confirmText = "确认重新启用", dismissText = "取消", destructive = true,
            onConfirm = {
                pendingToggleConfirm = null
                doToggle(sub, active, true, cb)
            },
            onDismiss = { pendingToggleConfirm = null; cb(false, "已取消重新启用") },
        )
    }

}
