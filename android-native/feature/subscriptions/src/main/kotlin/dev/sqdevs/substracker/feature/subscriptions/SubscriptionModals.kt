package dev.sqdevs.substracker.feature.subscriptions

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.PauseCircle
import androidx.compose.material.icons.rounded.PlayCircle
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Restore
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Sync
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppSheet
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.iconColor
import dev.sqdevs.substracker.design.theme.subscriptionIconVector
import dev.sqdevs.substracker.domain.logic.ExprParser
import dev.sqdevs.substracker.domain.logic.ExprResult
import dev.sqdevs.substracker.domain.logic.IconColorSpec
import dev.sqdevs.substracker.domain.logic.SubscriptionMode
import dev.sqdevs.substracker.domain.logic.formatAmount
import dev.sqdevs.substracker.domain.logic.iconColors
import dev.sqdevs.substracker.domain.logic.iconGroupLabels
import dev.sqdevs.substracker.domain.logic.iconSymbols
import dev.sqdevs.substracker.domain.logic.isValidIconColorId
import dev.sqdevs.substracker.domain.logic.resolveSubscriptionIcon
import dev.sqdevs.substracker.domain.logic.validateIconCharacter
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

enum class SubscriptionQuickFilter(val label: String) {
    ALL("全部"), ACTIVE("活跃"), SOON("7 天内"), OVERDUE("已逾期"), INACTIVE("已停用")
}

enum class SubscriptionSort(val label: String) {
    EXPIRY_ASC("到期升序"), NAME_ASC("名称升序"), AMOUNT_DESC("金额降序")
}

data class SubscriptionFilter(
    val modes: Set<String> = emptySet(),
    val category: String? = null,
    val customType: String? = null,
    val sort: SubscriptionSort = SubscriptionSort.EXPIRY_ASC,
    val includeAll: Boolean = false,
) {
    val activeCount: Int get() = modes.size + (if (category != null) 1 else 0) + (if (customType != null) 1 else 0) + (if (sort != SubscriptionSort.EXPIRY_ASC) 1 else 0) + (if (includeAll) 1 else 0)
}

@Composable
fun SubscriptionActionsSheet(
    sub: Subscription?,
    onDismiss: () -> Unit,
    onEdit: () -> Unit,
    onClone: () -> Unit,
    onToggle: () -> Unit,
    onRenew: () -> Unit,
    onIcon: () -> Unit,
    onTestNotify: () -> Unit,
    onDelete: () -> Unit,
    onHistory: (() -> Unit)? = null,
) {
    if (sub == null) return
    val colors = AppTheme.colors
    AppSheet(show = true, title = sub.name, onDismiss = onDismiss) {
        ActionRow(Icons.Rounded.Edit, "编辑订阅", onEdit)
        if (sub.canRenew) ActionRow(Icons.Rounded.Sync, "续订", onRenew)
        ActionRow(if (sub.isActive) Icons.Rounded.PauseCircle else Icons.Rounded.PlayCircle, if (sub.isActive) "停用订阅" else "启用订阅", onToggle)
        ActionRow(if (sub.isLifetime) Icons.Rounded.Palette else Icons.Rounded.Palette, "订阅图标", onIcon)
        ActionRow(Icons.Rounded.Add, "复制为新订阅", onClone)
        ActionRow(Icons.Rounded.Notifications, "发送测试通知", onTestNotify)
        if (onHistory != null) ActionRow(Icons.Rounded.Restore, "已归档 / 回收站", onHistory)
        Spacer(Modifier.height(6.dp))
        ActionRow(Icons.Rounded.Delete, "删除订阅", onDelete, destructive = true)
    }
}

@Composable
private fun ActionRow(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, onClick: () -> Unit, destructive: Boolean = false) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(RoundedCornerShape(14.dp))
            .clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = if (destructive) colors.danger else colors.onBackground, modifier = Modifier.size(21.dp))
        Spacer(Modifier.width(12.dp))
        Text(title, color = if (destructive) colors.danger else colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.Medium)
    }
}

@Composable
fun RenewSheet(
    sub: Subscription?,
    timezone: String,
    onDismiss: () -> Unit,
    onSubmit: (RenewRequest) -> Unit,
) {
    if (sub == null) return
    val colors = AppTheme.colors
    val today = remember { Instant.now().atZone(runCatching { ZoneId.of(timezone) }.getOrDefault(ZoneId.of("Asia/Shanghai"))).toLocalDate().toString() }
    var paymentDate by remember(sub.id) { mutableStateOf(today) }
    var multiplierText by remember(sub.id) { mutableStateOf("1") }
    var amountText by remember(sub.id) { mutableStateOf(sub.amount?.let { "%.2f".format(it) } ?: "") }
    var note by remember(sub.id) { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var submitting by remember(sub.id) { mutableStateOf(false) }
    var unknownWriteLocked by remember(sub.id) { mutableStateOf(false) }
    AppSheet(
        show = true,
        title = "续订 · ${sub.name}",
        onDismiss = onDismiss,
        actions = {
            AppButton(
                text = when {
                    unknownWriteLocked -> "结果未知，请先刷新核对"
                    submitting -> "提交中…"
                    else -> "确认续订"
                },
                onClick = {
                    if (submitting || unknownWriteLocked) return@AppButton
                    val mult = multiplierText.toIntOrNull()?.takeIf { it in 1..120 }
                    if (mult == null) { error = "周期倍数需为 1–120 的整数"; return@AppButton }
                    if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(paymentDate)) { error = "付款日期格式应为 YYYY-MM-DD"; return@AppButton }
                    val amount = if (amountText.isBlank()) null else when (val ex = ExprParser.evaluate(amountText)) {
                        is ExprResult.Success -> if (ex.value < 0) { error = "金额不能为负"; return@AppButton } else ex.value
                        is ExprResult.Failure -> { error = ex.error; return@AppButton }
                    }
                    submitting = true
                    onSubmit(RenewRequest(paymentDate, amount, mult, note.ifBlank { null }))
                },
                modifier = Modifier.fillMaxWidth(),
                enabled = !submitting && !unknownWriteLocked,
            )
        },
    ) {
        Text("当前截止：${sub.expiryLabel} · ${sub.periodLabel}", color = colors.secondaryText, fontSize = 13.sp)
        Spacer(Modifier.height(12.dp))
        AppTextField(paymentDate, { paymentDate = it; error = null }, "付款日期（YYYY-MM-DD）", Modifier.fillMaxWidth())
        Spacer(Modifier.height(10.dp))
        AppTextField(multiplierText, { multiplierText = it.filter { c -> c.isDigit() }.take(4); error = null }, "周期倍数（1–120）", Modifier.fillMaxWidth(), keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.Number))
        Spacer(Modifier.height(10.dp))
        AppTextField(amountText, { amountText = it; error = null }, "金额（支持算式，可留空）", Modifier.fillMaxWidth())
        Spacer(Modifier.height(10.dp))
        AppTextField(note, { note = it }, "备注（可选）", Modifier.fillMaxWidth())
        if (!error.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); Text(error!!, color = colors.danger, fontSize = 12.sp) }
        Spacer(Modifier.height(12.dp))
        InfoBanner("续订将新增一笔付款并推进到期日；结果为未知时不会自动重发，请刷新详情核对。")
        Spacer(Modifier.height(8.dp))
    }
}

@Composable
fun IconPickerSheet(
    sub: Subscription?,
    onDismiss: () -> Unit,
    onApply: (SubscriptionIconPreference) -> Unit,
) {
    if (sub == null) return
    val colors = AppTheme.colors
    val dark = AppTheme.isDark
    val existing = sub.iconState?.icon
    var mode by remember(sub.id) { mutableStateOf(existing?.mode ?: "auto") }
    var symbol by remember(sub.id) { mutableStateOf(existing?.value) }
    var character by remember(sub.id) { mutableStateOf(if (existing?.mode == "character") existing.value ?: "" else "") }
    var color by remember(sub.id) { mutableStateOf(existing?.color) }
    var query by remember { mutableStateOf("") }
    var group by remember { mutableStateOf<String?>(null) }
    val charError = if (mode == "character") validateIconCharacter(character) else null
    val autoResolved = resolveSubscriptionIcon(listOf(sub.name, sub.customType, sub.category), null)
    val previewChoice = SubscriptionIconPreference(
        1, mode,
        when (mode) { "symbol" -> symbol ?: autoResolved.value; "character" -> character.ifBlank { null }; else -> null },
        color,
    )
    val preview = resolveSubscriptionIcon(listOf(sub.name, sub.customType, sub.category), previewChoice)
    val filtered = remember(query, group) {
        val q = query.trim().lowercase()
        iconSymbols.filter { spec ->
            (group == null || spec.group == group) &&
                (q.isEmpty() || spec.label.lowercase().contains(q) || spec.id.contains(q))
        }
    }
    AppSheet(
        show = true,
        title = "订阅图标 · ${sub.name}",
        onDismiss = onDismiss,
        actions = {
            AppButton("完成", {
                val choice = when (mode) {
                    "symbol" -> SubscriptionIconPreference(1, "symbol", symbol ?: autoResolved.value, color)
                    "character" -> if (validateIconCharacter(character) == null) SubscriptionIconPreference(1, "character", character, color) else null
                    else -> SubscriptionIconPreference(1, "auto", null, color)
                }
                if (choice != null) onApply(choice)
            }, Modifier.fillMaxWidth(), enabled = mode != "character" || validateIconCharacter(character) == null)
        },
    ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                val bg = iconColor(preview.color, dark)
                Box(Modifier.size(56.dp).clip(RoundedCornerShape(16.dp)).background(bg.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
                    if (preview.mode == "character") Text(preview.value, color = bg, fontSize = 26.sp, fontWeight = FontWeight.Bold)
                    else Icon(subscriptionIconVector(preview.value), null, tint = bg, modifier = Modifier.size(30.dp))
                }
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text("当前预览", color = colors.secondaryText, fontSize = 12.sp)
                    Text(
                        when (mode) { "symbol" -> "手动图标 · ${preview.value}"; "character" -> "自定义字符"; else -> "自动匹配 · ${preview.value}" },
                        color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                    )
                    Text("颜色：${color ?: "自动"}", color = colors.secondaryText, fontSize = 12.sp)
                }
                AppButton("恢复自动", { mode = "auto"; symbol = null; character = ""; color = null }, secondary = true)
            }
            Spacer(Modifier.height(14.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ModeChip("自动", mode == "auto") { mode = "auto" }
                ModeChip("图标", mode == "symbol") { mode = "symbol"; if (symbol == null) symbol = autoResolved.value }
                ModeChip("字符", mode == "character") { mode = "character" }
            }
            Spacer(Modifier.height(12.dp))
            Text("颜色", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.fill1).padding(6.dp), horizontalArrangement = Arrangement.SpaceBetween) {
                ColorDot(null, color == null) { color = null }
                iconColors.forEach { spec -> ColorDot(spec, color == spec.id) { color = spec.id } }
            }
            Spacer(Modifier.height(12.dp))
            when (mode) {
                "symbol" -> {
                    AppTextField(query, { query = it }, "搜索图标", Modifier.fillMaxWidth(), trailing = { Icon(Icons.Rounded.Search, null, tint = colors.secondaryText) })
                    Spacer(Modifier.height(8.dp))
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        ModeChip("全部", group == null) { group = null }
                        iconGroupLabels.forEach { (g, label) -> ModeChip(label, group == g) { group = g } }
                    }
                    Spacer(Modifier.height(8.dp))
                    LazyVerticalGrid(columns = GridCells.Fixed(6), modifier = Modifier.fillMaxWidth().height(260.dp).testTag("icon-grid"), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        items(filtered, key = { it.id }) { spec ->
                            val selected = symbol == spec.id
                            val tint = iconColor(color ?: autoResolved.color, dark)
                            Column(
                                Modifier.clip(RoundedCornerShape(12.dp)).background(if (selected) tint.copy(alpha = 0.22f) else colors.fill1)
                                    .clickable { symbol = spec.id }.padding(vertical = 8.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                            ) {
                                Icon(subscriptionIconVector(spec.id), spec.label, tint = if (selected) tint else colors.onBackground, modifier = Modifier.size(24.dp))
                                Text(spec.label, color = colors.secondaryText, fontSize = 9.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
                "character" -> {
                    AppTextField(character, { character = it }, "单个字符或 Emoji", Modifier.fillMaxWidth(), error = if (character.isNotEmpty()) charError else null)
                    Spacer(Modifier.height(6.dp))
                    InfoBanner("支持中文、字母、组合 Emoji 与旗帜；最多 16 个 Unicode 标量、64 字节。不使用 Kotlin String.length 截断。")
                }
                else -> {
                    InfoBanner("自动图标依据名称、类型、分类顺序匹配；只改颜色不会固定图形。")
                }
            }
            Spacer(Modifier.height(8.dp))
    }
}

@Composable
private fun ModeChip(label: String, selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(
        label, color = if (selected) Color.White else colors.onBackground, fontSize = 13.sp,
        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2)
            .clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 7.dp),
    )
}

@Composable
private fun ColorDot(spec: IconColorSpec?, selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    val dark = AppTheme.isDark
    Box(
        Modifier.size(30.dp).clip(CircleShape)
            .background(if (spec == null) colors.fill2 else iconColor(spec.id, dark))
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (spec == null) Text("自", color = colors.secondaryText, fontSize = 10.sp)
        if (selected) Icon(Icons.Rounded.Check, null, tint = Color.White, modifier = Modifier.size(16.dp))
    }
}

@Composable
fun IconConflictDialog(
    sub: Subscription,
    localIcon: SubscriptionIconPreference,
    serverState: SubscriptionIconState,
    onAdoptRemote: () -> Unit,
    onOverwrite: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = AppTheme.colors
    val dark = AppTheme.isDark
    AppDialog(
        show = true, title = "图标版本冲突",
        summary = "远端已更新（revision ${serverState.revision}）。请选择采用远端、保留本机并覆盖，或取消。",
        confirmText = "采用远端", dismissText = "取消",
        onConfirm = onAdoptRemote, onDismiss = onDismiss,
    ) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                val r = resolveSubscriptionIcon(listOf(sub.name, sub.customType, sub.category), localIcon)
                val bg = iconColor(r.color, dark)
                Box(Modifier.size(52.dp).clip(RoundedCornerShape(14.dp)).background(bg.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
                    if (r.mode == "character") Text(r.value, color = bg, fontSize = 24.sp) else Icon(subscriptionIconVector(r.value), null, tint = bg, modifier = Modifier.size(28.dp))
                }
                Text("本机", color = colors.secondaryText, fontSize = 12.sp)
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                val r = resolveSubscriptionIcon(listOf(sub.name, sub.customType, sub.category), serverState.icon)
                val bg = iconColor(r.color, dark)
                Box(Modifier.size(52.dp).clip(RoundedCornerShape(14.dp)).background(bg.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
                    if (r.mode == "character") Text(r.value, color = bg, fontSize = 24.sp) else Icon(subscriptionIconVector(r.value), null, tint = bg, modifier = Modifier.size(28.dp))
                }
                Text("远端 rev ${serverState.revision}", color = colors.secondaryText, fontSize = 12.sp)
            }
        }
        Spacer(Modifier.height(8.dp))
        Text("「保留本机并覆盖」会以最新 revision 重新提交；若再次冲突会重新询问。", color = colors.tertiaryText, fontSize = 12.sp)
        Spacer(Modifier.height(10.dp))
        AppButton("保留本机并覆盖", onOverwrite, Modifier.fillMaxWidth(), destructive = true)
    }
}

@Composable
fun SubscriptionFilterSheet(
    show: Boolean,
    initial: SubscriptionFilter,
    categories: List<String>,
    customTypes: List<String>,
    multiCurrency: Boolean,
    onDismiss: () -> Unit,
    onApply: (SubscriptionFilter) -> Unit,
) {
    if (!show) return
    val colors = AppTheme.colors
    var modes by remember(show) { mutableStateOf(initial.modes) }
    var category by remember(show) { mutableStateOf(initial.category) }
    var customType by remember(show) { mutableStateOf(initial.customType) }
    var sort by remember(show) { mutableStateOf(initial.sort) }
    var includeAll by remember(show) { mutableStateOf(initial.includeAll) }
    AppSheet(show = true, title = "筛选与排序", onDismiss = onDismiss) {
        Column(Modifier.heightIn(max = 560.dp).verticalScroll(rememberScrollState())) {
            Text("状态范围", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                ModeChip("活跃/临期快捷栏", !includeAll) { includeAll = false }
                ModeChip("全部（含已停用）", includeAll) { includeAll = true }
            }
            Spacer(Modifier.height(12.dp))
            Text("模式", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                SubscriptionMode.entries.filter { it != SubscriptionMode.UNKNOWN }.forEach { mode ->
                    ModeChip(mode.label, modes.contains(mode.wireValue)) {
                        modes = if (modes.contains(mode.wireValue)) modes - mode.wireValue else modes + mode.wireValue
                    }
                }
                ModeChip("暂不支持", modes.contains("unknown")) {
                    modes = if (modes.contains("unknown")) modes - "unknown" else modes + "unknown"
                }
            }
            Spacer(Modifier.height(12.dp))
            Text("分类", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                ModeChip("全部分类", category == null) { category = null }
                categories.forEach { c -> ModeChip(c, category == c) { category = if (category == c) null else c } }
            }
            if (customTypes.isNotEmpty()) {
                Spacer(Modifier.height(10.dp))
                Text("类型", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.height(6.dp))
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    ModeChip("全部类型", customType == null) { customType = null }
                    customTypes.forEach { c -> ModeChip(c, customType == c) { customType = if (customType == c) null else c } }
                }
            }
            Spacer(Modifier.height(12.dp))
            Text("排序", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                SubscriptionSort.entries.forEach { option ->
                    val disabled = option == SubscriptionSort.AMOUNT_DESC && multiCurrency
                    Text(
                        option.label, color = if (disabled) colors.tertiaryText else if (sort == option) Color.White else colors.onBackground,
                        fontSize = 13.sp, fontWeight = if (sort == option) FontWeight.SemiBold else FontWeight.Normal,
                        modifier = Modifier.clip(RoundedCornerShape(50))
                            .background(if (sort == option) colors.accent else colors.fill2)
                            .clickable(enabled = !disabled) { sort = option }
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                    )
                }
            }
            if (multiCurrency) {
                Spacer(Modifier.height(6.dp))
                Text("当前列表包含多种币种，缺少可靠折算时金额降序不可用，已保留平价排序。", color = colors.amber, fontSize = 12.sp)
            }
            Spacer(Modifier.height(16.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                AppButton("重置", {
                    modes = emptySet(); category = null; customType = null; sort = SubscriptionSort.EXPIRY_ASC; includeAll = false
                }, Modifier.weight(1f), secondary = true)
                AppButton("应用（${if (includeAll) "全部" else "快捷筛选"}）", {
                    onApply(SubscriptionFilter(modes, category, customType, if (multiCurrency && sort == SubscriptionSort.AMOUNT_DESC) SubscriptionSort.EXPIRY_ASC else sort, includeAll))
                }, Modifier.weight(1f))
            }
            Spacer(Modifier.height(10.dp))
            AppButton("取消", onDismiss, Modifier.fillMaxWidth(), secondary = true)
            Spacer(Modifier.height(12.dp))
        }
    }
}
