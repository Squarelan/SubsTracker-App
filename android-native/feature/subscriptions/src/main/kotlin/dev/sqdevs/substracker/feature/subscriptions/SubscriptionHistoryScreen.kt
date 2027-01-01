package dev.sqdevs.substracker.feature.subscriptions

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Restore
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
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
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.smoothstep
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.formatAmount
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.messageOrNull
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionHistoryPage
import java.time.Instant

@Composable
fun SubscriptionHistoryScreen(
    stateName: String,
    serverName: String,
    timezone: String,
    chrome: ShellChrome,
    onBack: () -> Unit,
    load: (cursor: String?, query: String?, (ApiResult<SubscriptionHistoryPage>) -> Unit) -> Unit,
    onRestore: (id: String, expectedRevision: Int, (Boolean, String?) -> Unit) -> Unit,
) {
    val colors = AppTheme.colors
    val isTrash = stateName == "trashed"
    var query by remember { mutableStateOf("") }
    var appliedQuery by remember { mutableStateOf("") }
    var items by remember { mutableStateOf<List<Subscription>>(emptyList()) }
    var cursor by remember { mutableStateOf<String?>(null) }
    var nextCursor by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(false) }
    var loadingMore by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var loaded by remember { mutableStateOf(false) }
    var restoreTarget by remember { mutableStateOf<Subscription?>(null) }
    var restoring by remember { mutableStateOf(false) }
    val listState = rememberLazyListState()
    val density = LocalDensity.current
    val collapsePx = with(density) { 56.dp.toPx() }

    fun loadFirst(q: String) {
        if (loading) return
        loading = true; error = null; loaded = true
        load(null, q.ifBlank { null }) { result ->
            loading = false
            when (result) {
                is ApiResult.Success -> {
                    items = result.value.items
                    nextCursor = result.value.nextCursor
                    cursor = result.value.nextCursor
                }
                else -> {
                    error = when (result) {
                        ApiResult.Offline -> "网络连接失败，无法读取${if (isTrash) "回收站" else "归档"}"
                        is ApiResult.Failure -> if (result.status == 410) "该记录已过期，无法恢复" else result.message
                        else -> result.messageOrNull() ?: "加载失败"
                    }
                    items = emptyList(); nextCursor = null
                }
            }
        }
    }
    fun loadMore() {
        val c = cursor ?: return
        if (loadingMore || nextCursor == null) return
        loadingMore = true; error = null
        load(c, appliedQuery.ifBlank { null }) { result ->
            loadingMore = false
            when (result) {
                is ApiResult.Success -> {
                    val existing = items.map { it.id }.toSet()
                    items = items + result.value.items.filterNot { it.id in existing }
                    nextCursor = result.value.nextCursor
                    cursor = result.value.nextCursor
                }
                else -> error = result.messageOrNull() ?: "加载更多失败"
            }
        }
    }

    LaunchedEffect(stateName, serverName) { loadFirst("") }

    val collapse = remember(listState.firstVisibleItemIndex, listState.firstVisibleItemScrollOffset) {
        smoothstep(0f, 1f, if (listState.firstVisibleItemIndex > 0) 1f else (listState.firstVisibleItemScrollOffset / collapsePx).coerceIn(0f, 1f))
    }

    ScreenScaffold(
        title = if (isTrash) "回收站" else "已归档",
        subtitle = serverName, collapse = collapse, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
        showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
        modals = {
            restoreTarget?.let { sub ->
                AppDialog(
                    show = true, title = if (isTrash) "恢复此订阅？" else "取消归档？",
                    summary = "实例：$serverName\n订阅：${sub.name}（${sub.id.take(12)}）\n" +
                        (if (isTrash) "剩余清理时间以服务端 purgeAt 为准；若已过期，恢复会按保留记录处理，不补发通知、不重扣款。" else "归档没有 7 天期限，恢复后重新加入订阅列表。"),
                    confirmText = if (restoring) "恢复中…" else "恢复",
                    onConfirm = {
                        if (restoring) return@AppDialog
                        restoring = true
                        onRestore(sub.id, sub.revision) { ok, msg ->
                            restoring = false
                            restoreTarget = null
                            if (ok) { items = items.filterNot { it.id == sub.id } }
                            error = if (ok) null else (msg ?: "恢复失败")
                        }
                    },
                    onDismiss = { if (!restoring) restoreTarget = null },
                )
            }
        },
    ) { padding ->
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            item(key = "search") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    AppTextField(query, { query = it }, "搜索名称、分类或备注", Modifier.weight(1f))
                    Spacer(Modifier.width(8.dp))
                    GlassAction(Icons.Rounded.Search, "搜索", { appliedQuery = query; loadFirst(query) }, tint = colors.accent)
                }
            }
            if (isTrash) {
                item(key = "note") { InfoBanner("回收站项目按服务端入站时间保留 168 小时（7 天），以 purgeAt 为准；本地时钟仅作展示，不能提前删除或补发。") }
            } else {
                item(key = "note") { InfoBanner("归档记录没有 7 天期限，可随时恢复到正常订阅；恢复前会再次确认。") }
            }
            if (!error.isNullOrBlank()) {
                item(key = "error") { ErrorBanner(error!!, onRetry = { loadFirst(appliedQuery) }) }
            }
            if (loading) {
                item(key = "loading") { Text("正在加载…", color = colors.secondaryText, fontSize = 13.sp, modifier = Modifier.padding(16.dp)) }
            } else if (loaded && items.isEmpty() && error.isNullOrBlank()) {
                item(key = "empty") { EmptyState(if (appliedQuery.isBlank()) "暂无${if (isTrash) "回收站" else "归档"}记录" else "没有匹配的历史记录", "可以修改搜索词后重试。", if (appliedQuery.isNotBlank()) "清空搜索" else null, if (appliedQuery.isNotBlank()) ({ query = ""; appliedQuery = ""; loadFirst("") }) else null) }
            } else {
                items(items, key = { it.id }) { sub ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(colors.cardSurface).padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        SubscriptionIconBadge(sub, 44.dp)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(sub.name.ifBlank { "未命名订阅" }, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                            Text("${sub.category.ifBlank { "未分类" }} · ${sub.periodLabel} · 到期 ${sub.expiryLabel}", color = colors.secondaryText, fontSize = 12.sp)
                            Text(if (sub.amount == null) "未定价" else formatAmount(sub.amount, sub.currency), color = colors.onBackground, fontSize = 13.sp)
                            val purge = sub.purgeAt
                            if (isTrash && !purge.isNullOrBlank()) {
                                val instant = runCatching { Instant.parse(purge) }.getOrNull()
                                val hoursLeft = instant?.let { ((it.epochSecond - Instant.now().epochSecond) / 3600).coerceAtLeast(0) }
                                Text("服务端清理时间：$purge" + (hoursLeft?.let { " · 约剩 $it 小时" } ?: ""), color = colors.amber, fontSize = 11.sp)
                            }
                            sub.processedAt?.takeIf { it.isNotBlank() }?.let { Text("入站/处理：$it", color = colors.tertiaryText, fontSize = 11.sp) }
                        }
                        Column(horizontalAlignment = Alignment.End) {
                            Pill(if (isTrash) "回收站" else "已归档", colors.amber)
                            Spacer(Modifier.height(6.dp))
                            AppButton("恢复", { restoreTarget = sub }, secondary = true)
                        }
                    }
                }
                if (nextCursor != null) {
                    item(key = "more") {
                        AppButton(if (loadingMore) "加载中…" else "加载更多", { loadMore() }, Modifier.fillMaxWidth(), enabled = !loadingMore, secondary = true)
                    }
                }
            }
            item(key = "tail") { Spacer(Modifier.height(20.dp)) }
        }
    }
}
