package dev.sqdevs.substracker.feature.logs

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.EmptyState
import dev.sqdevs.substracker.design.components.ErrorBanner
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.smoothstep
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker.domain.model.NotifyLogEntry
import dev.sqdevs.substracker.domain.model.NotifyLogsPage
import dev.sqdevs.substracker.domain.model.SchedulerLogEntry
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.messageOrNull
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

object LogRedactor {
    private val authHeader = Regex("(?i)(authorization\\s*[:=]\\s*)(bearer\\s+)?[A-Za-z0-9._\\-~+/=]+")
    private val bearer = Regex("(?i)\\bBearer\\s+[A-Za-z0-9._\\-~+/=]+")
    private val query = Regex("(?i)([?&](?:token|key|api_key|access_token|secret|password|auth|signature|sig)=)[^&\\s]+")
    private val jsonSecret = Regex("(?i)(\"(?:token|api_key|apikey|password|secret|authorization|webhook_secret|bot_token|device_key)\"\\s*:\\s*\")[^\"]*(\")")
    private val keyValue = Regex("(?i)\\b(password|passwd|pwd|token|secret|api[_-]?key|bot[_-]?token|device[_-]?key|webhook[_-]?secret|notifyx[_-]?api[_-]?key)\\b(\\s*[:=]\\s*)([^\\s,;\"']+)")
    private val webhookUrl = Regex("(?i)https?://[^\\s\"']*(?:webhook|hook|bot)[^\\s\"']*")
    private val tgToken = Regex("\\b\\d{6,12}:[A-Za-z0-9_-]{20,}\\b")

    fun redact(input: String?): String {
        if (input.isNullOrEmpty()) return ""
        var s = input
        s = authHeader.replace(s) { it.groupValues[1] + "[REDACTED]" }
        s = bearer.replace(s, "Bearer [REDACTED]")
        s = query.replace(s) { it.groupValues[1] + "[REDACTED]" }
        s = jsonSecret.replace(s) { it.groupValues[1] + "[REDACTED]" + it.groupValues[2] }
        s = keyValue.replace(s) { it.groupValues[1] + it.groupValues[2] + "[REDACTED]" }
        s = webhookUrl.replace(s) { w ->
            runCatching {
                val u = java.net.URI(w.value)
                "${u.scheme}://${u.host}/[REDACTED]"
            }.getOrDefault("[REDACTED_URL]")
        }
        s = tgToken.replace(s, "[REDACTED_TG_TOKEN]")
        return s
    }
}

private val CHANNELS = listOf("notifyx", "telegram", "bark", "resend", "wecom", "ntfy", "wpush", "gotify", "serverchan", "pushplus", "webhook")

@Composable
fun LogsScreen(
    serverName: String,
    timezone: String,
    chrome: ShellChrome,
    loadNotify: (subId: String?, channel: String?, status: String?, cursor: String?, (ApiResult<NotifyLogsPage>) -> Unit) -> Unit,
    loadScheduler: ((ApiResult<List<SchedulerLogEntry>>) -> Unit) -> Unit,
    leadingNavigationIcon: (@Composable () -> Unit)? = null,
    showDock: Boolean = true,
    splitModeOverride: Boolean? = null,
    selectedNotifyId: String? = null,
    selectedSchedulerId: String? = null,
    onSelectNotifyId: ((String?) -> Unit)? = null,
    onSelectSchedulerId: ((String?) -> Unit)? = null,
) {
    val layoutDirection = LocalLayoutDirection.current
    val colors = AppTheme.colors
    val context = LocalContext.current
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    val wideLayout = splitModeOverride ?: (LocalConfiguration.current.screenWidthDp >= 1080)
    val listState = rememberLazyListState()
    var tab by rememberSaveable { mutableStateOf("notify") }
    var subFilter by rememberSaveable { mutableStateOf("") }
    var channel by rememberSaveable { mutableStateOf<String?>(null) }
    var statusFilter by rememberSaveable { mutableStateOf<String?>(null) }
    var appliedSub by rememberSaveable { mutableStateOf("") }
    var notifyItems by remember { mutableStateOf<List<NotifyLogEntry>>(emptyList()) }
    var cursor by remember { mutableStateOf<String?>(null) }
    var nextCursor by remember { mutableStateOf<String?>(null) }
    var seenCursors by remember { mutableStateOf(setOf<String>()) }
    var notifyLoaded by remember { mutableStateOf(false) }
    var notifyLoading by remember { mutableStateOf(false) }
    var notifyLoadingMore by remember { mutableStateOf(false) }
    var notifyError by remember { mutableStateOf<String?>(null) }
    var notifyNote by remember { mutableStateOf<String?>(null) }
    var schedulerItems by remember { mutableStateOf<List<SchedulerLogEntry>>(emptyList()) }
    var schedulerLoaded by remember { mutableStateOf(false) }
    var schedulerLoading by remember { mutableStateOf(false) }
    var schedulerError by remember { mutableStateOf<String?>(null) }
    var notifyDetail by remember { mutableStateOf<NotifyLogEntry?>(null) }
    var schedulerDetail by remember { mutableStateOf<SchedulerLogEntry?>(null) }

    fun loadNotifyFirst() {
        if (notifyLoading) return
        notifyLoading = true; notifyError = null; notifyNote = null
        val previous = subFilter
        loadNotify(subFilter.ifBlank { null }, channel, statusFilter, null) { result ->
            notifyLoading = false; notifyLoaded = true
            when (result) {
                is ApiResult.Success -> {
                    notifyItems = result.value.logs
                    nextCursor = result.value.cursor
                    cursor = result.value.cursor
                    seenCursors = setOfNotNull(result.value.cursor)
                    if (result.value.truncated) notifyNote = "服务端截断了部分日志"
                    // P09/P10: clear stale selection if filtered out so notify body never lingers.
                    if (notifyDetail != null && result.value.logs.none { it.key == notifyDetail?.key }) {
                        notifyDetail = null
                        onSelectNotifyId?.invoke(null)
                    }
                    if (selectedNotifyId != null && result.value.logs.none { it.key == selectedNotifyId }) {
                        onSelectNotifyId?.invoke(null)
                    }
                }
                else -> { notifyItems = emptyList(); nextCursor = null; notifyError = result.messageOrNull() ?: if (result == ApiResult.Offline) "网络连接失败" else "加载通知日志失败" }
            }
        }
    }
    fun loadNotifyMore() {
        val c = cursor ?: return
        if (notifyLoadingMore || nextCursor == null || seenCursors.contains(c) && notifyItems.isNotEmpty() && false) return
        notifyLoadingMore = true; notifyError = null
        loadNotify(appliedSub.ifBlank { null }, channel, statusFilter, c) { result ->
            notifyLoadingMore = false
            when (result) {
                is ApiResult.Success -> {
                    val existingKeys = notifyItems.map { it.key }.toSet()
                    val fresh = result.value.logs.filterNot { it.key in existingKeys || it.key.isBlank() }
                    if (fresh.isEmpty() || result.value.cursor == null || seenCursors.contains(result.value.cursor)) {
                        notifyNote = "没有新增日志，已停止加载更多"
                        nextCursor = null; cursor = null
                    } else {
                        notifyItems = notifyItems + fresh
                        nextCursor = result.value.cursor
                        cursor = result.value.cursor
                        seenCursors = seenCursors + setOfNotNull(result.value.cursor)
                    }
                }
                else -> notifyError = result.messageOrNull() ?: "加载更多失败，可在原位重试"
            }
        }
    }
    fun loadSchedulerFirst() {
        if (schedulerLoading) return
        schedulerLoading = true; schedulerError = null
        loadScheduler { result ->
            schedulerLoading = false; schedulerLoaded = true
            when (result) {
                is ApiResult.Success -> schedulerItems = result.value
                else -> schedulerError = result.messageOrNull() ?: if (result == ApiResult.Offline) "网络连接失败" else "加载调度日志失败"
            }
        }
    }

    LaunchedEffect(Unit) { loadNotifyFirst() }
    LaunchedEffect(tab) { if (tab == "scheduler" && !schedulerLoaded) loadSchedulerFirst() }
    val density = LocalDensity.current
    val collapsePx = with(density) { 72.dp.toPx() }
    val collapse = remember(listState.firstVisibleItemIndex, listState.firstVisibleItemScrollOffset) {
        smoothstep(0f, 1f, if (listState.firstVisibleItemIndex > 0) 1f else (listState.firstVisibleItemScrollOffset / collapsePx).coerceIn(0f, 1f))
    }
    LaunchedEffect(chrome.scrollToTopTick) { if (chrome.scrollToTopTick > 0) listState.animateScrollToItem(0) }

    ScreenScaffold(
        title = "日志", subtitle = if (isIosParity) null else "$serverName · 时区 $timezone", collapse = collapse,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
        showDock = showDock, dockItems = chrome.dockItems, selectedDockIndex = chrome.selectedDockIndex,
        onDockSelect = chrome.onDockSelect, onDockReselect = chrome.onDockReselect, navPrefs = chrome.prefs,
        navigationIcon = leadingNavigationIcon,
        actions = listOf(TopBarAction(Icons.Rounded.Refresh, "刷新日志", {
            if (tab == "notify") loadNotifyFirst() else loadSchedulerFirst()
        }, enabled = !(if (tab == "notify") notifyLoading else schedulerLoading))),
        modals = {
            if (!wideLayout) {
                notifyDetail?.let { entry ->
                    LogDetailDialog(
                        title = "通知日志详情", lines = notifyDetailLines(entry),
                        onDismiss = { notifyDetail = null },
                        onCopy = { copyRedacted(context, notifyCopyText(entry)) },
                    )
                }
                schedulerDetail?.let { entry ->
                    LogDetailDialog(
                        title = "调度日志详情", lines = schedulerDetailLines(entry),
                        onDismiss = { schedulerDetail = null },
                        onCopy = { copyRedacted(context, schedulerCopyText(entry)) },
                    )
                }
            }
        },
    ) { padding ->
        Row(Modifier.fillMaxSize()) {
        LazyColumn(
            state = listState,
            modifier = if (wideLayout) Modifier.weight(1f).fillMaxHeight() else Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = padding.calculateStartPadding(layoutDirection), end = padding.calculateEndPadding(layoutDirection), top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            item(key = "tabs") {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SegChip("通知日志", tab == "notify") { tab = "notify" }
                    SegChip("调度日志", tab == "scheduler") { tab = "scheduler" }
                }
            }
            if (tab == "notify") {
                item(key = "filters") {
                    SectionCard(contentPadding = 12.dp) {
                        AppTextField(subFilter, { subFilter = it }, "订阅 ID（可选）", Modifier.fillMaxWidth())
                        Spacer(Modifier.height(8.dp))
                        Row(
                            Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 2.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            SegChip("全部渠道", channel == null) { channel = null }
                            CHANNELS.forEach { c -> SegChip(c, channel == c) { channel = if (channel == c) null else c } }
                            Spacer(Modifier.width(4.dp))
                        }
                        Spacer(Modifier.height(6.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            SegChip("全部状态", statusFilter == null) { statusFilter = null }
                            SegChip("成功", statusFilter == "success") { statusFilter = if (statusFilter == "success") null else "success" }
                            SegChip("失败", statusFilter == "failed") { statusFilter = if (statusFilter == "failed") null else "failed" }
                        }
                        Spacer(Modifier.height(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            AppButton("应用筛选", { appliedSub = subFilter; loadNotifyFirst() }, Modifier.weight(1f))
                            AppButton("重置", { subFilter = ""; appliedSub = ""; channel = null; statusFilter = null; loadNotifyFirst() }, Modifier.weight(1f), secondary = true)
                        }
                    }
                }
                if (!notifyNote.isNullOrBlank()) item(key = "note") { InfoBanner(notifyNote!!) }
                if (!notifyError.isNullOrBlank()) item(key = "error") { ErrorBanner(notifyError!!, onRetry = { if (notifyItems.isEmpty()) loadNotifyFirst() else loadNotifyMore() }) }
                if (notifyLoading) item(key = "loading") { Text("正在加载通知日志…", color = colors.secondaryText, fontSize = 13.sp, modifier = Modifier.padding(12.dp)) }
                else if (notifyLoaded && notifyItems.isEmpty() && notifyError.isNullOrBlank()) item(key = "empty") { EmptyState("暂无通知日志", "调整筛选条件或稍后刷新。") }
                items(notifyItems, key = { it.key.ifBlank { it.timestamp + it.channel + it.subId } }) { entry ->
                    val rowSelected = wideLayout && (notifyDetail?.key == entry.key || (selectedNotifyId != null && selectedNotifyId == entry.key))
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp))
                            .background(if (rowSelected && isIosParity) iosPalette.rowSelected else colors.cardSurface)
                            .clickable {
                                notifyDetail = entry
                                onSelectNotifyId?.invoke(entry.key)
                            }.padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Pill(if (entry.status == "success") "成功" else "失败", if (entry.status == "success") colors.online else colors.danger)
                                Spacer(Modifier.width(6.dp))
                                Text(entry.channel.ifBlank { "未知渠道" }, color = colors.secondaryText, fontSize = 11.sp)
                            }
                            Text(LogRedactor.redact(entry.title ?: entry.content ?: "（无内容）"), color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp))
                            Text(formatLogTime(entry.timestamp, timezone) + " · 订阅 ${entry.subId.ifBlank { "未知" }}", color = colors.tertiaryText, fontSize = 11.sp, modifier = Modifier.padding(top = 2.dp))
                            if (!entry.error.isNullOrBlank()) Text(LogRedactor.redact(entry.error), color = colors.danger, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
                if (notifyLoaded && nextCursor != null) item(key = "more") {
                    AppButton(if (notifyLoadingMore) "加载中…" else "加载更多", { appliedSub = subFilter; loadNotifyMore() }, Modifier.fillMaxWidth(), enabled = !notifyLoadingMore, secondary = true)
                }
            } else {
                if (!schedulerError.isNullOrBlank()) item(key = "error") { ErrorBanner(schedulerError!!, onRetry = { loadSchedulerFirst() }) }
                if (schedulerLoading) item(key = "loading") { Text("正在加载调度日志…", color = colors.secondaryText, fontSize = 13.sp, modifier = Modifier.padding(12.dp)) }
                else if (schedulerLoaded && schedulerItems.isEmpty() && schedulerError.isNullOrBlank()) item(key = "empty") { EmptyState("暂无调度日志", "服务端尚未记录调度运行。") }
                items(schedulerItems, key = { it.key.ifBlank { it.startedAt } }) { entry ->
                    val rowSelected = wideLayout && (schedulerDetail?.key == entry.key || (selectedSchedulerId != null && selectedSchedulerId == entry.key))
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp))
                            .background(if (rowSelected && isIosParity) iosPalette.rowSelected else colors.cardSurface)
                            .clickable {
                                schedulerDetail = entry
                                onSelectSchedulerId?.invoke(entry.key)
                            }.padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Pill(entry.status, when (entry.status) { "ok" -> colors.online; "partial" -> colors.amber; else -> colors.danger })
                                Spacer(Modifier.width(6.dp))
                                Text("耗时 ${duration(entry.startedAt, entry.finishedAt)}", color = colors.secondaryText, fontSize = 11.sp)
                            }
                            Text(formatLogTime(entry.startedAt, entry.timezone.ifBlank { timezone }), color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(top = 4.dp))
                            Text("扫描 ${entry.checkedCount} · 匹配 ${entry.matchedCount} · 自动续订 ${entry.autoRenewedCount} · 发送 ${entry.sentCount}", color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.padding(top = 2.dp))
                            Text("失败：${entry.failedCount?.toString() ?: "未知"}" + (entry.reason?.takeIf { it.isNotBlank() }?.let { " · ${LogRedactor.redact(it)}" } ?: ""), color = if ((entry.failedCount ?: 0) > 0) colors.danger else colors.tertiaryText, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                }
            }
            item(key = "tail") { Spacer(Modifier.height(20.dp)) }
        }
        if (wideLayout) {
            Box(
                Modifier.weight(0.46f).fillMaxHeight().padding(
                    start = 4.dp, end = 16.dp,
                    top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding(),
                )
            ) {
                InlineLogDetail(
                    notifyEntry = if (tab == "notify") notifyDetail else null,
                    schedulerEntry = if (tab == "scheduler") schedulerDetail else null,
                    onCopy = { copyRedacted(context, it) },
                    onClose = {
                        if (tab == "notify") { notifyDetail = null; onSelectNotifyId?.invoke(null) }
                        else { schedulerDetail = null; onSelectSchedulerId?.invoke(null) }
                    },
                )
            }
        }
        }
    }
}

private fun notifyDetailLines(entry: NotifyLogEntry): List<Pair<String, String>> = listOf(
    "时间" to LogRedactor.redact(entry.timestamp),
    "订阅" to LogRedactor.redact(entry.subId.ifBlank { "未知" }),
    "规则" to LogRedactor.redact(entry.ruleId ?: "未知"),
    "渠道" to LogRedactor.redact(entry.channel.ifBlank { "未知" }),
    "状态" to if (entry.status == "success") "成功" else "失败",
    "标题" to LogRedactor.redact(entry.title),
    "内容" to LogRedactor.redact(entry.content),
    "错误" to LogRedactor.redact(entry.error),
)

private fun notifyCopyText(entry: NotifyLogEntry): String = buildString {
    appendLine("时间: ${entry.timestamp}"); appendLine("订阅: ${entry.subId}"); appendLine("渠道: ${entry.channel}")
    appendLine("状态: ${entry.status}"); appendLine("标题: ${entry.title}"); appendLine("内容: ${entry.content}"); appendLine("错误: ${entry.error}")
}

private fun schedulerDetailLines(entry: SchedulerLogEntry): List<Pair<String, String>> = listOf(
    "开始" to LogRedactor.redact(entry.startedAt),
    "结束" to LogRedactor.redact(entry.finishedAt),
    "耗时" to duration(entry.startedAt, entry.finishedAt),
    "时区" to entry.timezone,
    "当前时段" to entry.currentHour.ifBlank { "未知" },
    "允许时段" to entry.configuredHours.joinToString(", ").ifBlank { "未知（每整点）" },
    "是否在窗口" to if (entry.inWindow) "是" else "否",
    "扫描 / 匹配 / 去重" to "${entry.checkedCount} / ${entry.matchedCount} / ${entry.dedupedCount}",
    "发送 / 自动续订" to "${entry.sentCount} / ${entry.autoRenewedCount}",
    "投递尝试 / 成功 / 失败" to listOf(entry.attempted, entry.successCount, entry.failedCount).joinToString(" / ") { it?.toString() ?: "未知" },
    "状态" to entry.status,
    "原因" to LogRedactor.redact(entry.reason ?: "未知"),
    "上下文" to LogRedactor.redact(entry.extra?.toString() ?: "未知"),
)

private fun schedulerCopyText(entry: SchedulerLogEntry): String = buildString {
    appendLine("开始: ${entry.startedAt}"); appendLine("状态: ${entry.status}"); appendLine("时区: ${entry.timezone}")
    appendLine("扫描: ${entry.checkedCount} 匹配: ${entry.matchedCount} 发送: ${entry.sentCount} 自动续订: ${entry.autoRenewedCount}")
    appendLine("原因: ${entry.reason ?: "未知"}"); appendLine("上下文: ${entry.extra}")
}

@Composable
private fun InlineLogDetail(
    notifyEntry: NotifyLogEntry?, schedulerEntry: SchedulerLogEntry?, onCopy: (String) -> Unit, onClose: () -> Unit,
) {
    val colors = AppTheme.colors
    val title = when { notifyEntry != null -> "通知日志详情"; schedulerEntry != null -> "调度日志详情"; else -> "日志详情" }
    val lines = notifyEntry?.let { notifyDetailLines(it) } ?: schedulerEntry?.let { schedulerDetailLines(it) } ?: emptyList()
    val copyText = notifyEntry?.let { notifyCopyText(it) } ?: schedulerEntry?.let { schedulerCopyText(it) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(end = 12.dp)) {
        if (lines.isEmpty()) {
            SectionCard(title = title) {
                Text("选择左侧一条日志查看脱敏详情；宽屏下从右侧面板展开，不遮挡列表。", color = colors.secondaryText, fontSize = 13.sp)
            }
        } else {
            SectionCard(title = title) {
                lines.forEach { (label, value) ->
                    Text(label, color = colors.secondaryText, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))
                    Text(LogRedactor.redact(value).ifBlank { "未知" }, color = colors.onBackground, fontSize = 13.sp)
                }
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (copyText != null) AppButton("复制脱敏内容", { onCopy(copyText) }, Modifier.weight(1f), secondary = true)
                    AppButton("关闭", onClose, Modifier.weight(1f), secondary = true)
                }
            }
        }
    }
}

@Composable
private fun SegChip(label: String, selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(label, color = if (selected) Color.White else colors.onBackground, fontSize = 13.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2).clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 7.dp))
}

private fun formatLogTime(raw: String, timezone: String): String {
    val instant = runCatching { Instant.parse(raw) }.getOrNull() ?: return raw.ifBlank { "时间未知" }
    val zone = runCatching { ZoneId.of(timezone) }.getOrDefault(ZoneId.of("Asia/Shanghai"))
    return instant.atZone(zone).format(DateTimeFormatter.ofPattern("MM-dd HH:mm:ss"))
}

private fun duration(start: String, end: String): String {
    val s = runCatching { Instant.parse(start) }.getOrNull() ?: return "未知"
    val e = runCatching { Instant.parse(end) }.getOrNull() ?: return "未知"
    val ms = Duration.between(s, e).toMillis()
    return if (ms < 0) "未知" else if (ms < 1000) "${ms}ms" else "%.2fs".format(ms / 1000.0)
}

@Composable
private fun LogDetailDialog(title: String, lines: List<Pair<String, String>>, onDismiss: () -> Unit, onCopy: () -> Unit) {
    val colors = AppTheme.colors
    AppDialog(
        show = true,
        title = title,
        confirmText = "复制脱敏内容",
        dismissText = "关闭",
        onConfirm = { onCopy(); onDismiss() },
        onDismiss = onDismiss,
    ) {
        Column(Modifier.height(360.dp).verticalScroll(rememberScrollState())) {
            lines.forEach { (label, value) ->
                Text(label, color = colors.secondaryText, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 6.dp))
                Text(LogRedactor.redact(value).ifBlank { "未知" }, color = colors.onBackground, fontSize = 13.sp)
            }
        }
    }
}

private fun copyRedacted(context: Context, raw: String) {
    val manager = context.getSystemService(ClipboardManager::class.java) ?: return
    manager.setPrimaryClip(ClipData.newPlainText("SubsTracker 脱敏日志", LogRedactor.redact(raw)))
}
