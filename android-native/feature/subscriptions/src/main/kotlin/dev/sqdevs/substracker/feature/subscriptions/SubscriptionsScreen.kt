package dev.sqdevs.substracker.feature.subscriptions

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.FilterList
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppSheet
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.EmptyState
import dev.sqdevs.substracker.design.components.ErrorBanner
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.ReferenceHairline
import dev.sqdevs.substracker.design.components.ReferenceSection
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.rememberScrollCollapse
import dev.sqdevs.substracker.design.glass.smoothstep
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker.domain.model.Subscription
import kotlinx.coroutines.delay
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SubscriptionsScreen(
    subscriptions: List<Subscription>,
    categories: List<String>,
    timezone: String,
    serverName: String,
    lastSyncAt: Long?,
    syncing: Boolean,
    offline: Boolean,
    syncError: String?,
    chrome: ShellChrome,
    actions: SubscriptionActions,
    onRefresh: () -> Unit,
    onAdd: () -> Unit,
    onOpen: (String) -> Unit,
    onOpenServers: () -> Unit,
    onOpenHistory: (String) -> Unit,
    hiddenTabs: List<dev.sqdevs.substracker.domain.model.DockId> = emptyList(),
    onOpenHiddenTab: (dev.sqdevs.substracker.domain.model.DockId) -> Unit = {},
    showDock: Boolean = true,
    selectedId: String? = null,
    searchRequestTick: Int = 0,
    onSearchRequestConsumed: () -> Unit = {},
    onSearchActiveChange: (Boolean) -> Unit = {},
    leadingNavigationIcon: (@Composable () -> Unit)? = null,
    allowTwoLineTitle: Boolean = false,
    hiddenSelectedBanner: String? = null,
    onClearFilterForSelection: (() -> Unit)? = null,
    listState: androidx.compose.foundation.lazy.LazyListState = rememberLazyListState(),
) {
    val layoutDirection = LocalLayoutDirection.current
    val colors = AppTheme.colors
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    var query by rememberSaveable { mutableStateOf("") }
    var searchActive by rememberSaveable { mutableStateOf(false) }
    val searchFocus = remember { FocusRequester() }
    LaunchedEffect(searchRequestTick) {
        if (searchRequestTick > 0) {
            searchActive = true
            onSearchRequestConsumed()
        }
    }
    LaunchedEffect(searchActive) {
        onSearchActiveChange(searchActive)
        if (searchActive) {
            delay(160)
            runCatching { searchFocus.requestFocus() }
        }
    }
    DisposableEffect(Unit) { onDispose { onSearchActiveChange(false) } }
    var quickName by rememberSaveable { mutableStateOf(SubscriptionQuickFilter.ACTIVE.name) }
    var includeAll by rememberSaveable { mutableStateOf(false) }
    var modeCsv by rememberSaveable { mutableStateOf("") }
    var categoryFilter by rememberSaveable { mutableStateOf<String?>(null) }
    var typeFilter by rememberSaveable { mutableStateOf<String?>(null) }
    var sortName by rememberSaveable { mutableStateOf(SubscriptionSort.EXPIRY_ASC.name) }
    var showFilter by remember { mutableStateOf(false) }
    var showMore by remember { mutableStateOf(false) }
    var showSearchSheet by remember { mutableStateOf(false) }
    var actionsSubId by remember { mutableStateOf<String?>(null) }
    var renewSubId by remember { mutableStateOf<String?>(null) }
    var iconSubId by remember { mutableStateOf<String?>(null) }
    var deleteSubId by remember { mutableStateOf<String?>(null) }
    var testSubId by remember { mutableStateOf<String?>(null) }
    var conflictLocal by remember { mutableStateOf<Pair<String, SubscriptionIconPreference>?>(null) }

    val quick = SubscriptionQuickFilter.entries.firstOrNull { it.name == quickName } ?: SubscriptionQuickFilter.ALL
    val filter = SubscriptionFilter(
        modes = modeCsv.split(',').filter { it.isNotBlank() }.toSet(),
        category = categoryFilter, customType = typeFilter,
        sort = SubscriptionSort.entries.firstOrNull { it.name == sortName } ?: SubscriptionSort.EXPIRY_ASC,
        includeAll = includeAll,
    )
    // Active cross-midnight ticker: recompute the minute bucket even if no input/scroll occurs.
    var minuteBucket by remember { mutableLongStateOf(System.currentTimeMillis() / 60_000L) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(15_000)
            minuteBucket = System.currentTimeMillis() / 60_000L
        }
    }
    val now = Instant.ofEpochMilli(minuteBucket * 60_000L)
    val singleCurrency = remember(subscriptions) { subscriptions.map { it.currency.uppercase() }.distinct().size <= 1 }
    // A24: per-subscription derived model (days/countdown/search text/type/category) is computed
    // once per data/time version, so scrolling or chip toggles never re-parse dates per comparison.
    val rowModels = remember(subscriptions, timezone, minuteBucket) {
        subscriptions.map { sub ->
            SubscriptionRowModel(
                sub = sub,
                days = sub.daysRemaining(timezone, now),
                expiringSoon = sub.isExpiringSoon(timezone, now),
                overdue = sub.isOverdue(timezone, now),
                searchText = (sub.name + "\n" + sub.category + "\n" + sub.notes + "\n" + sub.customType).lowercase(),
            )
        }
    }
    val matches = remember(rowModels, query, quick, includeAll, filter, singleCurrency) {
        val q = query.trim().lowercase()
        rowModels.asSequence()
            .filter { model ->
                includeAll || when (quick) {
                    SubscriptionQuickFilter.ALL -> true
                    SubscriptionQuickFilter.ACTIVE -> model.sub.isActive
                    SubscriptionQuickFilter.SOON -> model.expiringSoon
                    SubscriptionQuickFilter.OVERDUE -> model.overdue
                    SubscriptionQuickFilter.INACTIVE -> !model.sub.isActive
                }
            }
            .filter { model -> q.isEmpty() || model.searchText.contains(q) }
            .filter { model -> filter.modes.isEmpty() || filter.modes.contains(model.sub.subscriptionMode.ifBlank { "cycle" }) }
            .filter { model -> filter.category == null || model.sub.category == filter.category }
            .filter { model -> filter.customType == null || model.sub.customType == filter.customType }
            .toList()
            .let { list ->
                when (if (filter.sort == SubscriptionSort.AMOUNT_DESC && !singleCurrency) SubscriptionSort.EXPIRY_ASC else filter.sort) {
                    SubscriptionSort.EXPIRY_ASC -> list.sortedWith(compareBy<SubscriptionRowModel> { it.days ?: Int.MAX_VALUE }.thenBy { it.sub.id })
                    SubscriptionSort.NAME_ASC -> list.sortedWith(compareBy<SubscriptionRowModel> { it.sub.name.lowercase() }.thenBy { it.sub.id })
                    SubscriptionSort.AMOUNT_DESC -> list.sortedWith(compareByDescending<SubscriptionRowModel> { it.sub.amount ?: -1.0 }.thenBy { it.sub.name }.thenBy { it.sub.id })
                }
            }
    }
    val counts = remember(rowModels) {
        mapOf(
            SubscriptionQuickFilter.ALL to rowModels.size,
            SubscriptionQuickFilter.ACTIVE to rowModels.count { it.sub.isActive },
            SubscriptionQuickFilter.SOON to rowModels.count { it.expiringSoon },
            SubscriptionQuickFilter.OVERDUE to rowModels.count { it.overdue },
            SubscriptionQuickFilter.INACTIVE to rowModels.count { !it.sub.isActive },
        )
    }
    val density = androidx.compose.ui.platform.LocalDensity.current
    val collapsePx = with(density) { 72.dp.toPx() }
    val collapse = smoothstep(0f, 1f, rememberScrollCollapse(listState, collapsePx))
    LaunchedEffect(chrome.scrollToTopTick) {
        if (chrome.scrollToTopTick > 0) listState.animateScrollToItem(0)
    }
    val syncShortTime = lastSyncAt?.let {
        runCatching { Instant.ofEpochMilli(it).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("HH:mm")) }.getOrNull()
    }
    val syncText = when {
        offline -> "${serverName} · 离线，显示缓存"
        syncing -> "${serverName} · 同步中…"
        lastSyncAt != null -> "${serverName} · 最近同步 " + runCatching { Instant.ofEpochMilli(lastSyncAt).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("MM-dd HH:mm")) }.getOrDefault("")
        else -> serverName
    }
    val selectedActionsSub = subscriptions.firstOrNull { it.id == actionsSubId }
    val selectedRenewSub = subscriptions.firstOrNull { it.id == renewSubId }
    val selectedIconSub = subscriptions.firstOrNull { it.id == iconSubId }
    val selectedDeleteSub = subscriptions.firstOrNull { it.id == deleteSubId }
    val selectedTestSub = subscriptions.firstOrNull { it.id == testSubId }
    val conflictSub = actions.iconConflicts.entries.firstOrNull { conflictLocal?.first == it.key }?.let { entry ->
        subscriptions.firstOrNull { it.id == entry.key }?.let { Triple(it, conflictLocal!!.second, entry.value) }
    }

    fun exitSearch() { searchActive = false; query = "" }
    ScreenScaffold(
        title = if (searchActive) "搜索订阅" else "订阅",
        subtitle = if (searchActive) "实时结果 · ${matches.size} 项" else if (isIosParity) null else syncText,
        collapse = if (searchActive) 1f else collapse,
        largeTitle = !searchActive,
        glassEnabled = chrome.glassEnabled,
        reduceMotion = chrome.reduceMotion,
        showDock = showDock,
        dockItems = chrome.dockItems,
        selectedDockIndex = chrome.selectedDockIndex,
        onDockSelect = chrome.onDockSelect,
        onDockReselect = chrome.onDockReselect,
        navPrefs = chrome.prefs,
        onBack = if (searchActive) ({ exitSearch() }) else null,
        navigationIcon = when {
            searchActive -> { { GlassAction(Icons.Rounded.ArrowBack, "取消搜索", { exitSearch() }) } }
            leadingNavigationIcon != null -> leadingNavigationIcon
            else -> null
        },
        actions = buildList {
            add(TopBarAction(Icons.Rounded.FilterList, "筛选", { showFilter = true }, badge = if (filter.activeCount > 0) filter.activeCount.toString() else null, secondary = true))
            add(TopBarAction(Icons.Rounded.Add, "新建订阅", onAdd, accent = true))
            add(TopBarAction(Icons.Rounded.MoreHoriz, "更多", { showMore = true }, secondary = true))
        },
        modals = {
            SubscriptionFilterSheet(
                show = showFilter, initial = filter, categories = (categories + subscriptions.map { it.category }).filter { it.isNotBlank() }.distinct(),
                customTypes = subscriptions.map { it.customType }.filter { it.isNotBlank() }.distinct(),
                multiCurrency = subscriptions.map { it.currency.uppercase() }.distinct().size > 1,
                onDismiss = { showFilter = false },
                onApply = { f ->
                    modeCsv = f.modes.joinToString(",")
                    categoryFilter = f.category; typeFilter = f.customType; sortName = f.sort.name
                    includeAll = f.includeAll
                    if (f.includeAll) quickName = SubscriptionQuickFilter.ALL.name
                    else if (quickName == SubscriptionQuickFilter.ALL.name) quickName = SubscriptionQuickFilter.ACTIVE.name
                    showFilter = false
                },
            )
            if (showSearchSheet) {
                var draft by remember { mutableStateOf(query) }
                AppSheet(show = true, title = "搜索订阅", onDismiss = { showSearchSheet = false }) {
                    AppTextField(draft, { draft = it }, "名称、分类或备注", Modifier.fillMaxWidth())
                    Spacer(Modifier.height(12.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        AppButton("清空", { draft = ""; query = ""; showSearchSheet = false }, Modifier.weight(1f), secondary = true)
                        AppButton("搜索", { query = draft; showSearchSheet = false }, Modifier.weight(1f))
                    }
                    Spacer(Modifier.height(12.dp))
                }
            }
            if (showMore) {
                AppSheet(show = true, title = "订阅更多", onDismiss = { showMore = false }) {
                    hiddenTabs.forEach { tab ->
                        MoreRow(if (tab == dev.sqdevs.substracker.domain.model.DockId.DASHBOARD) Icons.Rounded.Settings else Icons.Rounded.History,
                            if (tab == dev.sqdevs.substracker.domain.model.DockId.DASHBOARD) "仪表盘（已隐藏）" else "日志（已隐藏）",
                            { showMore = false; onOpenHiddenTab(tab) })
                    }
                    MoreRow(Icons.Rounded.Settings, "实例管理", { showMore = false; onOpenServers() })
                    MoreRow(Icons.Rounded.History, "已归档", { showMore = false; onOpenHistory("archived") })
                    MoreRow(Icons.Rounded.Delete, "回收站", { showMore = false; onOpenHistory("trashed") })
                    MoreRow(Icons.Rounded.Refresh, "刷新", { showMore = false; onRefresh() })
                }
            }
            SubscriptionActionsSheet(
                sub = selectedActionsSub,
                onDismiss = { actionsSubId = null },
                onEdit = { selectedActionsSub?.let { actionsSubId = null; actions.onEdit(it) } },
                onClone = { selectedActionsSub?.let { actionsSubId = null; actions.onClone(it) } },
                onToggle = { selectedActionsSub?.let { sub -> actionsSubId = null; actions.onToggle(sub, !sub.isActive) { _, _ -> } } },
                onRenew = { selectedActionsSub?.let { actionsSubId = null; renewSubId = it.id } },
                onIcon = { selectedActionsSub?.let { actionsSubId = null; iconSubId = it.id } },
                onTestNotify = { selectedActionsSub?.let { actionsSubId = null; testSubId = it.id } },
                onDelete = { selectedActionsSub?.let { actionsSubId = null; deleteSubId = it.id } },
                onHistory = { actionsSubId = null; onOpenHistory("archived") },
            )
            RenewSheet(
                sub = selectedRenewSub, timezone = timezone, onDismiss = { renewSubId = null },
                onSubmit = { req ->
                    selectedRenewSub?.let { sub ->
                        actions.onRenew(sub, req) { ok, msg ->
                            if (ok) { renewSubId = null } else { renewSubId = null }
                        }
                    }
                },
            )
            IconPickerSheet(
                sub = selectedIconSub, onDismiss = { iconSubId = null },
                onApply = { pref ->
                    selectedIconSub?.let { sub ->
                        conflictLocal = sub.id to pref
                        val expected = sub.iconState?.revision ?: sub.revision
                        actions.onChangeIcon(sub, pref, expected) { _, _ -> iconSubId = null }
                    }
                },
            )
            selectedDeleteSub?.let { sub ->
                AppDialog(
                    show = true, title = "确定删除此订阅？", destructive = true, confirmText = "删除",
                    summary = "实例：${serverName}\n订阅：${sub.name}（ID ${sub.id.take(12)}）\n到期：${sub.expiryLabel}\n将同时删除关联的付款记录与提醒规则；该操作不可撤销。",
                    onConfirm = {
                        actions.onDelete(sub) { _, _ -> }; deleteSubId = null
                    },
                    onDismiss = { deleteSubId = null },
                )
            }
            selectedTestSub?.let { sub ->
                AppDialog(
                    show = true, title = "发送测试通知？", confirmText = "发送",
                    summary = "将向 ${serverName} 当前启用的真实通知渠道发送一条关于「${sub.name}」的测试通知。请确认不会打扰真实用户。",
                    onConfirm = { actions.onTestNotify(sub) { _, _ -> }; testSubId = null },
                    onDismiss = { testSubId = null },
                )
            }
            conflictSub?.let { (sub, local, server) ->
                IconConflictDialog(
                    sub = sub, localIcon = local, serverState = server,
                    onAdoptRemote = { actions.onResolveIcon(sub, true, local, server) { _, _ -> conflictLocal = null } },
                    onOverwrite = { actions.onResolveIcon(sub, false, local, server) { _, _ -> conflictLocal = null } },
                    onDismiss = { conflictLocal = null },
                )
            }
        },
    ) { padding ->
        PullToRefreshBox(
            isRefreshing = syncing,
            onRefresh = onRefresh,
            modifier = Modifier.fillMaxSize().padding(top = padding.calculateTopPadding()),
        ) {
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = padding.calculateStartPadding(layoutDirection), end = padding.calculateEndPadding(layoutDirection), top = 0.dp, bottom = padding.calculateBottomPadding()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (searchActive || isIosParity || chrome.prefs.search.name == "TOP") {
                item(key = "searchTop") {
                    SubscriptionSearchField(
                        query, { query = it },
                        focusRequester = if (searchActive) searchFocus else null,
                        modifier = Modifier.padding(vertical = if (searchActive) 6.dp else 0.dp),
                    )
                }
            }
            if (!hiddenSelectedBanner.isNullOrBlank()) {
                item(key = "hiddenSelection") {
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(iosPalette.rowSelected.copy(alpha = 0.7f)).padding(horizontal = 12.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(hiddenSelectedBanner, color = iosPalette.label, fontSize = 12.sp, modifier = Modifier.weight(1f))
                        if (onClearFilterForSelection != null) {
                            Text("清除筛选", color = iosPalette.accent, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.clickable {
                                    query = ""; quickName = SubscriptionQuickFilter.ACTIVE.name; includeAll = false
                                    modeCsv = ""; categoryFilter = null; typeFilter = null
                                    onClearFilterForSelection()
                                }.padding(horizontal = 6.dp, vertical = 4.dp))
                        }
                    }
                }
            }
            if (!searchActive && chrome.prefs.search.name == "DETACHED" && query.isNotBlank()) {
                item(key = "searchSummary") {
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.cardSurface).padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("搜索：$query · ${matches.size} 条", color = colors.onBackground, fontSize = 13.sp, modifier = Modifier.weight(1f))
                        Text("清除", color = colors.accent, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.clickable { query = "" }.padding(6.dp))
                    }
                }
            }
            if (offline || !syncError.isNullOrBlank()) {
                item(key = "banner") {
                    if (!syncError.isNullOrBlank() && !offline) ErrorBanner(syncError, onRetry = onRefresh)
                    else InfoBanner(syncError ?: "当前离线，显示上次同步的缓存数据；写操作需要网络", warning = true)
                }
            }
            if (!searchActive) item(key = "quick") {
                val quickFilters = SubscriptionQuickFilter.entries.filter { it != SubscriptionQuickFilter.ALL }
                val density = androidx.compose.ui.platform.LocalDensity.current
                val fontScale = density.fontScale
                val textMeasurer = rememberTextMeasurer()
                BoxWithConstraints(Modifier.fillMaxWidth().padding(vertical = 2.dp)) {
                    val availPx = with(density) { maxWidth.toPx() }
                    val gapPx = with(density) { 6.dp.toPx() }
                    val padPx = with(density) { 16.dp.toPx() }
                    val columns = if (isIosParity) {
                        val measured = quickFilters.map { q ->
                            val wLabel = textMeasurer.measure(
                                "${q.label} ${counts[q] ?: 0}",
                                style = TextStyle(fontSize = 12.sp, fontWeight = FontWeight.SemiBold),
                            ).size.width.toFloat()
                            wLabel + padPx
                        }
                        when {
                            measured.sum() + gapPx * 3f <= availPx -> 4
                            (0..1).all { r -> measured.subList(r * 2, r * 2 + 2).sum() + gapPx <= availPx } -> 2
                            else -> 1
                        }
                    } else {
                        when {
                            maxWidth >= 360.dp && fontScale < 1.35f -> 4
                            maxWidth >= 230.dp && fontScale < 1.85f -> 2
                            else -> 1
                        }
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(if (isIosParity) 0.dp else 6.dp), modifier = Modifier.fillMaxWidth()) {
                        quickFilters.chunked(columns).forEach { rowItems ->
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                rowItems.forEach { q ->
                                    val selected = !includeAll && quick == q
                                    Box(
                                        Modifier.weight(1f)
                                            .then(if (isIosParity) Modifier.height(48.dp) else Modifier)
                                            .clickable { includeAll = false; quickName = q.name },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        Row(
                                            Modifier.fillMaxWidth()
                                                .then(if (isIosParity) Modifier.height(32.dp) else Modifier)
                                                .clip(RoundedCornerShape(50))
                                                .background(if (selected) (if (isIosParity) iosPalette.accent else colors.accent) else (if (isIosParity) iosPalette.groupedSurface else colors.fill2))
                                                .padding(horizontal = 8.dp, vertical = if (isIosParity) 0.dp else 8.dp),
                                            horizontalArrangement = Arrangement.Center,
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Text(
                                                q.label,
                                                color = if (selected) androidx.compose.ui.graphics.Color.White else colors.onBackground,
                                                fontSize = 12.sp,
                                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                                maxLines = 1,
                                                softWrap = false,
                                            )
                                            Spacer(Modifier.width(4.dp))
                                            Text(
                                                (counts[q] ?: 0).toString(),
                                                color = if (selected) androidx.compose.ui.graphics.Color.White.copy(alpha = 0.85f) else colors.secondaryText,
                                                fontSize = 11.sp,
                                                maxLines = 1,
                                                softWrap = false,
                                            )
                                        }
                                    }
                                }
                                repeat(columns - rowItems.size) { Spacer(Modifier.weight(1f)) }
                            }
                        }
                    }
                }
            }
            // INLINE/DETACHED search entry lives in the dock (v1.1.0); the list field is only
            // shown during the active search state or TOP mode.

            if (subscriptions.isEmpty()) {
                item(key = "empty") { EmptyState("还没有订阅", "点击右上角 + 创建第一条订阅，或从服务器实例同步。", "新建订阅", onAdd) }
            } else if (matches.isEmpty()) {
                item(key = "nomatch") {
                    EmptyState("没有匹配的订阅", "搜索或筛选条件过窄，可清空搜索和筛选后重试。", "清空搜索与筛选", {
                        query = ""; quickName = SubscriptionQuickFilter.ACTIVE.name; includeAll = false; modeCsv = ""; categoryFilter = null; typeFilter = null; sortName = SubscriptionSort.EXPIRY_ASC.name
                    })
                }
            } else if (isIosParity) {
                item(key = "iosGroupedList") {
                    val headerRight = when {
                        offline -> "离线缓存"
                        syncing -> "同步中…"
                        syncShortTime != null -> "同步于 $syncShortTime"
                        else -> null
                    }
                    ReferenceSection(
                        header = serverName,
                        headerTrailing = headerRight,
                        cornerRadius = IosReferenceTokens.CardRadius,
                    ) {
                        matches.forEachIndexed { idx, model ->
                            val sub = model.sub
                            SwipeableSubscriptionRow(
                                sub = sub, timezone = timezone,
                                onClick = { onOpen(sub.id) }, onMore = { actionsSubId = sub.id },
                                onRenew = { renewSubId = sub.id },
                                onEdit = { actions.onEdit(sub) },
                                onToggle = { actions.onToggle(sub, !sub.isActive) { _, _ -> } },
                                onDelete = { deleteSubId = sub.id },
                                pendingIcon = actions.pendingIcons.containsKey(sub.id) || actions.iconConflicts.containsKey(sub.id),
                                highlight = sub.id == selectedId,
                                now = now,
                                allowTwoLineTitle = allowTwoLineTitle,
                                grouped = true,
                            )
                            if (idx < matches.lastIndex) {
                                ReferenceHairline(startInset = IosReferenceTokens.ListDividerStart)
                            }
                        }
                    }
                }
            } else {
                items(matches, key = { it.sub.id }) { model ->
                    val sub = model.sub
                    SwipeableSubscriptionRow(
                        sub = sub, timezone = timezone,
                        onClick = { onOpen(sub.id) }, onMore = { actionsSubId = sub.id },
                        onRenew = { renewSubId = sub.id },
                        onEdit = { actions.onEdit(sub) },
                        onToggle = { actions.onToggle(sub, !sub.isActive) { _, _ -> } },
                        onDelete = { deleteSubId = sub.id },
                        pendingIcon = actions.pendingIcons.containsKey(sub.id) || actions.iconConflicts.containsKey(sub.id),
                        highlight = sub.id == selectedId,
                        now = now,
                        allowTwoLineTitle = allowTwoLineTitle,
                    )
                }
            }
            item(key = "tail") { Spacer(Modifier.height(16.dp)) }
        }
    }
    }
}

@Composable
private fun MoreRow(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().height(54.dp).clip(RoundedCornerShape(14.dp)).clickable(onClick = onClick).padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        androidx.compose.material3.Icon(icon, null, tint = colors.onBackground, modifier = Modifier.size(21.dp))
        Spacer(Modifier.width(12.dp))
        Text(title, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.Medium)
    }
}


private data class SubscriptionRowModel(
    val sub: Subscription,
    val days: Int?,
    val expiringSoon: Boolean,
    val overdue: Boolean,
    val searchText: String,
)

@Composable
private fun SubscriptionSearchField(
    query: String,
    onChange: (String) -> Unit,
    focusRequester: FocusRequester? = null,
    modifier: Modifier = Modifier,
) {
    val colors = AppTheme.colors
    val fieldModifier = if (focusRequester != null) modifier.fillMaxWidth().focusRequester(focusRequester) else modifier.fillMaxWidth()
    AppTextField(query, onChange, "搜索名称、类型、分类或备注", fieldModifier,
        trailing = if (query.isNotEmpty()) {
            { androidx.compose.material3.Icon(Icons.Rounded.Close, "清空搜索", tint = colors.secondaryText,
                modifier = Modifier.clickable { onChange("") }.padding(8.dp).size(20.dp)) }
        } else null)
}
