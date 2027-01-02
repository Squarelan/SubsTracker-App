package dev.sqdevs.substracker.feature.dashboard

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
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Icon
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
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.EmptyState
import dev.sqdevs.substracker.design.components.ErrorBanner
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.components.ReferenceHairline
import dev.sqdevs.substracker.design.components.ReferenceSection
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.ReferenceWorkspace
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.rememberScrollCollapse
import dev.sqdevs.substracker.design.glass.smoothstep
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker.domain.logic.DashboardPaymentEntry
import dev.sqdevs.substracker.domain.logic.DashboardPriceState
import dev.sqdevs.substracker.domain.logic.DashboardUpcomingEntry
import dev.sqdevs.substracker.domain.logic.calendarDayFromInstant
import dev.sqdevs.substracker.domain.logic.formatAmount
import dev.sqdevs.substracker.domain.logic.formatDashboardPrice
import dev.sqdevs.substracker.domain.logic.formatExpiryCountdown
import dev.sqdevs.substracker.domain.logic.formatPaymentSubtitle
import dev.sqdevs.substracker.domain.logic.paymentEntries
import dev.sqdevs.substracker.domain.logic.resolveCalendarDay
import dev.sqdevs.substracker.domain.logic.resolveUpcomingDisplay
import dev.sqdevs.substracker.domain.logic.upcomingEntries
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.ExpenseSlice
import dev.sqdevs.substracker.domain.model.Subscription
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.time.LocalDate

@Composable
fun DashboardScreen(
    stats: DashboardStats?,
    loading: Boolean,
    error: String?,
    timezone: String,
    serverName: String,
    subscriptions: List<Subscription>,
    chrome: ShellChrome,
    onRefresh: () -> Unit,
    onOpenSubscription: (String) -> Unit,
    leadingNavigationIcon: (@Composable () -> Unit)? = null,
    showDock: Boolean = true,
) {
    val layoutDirection = LocalLayoutDirection.current
    val colors = AppTheme.colors
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val listState = rememberLazyListState()
    var narrowTab by rememberSaveable { mutableStateOf("upcoming") }
    var chartTab by rememberSaveable { mutableStateOf("category") }
    var selectedCategory by rememberSaveable { mutableStateOf<String?>(null) }
    val density = LocalDensity.current
    val largeFont = density.fontScale >= 1.5f
    val collapsePx = with(density) { 72.dp.toPx() }
    val collapse = smoothstep(0f, 1f, rememberScrollCollapse(listState, collapsePx))
    LaunchedEffect(chrome.scrollToTopTick) { if (chrome.scrollToTopTick > 0) listState.animateScrollToItem(0) }
    val tz = stats?.timezone?.takeIf { it.isNotBlank() } ?: timezone

    ScreenScaffold(
        title = "仪表盘",
        subtitle = if (isIosParity) null else "$serverName · $tz" + if (loading) " · 刷新中…" else "",
        collapse = collapse,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
        showDock = showDock, dockItems = chrome.dockItems, selectedDockIndex = chrome.selectedDockIndex,
        onDockSelect = chrome.onDockSelect, onDockReselect = chrome.onDockReselect, navPrefs = chrome.prefs,
        navigationIcon = leadingNavigationIcon,
        actions = listOf(TopBarAction(Icons.Rounded.Refresh, "刷新仪表盘", onRefresh, enabled = !loading)),
    ) { padding ->
        LazyColumn(
            state = listState,
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = padding.calculateStartPadding(layoutDirection), end = padding.calculateEndPadding(layoutDirection), top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding()),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (!error.isNullOrBlank()) item(key = "error") { ErrorBanner(error, onRetry = onRefresh) }
            if (stats == null) {
                item(key = "empty") {
                    if (loading) Text("正在加载仪表盘…", color = colors.secondaryText, modifier = Modifier.padding(24.dp))
                    else EmptyState("暂无仪表盘数据", "点击刷新从服务器读取统计；首次读取失败不会伪造 0 值。", "刷新", onRefresh)
                }
            } else {
                if (isIosParity) {
                    item(key = "schedulerStatus") {
                        val meta = stats.exchangeRatesMeta
                        ReferenceSection(header = serverName, headerTrailing = if (loading) "同步中…" else tz) {
                            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text("调度状态：正常", color = iosPalette.label, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                                    val rateText = if (meta.provider != null || meta.date != null) {
                                        "汇率折算：${meta.provider ?: meta.source.ifBlank { "未知" }} · ${meta.date ?: "待确认"}"
                                    } else "时区 $tz"
                                    Text(rateText, color = iosPalette.secondaryLabel, fontSize = 12.sp, modifier = Modifier.padding(top = 2.dp))
                                }
                                Text(stats.asOf?.take(16)?.replace('T', ' ') ?: "", style = IosReferenceTokens.TabularDate, color = iosPalette.tertiaryLabel)
                            }
                        }
                    }
                    item(key = "iosSummary") {
                        BoxWithConstraints(Modifier.fillMaxWidth()) {
                            val m = ReferenceWorkspace.resolve(maxWidth.value.toInt(), large = largeFont)
                            val cols = m.dashboardMetricColumns
                            val items = listOf(
                                Triple("本月实付", formatAmount(stats.monthlyExpense.amount, "CNY"), trendLabel(stats.monthlyExpense)),
                                Triple("年度实付", formatAmount(stats.yearlyExpense.amount, "CNY"), "月均 " + formatAmount(stats.yearlyExpense.monthlyAverage, "CNY")),
                                Triple("折合每月", formatAmount(stats.recurringExpense.monthly, "CNY"), "年化 " + formatAmount(stats.recurringExpense.yearly, "CNY")),
                                Triple("活跃 / 临期", "${stats.activeSubscriptions.active} / ${stats.activeSubscriptions.expiringSoon}", "7 天内到期 ›"),
                            )
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Text("费用概览", color = iosPalette.secondaryLabel, fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.padding(start = 4.dp))
                                items.chunked(cols).forEach { row ->
                                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        row.forEach { (title, value, cap) ->
                                            val clickableMod = if (title == "活跃 / 临期") {
                                                Modifier.weight(1f).clickable {
                                                    narrowTab = "upcoming"
                                                    scope.launch { listState.animateScrollToItem(3) }
                                                }
                                            } else Modifier.weight(1f)
                                            StatCard(title, value, cap, clickableMod)
                                        }
                                        repeat(cols - row.size) { Spacer(Modifier.weight(1f)) }
                                    }
                                }
                            }
                        }
                    }
                    item(key = "iosCharts") {
                        BoxWithConstraints(Modifier.fillMaxWidth()) {
                            val m = ReferenceWorkspace.resolve(maxWidth.value.toInt(), large = largeFont)
                            if (m.chartsSideBySide) {
                                ReferenceSection(header = "支出分布") {
                                    Row(Modifier.fillMaxWidth().padding(16.dp), horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                                        Box(Modifier.weight(1f)) { HorizontalBarSliceList("按分类", stats.expenseByCategory) }
                                        Box(Modifier.weight(1f)) { HorizontalBarSliceList("按类型", stats.expenseByType) }
                                    }
                                }
                            } else {
                                ReferenceSection(header = "支出分布") {
                                    Column(Modifier.fillMaxWidth().padding(14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(iosPalette.fillTertiary).padding(2.dp)) {
                                            listOf("category" to "按分类", "type" to "按类型").forEach { (k, label) ->
                                                val sel = chartTab == k
                                                Box(
                                                    Modifier.weight(1f).clip(RoundedCornerShape(8.dp))
                                                        .background(if (sel) iosPalette.groupedSurface else Color.Transparent)
                                                        .clickable { chartTab = k }
                                                        .padding(vertical = 6.dp),
                                                    contentAlignment = Alignment.Center,
                                                ) {
                                                    Text(label, color = iosPalette.label, fontSize = 13.sp, fontWeight = if (sel) FontWeight.SemiBold else FontWeight.Normal)
                                                }
                                            }
                                        }
                                        if (chartTab == "category") HorizontalBarSliceList(null, stats.expenseByCategory)
                                        else HorizontalBarSliceList(null, stats.expenseByType)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    item(key = "summary") { SummaryCards(stats) }
                    item(key = "slices") { Charts(stats, selectedCategory) { selectedCategory = if (selectedCategory == it) null else it } }
                }
                val wide = false
                item(key = "lists") {
                    BoxWithConstraints(Modifier.fillMaxWidth()) {
                        val isWide = maxWidth >= 720.dp
                        val upcoming = stats.upcomingEntries()
                        val payments = stats.paymentEntries()
                        if (isWide) {
                            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                Box(Modifier.weight(1f)) { UpcomingCard(upcoming, tz, subscriptions, onOpenSubscription) }
                                Box(Modifier.weight(1f)) { PaymentsCard(payments, tz, subscriptions, onOpenSubscription) }
                            }
                        } else {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    SegChip("7 天内到期", narrowTab == "upcoming") { narrowTab = "upcoming" }
                                    SegChip("过去 7 天已付", narrowTab == "payments") { narrowTab = "payments" }
                                }
                                if (narrowTab == "upcoming") UpcomingCard(upcoming, tz, subscriptions, onOpenSubscription)
                                else PaymentsCard(payments, tz, subscriptions, onOpenSubscription)
                            }
                        }
                    }
                }
                item(key = "exchange") {
                    val meta = stats.exchangeRatesMeta
                    if (meta.source.isNotBlank() || meta.date != null) {
                        val stale = meta.date?.let { d ->
                            runCatching { LocalDate.parse(d.take(10)).isBefore(LocalDate.now().minusDays(7)) }.getOrDefault(false)
                        } ?: false
                        SectionCard(title = "汇率与统计口径") {
                            Text("来源：${meta.source.ifBlank { "未知" }}" + (meta.provider?.let { " · $it" } ?: ""), color = colors.onBackground, fontSize = 13.sp)
                            Text("日期：${meta.date ?: "未知"}", color = colors.secondaryText, fontSize = 12.sp)
                            if (stale) Text("汇率日期较早，可能已失效；未提供可靠折算的金额不会补 0。", color = colors.amber, fontSize = 12.sp)
                            Text("统计时间：${stats.asOf ?: "待确认"} · 时区 $tz", color = colors.tertiaryText, fontSize = 11.sp)
                        }
                    }
                }
            }
            item(key = "tail") { Spacer(Modifier.height(20.dp)) }
        }
    }
}

@Composable
private fun SummaryCards(stats: DashboardStats) {
    val colors = AppTheme.colors
    val monthly = stats.monthlyExpense
    val yearly = stats.yearlyExpense
    val recurring = stats.recurringExpense
    val active = stats.activeSubscriptions
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        if (maxWidth >= 900.dp) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                StatCard("本月实付", formatAmount(monthly.amount, "CNY"), trendLabel(monthly), Modifier.weight(1f))
                StatCard("本年实付", formatAmount(yearly.amount, "CNY"), "月均 " + formatAmount(yearly.monthlyAverage, "CNY"), Modifier.weight(1f))
                StatCard("活跃周期折算", formatAmount(recurring.monthly, "CNY") + "/月", "年化 " + formatAmount(recurring.yearly, "CNY"), Modifier.weight(1f))
                StatCard("活跃 / 总数 · 临期", "${active.active} / ${active.total} · ${active.expiringSoon}", "仅活跃周期计入折算；永久与一次性不计入", Modifier.weight(1f))
            }
        } else {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StatCard("本月实付", formatAmount(monthly.amount, "CNY"), trendLabel(monthly), Modifier.weight(1f))
                    StatCard("本年实付", formatAmount(yearly.amount, "CNY"), "月均 " + formatAmount(yearly.monthlyAverage, "CNY"), Modifier.weight(1f))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StatCard("活跃周期折算", formatAmount(recurring.monthly, "CNY") + "/月", "年化 " + formatAmount(recurring.yearly, "CNY"), Modifier.weight(1f))
                    StatCard("活跃 / 总数 · 临期", "${active.active} / ${active.total} · ${active.expiringSoon}", "仅活跃周期计入折算；永久与一次性不计入", Modifier.weight(1f))
                }
            }
        }
    }
}

private fun trendLabel(m: dev.sqdevs.substracker.domain.model.MonthlyExpense): String {
    if (m.amount == 0.0 && m.trend == 0.0 && m.trendDirection == "flat") return "本月暂无实付或缺少上月基数"
    return when (m.trendDirection) {
        "up" -> "较上月 +${"%.1f".format(m.trend)}%"
        "down" -> "较上月 -${"%.1f".format(kotlin.math.abs(m.trend))}%"
        else -> "与上月持平 / 缺少环比基数"
    }
}

@Composable
private fun StatCard(title: String, value: String, caption: String, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    Column(modifier.clip(RoundedCornerShape(20.dp)).background(colors.cardSurface).padding(14.dp)) {
        Text(title, color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        Text(value, color = colors.onBackground, fontSize = 20.sp, fontWeight = FontWeight.Bold, maxLines = 2, modifier = Modifier.padding(top = 4.dp))
        Text(caption, color = colors.tertiaryText, fontSize = 11.sp, maxLines = 3, modifier = Modifier.padding(top = 4.dp))
    }
}

private val chartPalette = listOf(
    Color(0xFF4C8DFF), Color(0xFF22C55E), Color(0xFFF59E0B), Color(0xFFEF4444),
    Color(0xFFA855F7), Color(0xFF14B8A6), Color(0xFFEC4899), Color(0xFF84CC16),
)

@Composable
private fun Charts(stats: DashboardStats, selectedCategory: String?, onSelect: (String?) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        if (maxWidth >= 900.dp) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(Modifier.weight(1f)) { CategoryChartCard(stats, selectedCategory, onSelect) }
                Box(Modifier.weight(1f)) { TypeChartCard(stats) }
            }
        } else {
            Column {
                CategoryChartCard(stats, selectedCategory, onSelect)
                Spacer(Modifier.height(14.dp))
                TypeChartCard(stats)
            }
        }
    }
}

@Composable
private fun CategoryChartCard(stats: DashboardStats, selectedCategory: String?, onSelect: (String?) -> Unit) {
    val colors = AppTheme.colors
    val categoryTotal = stats.expenseByCategory.sumOf { it.amount }.takeIf { it > 0 } ?: 0.0
    SectionCard(title = "年度支出分类") {
        if (stats.expenseByCategory.isEmpty() || categoryTotal <= 0.0) {
            Text("暂无分类支出数据，不绘制虚假圆环。", color = colors.secondaryText, fontSize = 13.sp)
        } else {
            Row(verticalAlignment = Alignment.CenterVertically) {
                DonutChart(stats.expenseByCategory, selectedCategory, Modifier.size(172.dp))
                Spacer(Modifier.width(16.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    stats.expenseByCategory.forEachIndexed { i, slice ->
                        val selected = selectedCategory == slice.label
                        Row(
                            Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp))
                                .clickable(role = Role.Button) { onSelect(slice.label) }
                                .semantics { contentDescription = "${slice.label}，${formatAmount(slice.amount, "CNY")}，占比 ${slice.percentage}%" }
                                .padding(horizontal = 6.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(Modifier.size(9.dp).clip(RoundedCornerShape(50)).background(chartPalette[i % chartPalette.size]))
                            Spacer(Modifier.width(7.dp))
                            Text(slice.label, color = if (selected) colors.accent else colors.onBackground, fontSize = 12.sp, fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                            Text("${slice.percentage}%", color = colors.secondaryText, fontSize = 11.sp)
                        }
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
            val selected = stats.expenseByCategory.firstOrNull { it.label == selectedCategory }
            if (selected != null) {
                Text("${selected.label} · ${formatAmount(selected.amount, "CNY")} · ${selected.percentage}%（再次点击图例复位）", color = colors.accent, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            } else {
                Text("点击图例选中分类，再次点击复位。", color = colors.tertiaryText, fontSize = 11.sp)
            }
        }
    }
}

@Composable
private fun TypeChartCard(stats: DashboardStats) {
    val colors = AppTheme.colors
    SectionCard(title = "类型分布") {
        if (stats.expenseByType.isEmpty()) {
            Text("暂无类型分布数据。", color = colors.secondaryText, fontSize = 13.sp)
        } else {
            val maxAmount = stats.expenseByType.maxOfOrNull { it.amount }?.takeIf { it > 0 } ?: 1.0
            stats.expenseByType.forEachIndexed { i, slice ->
                Column(Modifier.padding(vertical = 6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(slice.label, color = colors.onBackground, fontSize = 13.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.width(92.dp))
                        Box(Modifier.weight(1f).height(10.dp).clip(RoundedCornerShape(50)).background(colors.fill2)) {
                            Box(Modifier.fillMaxWidth((slice.amount / maxAmount).coerceIn(0.02, 1.0).toFloat()).height(10.dp).clip(RoundedCornerShape(50)).background(chartPalette[i % chartPalette.size]))
                        }
                        Spacer(Modifier.width(8.dp))
                        Text("${formatAmount(slice.amount, "CNY")} · ${slice.percentage}%", color = colors.onBackground, fontSize = 12.sp, maxLines = 1)
                    }
                }
            }
        }
    }
}

@Composable
private fun DonutChart(slices: List<ExpenseSlice>, selectedLabel: String?, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    val total = slices.sumOf { it.amount }.takeIf { it > 0 } ?: 1.0
    Box(modifier, contentAlignment = Alignment.Center) {
        androidx.compose.foundation.Canvas(Modifier.fillMaxSize()) {
            val stroke = Stroke(width = 22.dp.toPx(), cap = StrokeCap.Butt)
            val inset = 14.dp.toPx()
            val arcSize = Size(size.width - inset * 2, size.height - inset * 2)
            val topLeft = Offset(inset, inset)
            var start = -90f
            slices.forEachIndexed { i, slice ->
                val sweep = (slice.amount / total * 360.0).toFloat()
                val selected = selectedLabel == slice.label
                drawArc(
                    color = chartPalette[i % chartPalette.size].let { if (selectedLabel != null && !selected) it.copy(alpha = 0.35f) else it },
                    startAngle = start,
                    sweepAngle = maxOf(sweep - 1.5f, 0.5f),
                    useCenter = false, topLeft = topLeft, size = arcSize, style = Stroke(width = if (selected) 28.dp.toPx() else 22.dp.toPx(), cap = StrokeCap.Butt),
                )
                start += sweep
            }
        }
        val selected = slices.firstOrNull { it.label == selectedLabel }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(selected?.label ?: "分类占比", color = colors.secondaryText, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(if (selected != null) "${selected.percentage}%" else formatAmount(total, "CNY"), color = colors.onBackground, fontSize = 18.sp, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun UpcomingCard(entries: List<DashboardUpcomingEntry>, timezone: String, subscriptions: List<Subscription>, onOpen: (String) -> Unit) {
    val colors = AppTheme.colors
    val now = Instant.now()
    SectionCard(title = "7 天内到期") {
        if (entries.isEmpty()) {
            Text("未来 7 天内没有到期订阅。", color = colors.secondaryText, fontSize = 13.sp)
        } else {
            entries.forEach { entry ->
                val display = resolveUpcomingDisplay(entry, timezone, now)
                val price = formatDashboardPrice(entry.priceState, entry.amount, entry.currency, subscriptions.firstOrNull { it.id == entry.subscriptionId })
                val resolvedId = entry.subscriptionId?.takeIf { id -> subscriptions.any { it.id == id } }
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                        .clickable(enabled = resolvedId != null) { resolvedId?.let(onOpen) }
                        .padding(vertical = 8.dp, horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(entry.name, color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        val dd = display.days
                        Text(display.subtitle, color = if (dd != null && dd < 0) colors.danger else if (dd != null && dd <= 7) colors.amber else colors.secondaryText, fontSize = 12.sp)
                        if (display.dateDisagreesWithServer) Text("服务端天数与本地日期不一致，已按实例时区复算", color = colors.amber, fontSize = 10.sp)
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        Text(price, color = colors.onBackground, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                        if (resolvedId == null) Text("订阅已失效，仅展示记录", color = colors.tertiaryText, fontSize = 10.sp)
                    }
                }
            }
        }
    }
}

@Composable
private fun PaymentsCard(entries: List<DashboardPaymentEntry>, timezone: String, subscriptions: List<Subscription>, onOpen: (String) -> Unit) {
    val colors = AppTheme.colors
    SectionCard(title = "过去 7 天已付") {
        if (entries.isEmpty()) {
            Text("过去 7 天没有付款记录。", color = colors.secondaryText, fontSize = 13.sp)
        } else {
            entries.forEach { entry ->
                val price = formatDashboardPrice(entry.priceState, entry.amount, entry.currency, subscriptions.firstOrNull { it.id == entry.subscriptionId })
                val resolved = subscriptions.firstOrNull { it.id == entry.subscriptionId }
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp))
                        .clickable(enabled = resolved != null && !entry.subscriptionPurged) { resolved?.let { onOpen(it.id) } }
                        .padding(vertical = 8.dp, horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(entry.name, color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(formatPaymentSubtitle(entry, timezone), color = colors.secondaryText, fontSize = 12.sp)
                        if (entry.subscriptionPurged || resolved == null) Text("订阅已清理，付款记录只读", color = colors.tertiaryText, fontSize = 10.sp)
                    }
                    Text(price, color = colors.onBackground, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

@Composable
private fun SegChip(label: String, selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(
        label, color = if (selected) Color.White else colors.onBackground, fontSize = 13.sp,
        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2)
            .clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 8.dp),
    )
}

@Composable
private fun HorizontalBarSliceList(title: String?, slices: List<ExpenseSlice>) {
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (!title.isNullOrBlank()) {
            Text(title, color = iosPalette.label, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        }
        if (slices.isEmpty()) {
            Text("暂无数据", color = iosPalette.secondaryLabel, fontSize = 13.sp)
        } else {
            val maxAmount = slices.maxOfOrNull { it.amount }?.takeIf { it > 0 } ?: 1.0
            slices.forEach { slice ->
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Text(slice.label, color = iosPalette.label, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        Text("${slice.percentage}%", color = iosPalette.secondaryLabel, fontSize = 12.sp, style = IosReferenceTokens.TabularDate)
                        Spacer(Modifier.width(8.dp))
                        Text(formatAmount(slice.amount, "CNY"), color = iosPalette.label, fontSize = 13.sp, style = IosReferenceTokens.TabularAmount)
                    }
                    Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(50)).background(iosPalette.fillTertiary)) {
                        Box(
                            Modifier.fillMaxWidth((slice.amount / maxAmount).coerceIn(0.03, 1.0).toFloat())
                                .height(6.dp).clip(RoundedCornerShape(50)).background(iosPalette.accent),
                        )
                    }
                }
            }
        }
    }
}
