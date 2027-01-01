package dev.sqdevs.substracker.feature.subscriptions

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppSheet
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.ExprParser
import dev.sqdevs.substracker.domain.logic.ExprResult
import dev.sqdevs.substracker.domain.logic.formatAmount
import dev.sqdevs.substracker.domain.logic.resolveCalendarDay
import dev.sqdevs.substracker.domain.model.PaymentRecord
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.Subscription
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

@Composable
private fun Chip(label: String, selected: Boolean, enabled: Boolean = true, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(
        label, color = if (!enabled) colors.tertiaryText else if (selected) Color.White else colors.onBackground,
        fontSize = 12.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2)
            .clickable(enabled = enabled, onClick = onClick).padding(horizontal = 10.dp, vertical = 6.dp),
    )
}

fun reminderLabel(rule: ReminderRule): String {
    val type = when (rule.type) {
        "on_expiry" -> "到期当天"
        "after_expiry" -> "逾期后 ${rule.value} ${if (rule.unit == "hours") "小时" else "天"}"
        else -> "到期前 ${rule.value} ${if (rule.unit == "hours") "小时" else "天"}"
    }
    val mode = when {
        rule.type == "before_expiry" && rule.matchMode == "range" -> " · 区间"
        rule.matchMode == "exact" -> " · 精确"
        else -> ""
    }
    val repeat = when (rule.repeatInWindow) {
        "every_hour" -> " · 每小时"
        "once" -> " · 每日一次"
        else -> if (rule.type == "after_expiry" && rule.repeatInterval != null) " · 每 ${rule.repeatInterval} 小时" else ""
    }
    return type + mode + repeat + if (!rule.isEnabled) " · 已停用" else ""
}

@Composable
fun ReminderRulesEditorSheet(
    sub: Subscription?,
    onDismiss: () -> Unit,
    onSave: (List<ReminderRule>) -> Unit,
    onApplyPreset: () -> Unit,
) {
    if (sub == null) return
    val colors = AppTheme.colors
    var rules by remember(sub.id, sub.reminderRules) { mutableStateOf(sub.reminderRules) }
    var editingIndex by remember { mutableStateOf<Int?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    AppSheet(show = true, title = "提醒规则 · ${sub.name}", onDismiss = onDismiss) {
        Column(Modifier.heightIn(max = 600.dp).verticalScroll(rememberScrollState())) {
            if (sub.isLifetime) {
                InfoBanner("永久订阅没有到期日，不创建、不发送到期提醒。", warning = true)
            } else {
                if (rules.isEmpty()) InfoBanner("未设置规则；可在下方添加，或应用服务端默认模板。静音保存空数组不会复活旧规则。")
                rules.forEachIndexed { index, rule ->
                    Row(
                        Modifier.fillMaxWidth().padding(vertical = 4.dp).clip(RoundedCornerShape(12.dp))
                            .background(colors.fill1).clickable { editingIndex = index }.padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(reminderLabel(rule), color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                            if (!rule.acknowledgedAt.isNullOrBlank()) Text("已确认 · ${rule.acknowledgedAt}", color = colors.online, fontSize = 11.sp)
                        }
                        Text("编辑", color = colors.accent, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
                if (editingIndex != null && editingIndex!! in rules.indices) {
                    val current = rules[editingIndex!!]
                    RuleEditor(
                        rule = current,
                        onChange = { updated -> rules = rules.toMutableList().also { it[editingIndex!!] = updated } },
                        onDelete = { rules = rules.toMutableList().also { it.removeAt(editingIndex!!) }; editingIndex = null },
                        onDone = { editingIndex = null },
                    )
                } else {
                    Spacer(Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        AppButton("添加规则", {
                            rules = rules + ReminderRule(id = "", type = "before_expiry", value = 3, unit = "days", matchMode = "exact", repeatUntil = "renewed", isEnabled = true)
                            editingIndex = rules.size - 1
                        }, Modifier.weight(1f), secondary = true)
                        AppButton("应用预设", onApplyPreset, Modifier.weight(1f), secondary = true)
                    }
                }
                if (!error.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); Text(error!!, color = colors.danger, fontSize = 12.sp) }
                Spacer(Modifier.height(12.dp))
                AppButton("保存提醒规则", { onSave(rules) }, Modifier.fillMaxWidth())
            }
            Spacer(Modifier.height(14.dp))
        }
    }
}

@Composable
private fun RuleEditor(
    rule: ReminderRule,
    onChange: (ReminderRule) -> Unit,
    onDelete: () -> Unit,
    onDone: () -> Unit,
) {
    val colors = AppTheme.colors
    var valueText by remember(rule.id, rule.type, rule.value) { mutableStateOf(rule.value.toString()) }
    var intervalText by remember(rule.id, rule.repeatInterval) { mutableStateOf(rule.repeatInterval?.toString() ?: "") }
    Column(Modifier.fillMaxWidth().padding(top = 10.dp).clip(RoundedCornerShape(14.dp)).background(colors.fill1).padding(12.dp)) {
        Text("规则类型", color = colors.secondaryText, fontSize = 12.sp)
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Chip("到期前", rule.type == "before_expiry") { onChange(rule.copy(type = "before_expiry", matchMode = rule.matchMode ?: "exact")) }
            Chip("到期当天", rule.type == "on_expiry") { onChange(rule.copy(type = "on_expiry", value = 0, matchMode = "exact", repeatInWindow = "once")) }
            Chip("逾期后", rule.type == "after_expiry") { onChange(rule.copy(type = "after_expiry", value = if (rule.type == "after_expiry") rule.value else 1, unit = "hours", matchMode = "exact")) }
        }
        if (rule.type != "on_expiry") {
            Spacer(Modifier.height(8.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                AppTextField(valueText, { input ->
                    valueText = input.filter { it.isDigit() }.take(4)
                    val v = valueText.toIntOrNull() ?: 0
                    onChange(rule.copy(value = v.coerceIn(0, 1000)))
                }, if (rule.type == "after_expiry") "逾期数值" else "提前数值", Modifier.weight(1f))
                Spacer(Modifier.width(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Chip("天", rule.unit == "days") { onChange(rule.copy(unit = "days")) }
                    Chip("小时", rule.unit == "hours") { onChange(rule.copy(unit = "hours")) }
                }
            }
        }
        if (rule.type == "before_expiry") {
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Chip("精确", rule.matchMode != "range") { onChange(rule.copy(matchMode = "exact")) }
                Chip("区间", rule.matchMode == "range") { onChange(rule.copy(matchMode = "range")) }
            }
        }
        if (rule.type == "after_expiry") {
            Spacer(Modifier.height(8.dp))
            AppTextField(intervalText, { input ->
                intervalText = input.filter { it.isDigit() }.take(3)
                onChange(rule.copy(repeatInterval = intervalText.toIntOrNull()?.takeIf { it > 0 }))
            }, "重复间隔（小时，留空=24）", Modifier.fillMaxWidth())
        } else {
            Spacer(Modifier.height(8.dp))
            Text("触发窗口", color = colors.secondaryText, fontSize = 12.sp)
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Chip("继承全局", rule.repeatInWindow == null) { onChange(rule.copy(repeatInWindow = null)) }
                Chip("每日一次", rule.repeatInWindow == "once") { onChange(rule.copy(repeatInWindow = "once")) }
                Chip("每小时", rule.repeatInWindow == "every_hour", onClick = { onChange(rule.copy(repeatInWindow = "every_hour")) }, enabled = rule.matchMode != "range")
            }
        }
        Spacer(Modifier.height(8.dp))
        Text("停止条件", color = colors.secondaryText, fontSize = 12.sp)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Chip("续订后", rule.repeatUntil == "renewed") { onChange(rule.copy(repeatUntil = "renewed")) }
            Chip("确认后", rule.repeatUntil == "acknowledged") { onChange(rule.copy(repeatUntil = "acknowledged")) }
            Chip("不停止", rule.repeatUntil == "never") { onChange(rule.copy(repeatUntil = "never")) }
        }
        Spacer(Modifier.height(8.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Chip(if (rule.isEnabled) "已启用" else "已停用", rule.isEnabled) { onChange(rule.copy(isEnabled = !rule.isEnabled)) }
            Spacer(Modifier.weight(1f))
            AppButton("删除规则", onDelete, destructive = true)
        }
        Spacer(Modifier.height(8.dp))
        AppButton("完成编辑", onDone, Modifier.fillMaxWidth(), secondary = true)
    }
}

@Composable
fun PaymentEditorDialog(
    sub: Subscription,
    payment: PaymentRecord,
    timezone: String = "Asia/Shanghai",
    onDismiss: () -> Unit,
    onSave: (JsonObject) -> Unit,
    onDelete: () -> Unit,
) {
    val colors = AppTheme.colors
    var date by remember(payment.id) { mutableStateOf(resolveCalendarDay(payment.date, timezone)?.formatted ?: payment.date.take(10)) }
    var amountText by remember(payment.id) { mutableStateOf("%.2f".format(payment.amount)) }
    var note by remember(payment.id) { mutableStateOf(payment.note) }
    var error by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    AppDialog(
        show = true, title = "编辑付款记录",
        summary = "${sub.name} · ${payment.id.take(12)} · 付款后将以服务端重新读取的到期日与金额为准。",
        confirmText = "保存", dismissText = "取消",
        onConfirm = {
            if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(date.trim())) { error = "付款日期格式应为 YYYY-MM-DD"; return@AppDialog }
            val amount = when (val ex = ExprParser.evaluate(amountText)) {
                is ExprResult.Success -> if (ex.value < 0) { error = "金额不能为负"; return@AppDialog } else ex.value
                is ExprResult.Failure -> { error = ex.error; return@AppDialog }
            }
            onSave(buildJsonObject { put("date", date.trim()); put("amount", amount); put("note", note.trim()) })
        },
        onDismiss = onDismiss,
    ) {
        AppTextField(date, { date = it; error = null }, "付款日期（YYYY-MM-DD）", Modifier.fillMaxWidth())
        Spacer(Modifier.height(10.dp))
        AppTextField(amountText, { amountText = it; error = null }, "金额（支持算式）", Modifier.fillMaxWidth())
        Spacer(Modifier.height(10.dp))
        AppTextField(note, { note = it }, "备注", Modifier.fillMaxWidth())
        if (!error.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); Text(error!!, color = colors.danger, fontSize = 12.sp) }
        Spacer(Modifier.height(10.dp))
        AppButton("删除这条付款记录", { confirmDelete = true }, Modifier.fillMaxWidth(), destructive = true, secondary = true)
    }
    if (confirmDelete) {
        AppDialog(
            show = true, title = "删除付款记录？", destructive = true, confirmText = "删除",
            summary = "删除 ${resolveCalendarDay(payment.date, timezone)?.formatted ?: payment.date.take(10)} · ${formatAmount(payment.amount, payment.currency)}（${payment.note.ifBlank { "无备注" }}）可能影响实付统计；不会在本地推测回退到期日。",
            onConfirm = { confirmDelete = false; onDelete() }, onDismiss = { confirmDelete = false },
        )
    }
}
