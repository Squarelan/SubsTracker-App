package dev.sqdevs.substracker.feature.settings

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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppSheet
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.components.SwitchRow
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.nextAllowedSlot
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

@Composable
fun ScheduleScreen(
    timezone: String,
    notificationHours: List<String>,
    notifyEveryAllowedHour: Boolean,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onSave: (JsonObject, (Boolean, String?) -> Unit) -> Unit,
) {
    val colors = AppTheme.colors
    var selectedTz by remember(timezone) { mutableStateOf(timezone.ifBlank { "Asia/Shanghai" }) }
    var hours by remember(notificationHours) { mutableStateOf(notificationHours) }
    var everyHour by remember(notifyEveryAllowedHour) { mutableStateOf(notifyEveryAllowedHour) }
    var timeInput by remember { mutableStateOf("09:00") }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }
    var showTzPicker by remember { mutableStateOf(false) }
    var tzQuery by remember { mutableStateOf("") }
    var confirmTzChange by remember { mutableStateOf(false) }
    val allZones = remember { ZoneId.getAvailableZoneIds().sorted() }
    val now = Instant.now()
    val zone = runCatching { ZoneId.of(selectedTz) }.getOrDefault(ZoneId.of("Asia/Shanghai"))
    val localNow = now.atZone(zone)
    val offset = localNow.format(DateTimeFormatter.ofPattern("XXX"))
    val next = runCatching { nextAllowedSlot(now, selectedTz, hours) }.getOrNull()
    val nextText = next?.let {
        val local = it.atZone(zone)
        val today = localNow.toLocalDate()
        val prefix = when (local.toLocalDate()) { today -> "今天"; today.plusDays(1) -> "明天"; else -> local.toLocalDate().toString() }
        "$prefix ${local.format(DateTimeFormatter.ofPattern("HH:mm"))}"
    } ?: "未知"

    fun addSlot(raw: String) {
        val s = raw.trim().replace('：', ':')
        val m = Regex("^(\\d{1,2}):(\\d{1,2})$").matchEntire(s)
        if (m == null) { error = "时间格式应为 HH:MM（24 小时制）"; return }
        val h = m.groupValues[1].toIntOrNull(); val min = m.groupValues[2].toIntOrNull()
        if (h == null || min == null || h !in 0..23 || min !in 0..59) { error = "时间需在 00:00–23:59 之间"; return }
        val norm = "%02d:%02d".format(h, min)
        if (hours.contains(norm)) { error = "该时间已存在"; return }
        hours = (hours + norm).sorted(); error = null; message = null
    }

    fun buildPayload() = buildJsonObject {
        put("TIMEZONE", selectedTz)
        put("NOTIFICATION_HOURS", buildJsonArray { hours.forEach { add(kotlinx.serialization.json.JsonPrimitive(it)) } })
        put("NOTIFY_EVERY_ALLOWED_HOUR", everyHour)
    }

    ScreenScaffold(
        title = "时区与调度", subtitle = null, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
        actions = listOf(TopBarAction(Icons.Rounded.Schedule, "保存时区与时段", { if (selectedTz != timezone) confirmTzChange = true else { saving = true; onSave(buildPayload()) { ok, msg -> saving = false; if (ok) message = msg ?: "已保存" else error = msg } } }, enabled = !saving, accent = true)),
        modals = {
            if (showTzPicker) {
                val filtered = allZones.filter { tzQuery.isBlank() || it.lowercase().contains(tzQuery.trim().lowercase()) }
                AppSheet(show = true, title = "选择 IANA 时区", onDismiss = { showTzPicker = false }) {
                    AppTextField(tzQuery, { tzQuery = it }, "搜索时区（如 Asia/Shanghai）", Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 420.dp)) {
                        items(filtered.take(80), key = { it }) { tz ->
                            val z = runCatching { ZoneId.of(tz) }.getOrElse { ZoneId.of("UTC") }
                            val n = Instant.now().atZone(z)
                            Row(
                                Modifier.fillMaxWidth().clickable { selectedTz = tz; showTzPicker = false; message = null }.padding(vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(tz, color = colors.onBackground, fontSize = 14.sp, fontWeight = if (tz == selectedTz) FontWeight.Bold else FontWeight.Normal)
                                    Text("当地 ${n.format(DateTimeFormatter.ofPattern("HH:mm"))} · ${n.format(DateTimeFormatter.ofPattern("XXX"))}", color = colors.secondaryText, fontSize = 11.sp)
                                }
                                if (tz == selectedTz) Text("当前", color = colors.accent, fontSize = 12.sp)
                            }
                        }
                    }
                    if (filtered.size > 80) Text("仅显示前 80 个匹配，请继续输入缩小范围。", color = colors.tertiaryText, fontSize = 11.sp)
                    Spacer(Modifier.height(10.dp))
                }
            }
            if (confirmTzChange) {
                AppDialog(
                    show = true, title = "确认修改实例时区？",
                    summary = "时区将从 $timezone 改为 $selectedTz。时区改动会影响本地提醒、倒计时、一次性订阅的到期清理日期以及服务端调度；保存前请确认。",
                    confirmText = if (saving) "保存中…" else "确认保存",
                    onConfirm = {
                        if (saving) return@AppDialog
                        saving = true
                        onSave(buildPayload()) { ok, msg ->
                            saving = false; confirmTzChange = false
                            if (ok) message = msg ?: "已保存" else error = msg ?: "保存失败"
                        }
                    },
                    onDismiss = { confirmTzChange = false },
                )
            }
        },
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            SectionCard(title = "实例时区") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(selectedTz, color = colors.onBackground, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                        Text("当地现在：${localNow.format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm"))}（UTC${offset}）", color = colors.secondaryText, fontSize = 12.sp)
                    }
                    AppButton("更换时区", { showTzPicker = true }, secondary = true)
                }
                Spacer(Modifier.height(8.dp))
                InfoBanner("修改时区可能影响一次性订阅的到期清理日期，保存前会再次确认；服务端未声明能力时不会推断其已执行。")
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "通知发送时段") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    AppTextField(timeInput, { timeInput = it; error = null }, "时间（HH:MM，24 小时制）", Modifier.weight(1f))
                    Spacer(Modifier.width(8.dp))
                    AppButton("添加", { addSlot(timeInput) }, secondary = true)
                }
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("09:00", "12:00", "21:00").forEach { quick ->
                        Text(quick, color = colors.accent, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.clip(RoundedCornerShape(50)).background(colors.accent.copy(alpha = 0.12f))
                                .clickable { addSlot(quick) }.padding(horizontal = 10.dp, vertical = 6.dp))
                    }
                }
                Spacer(Modifier.height(10.dp))
                if (hours.isEmpty()) {
                    InfoBanner("当前时段为空：服务端会按每整点检查发送（00:00–23:00）。", warning = true)
                } else {
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        hours.forEach { h ->
                            Row(Modifier.clip(RoundedCornerShape(50)).background(colors.fill2).padding(start = 10.dp, end = 4.dp, top = 5.dp, bottom = 5.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(h, color = colors.onBackground, fontSize = 12.sp)
                                Icon(Icons.Rounded.Close, "删除 $h", tint = colors.secondaryText, modifier = Modifier.clickable { hours = hours - h; message = null }.padding(4.dp).size(15.dp))
                            }
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                SwitchRow("窗口内每小时重复发送", "开启后继承全局 hourly 窗口策略；不兼容的重复组合由服务端校验隐藏。", everyHour, { everyHour = it; message = null })
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "下一次提醒预览") {
                Text(nextText, color = colors.onBackground, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                val notif = notificationHours.joinToString(", ").ifBlank { "每整点" }
                Text("当前已保存时段：$notif · 时区 $timezone", color = colors.secondaryText, fontSize = 12.sp)
                Spacer(Modifier.height(6.dp))
                Text("夏令时跨日与实例时区相关；分钟精度、重复时间与合法值按服务端和本地 planner 双重校验。保存成功后会重新安排设备本地提醒。", color = colors.tertiaryText, fontSize = 11.sp)
                if (!message.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); InfoBanner(message!!) }
                if (!error.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); Text(error!!, color = colors.danger, fontSize = 12.sp) }
                Spacer(Modifier.height(10.dp))
                AppButton(if (saving) "保存中…" else "保存时区与时段", { if (selectedTz != timezone) confirmTzChange = true else { saving = true; onSave(buildPayload()) { ok, msg -> saving = false; if (ok) message = msg ?: "已保存" else error = msg } } }, Modifier.fillMaxWidth(), enabled = !saving)
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}
