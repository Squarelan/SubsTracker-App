package dev.sqdevs.substracker.feature.settings

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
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
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.port.PermissionState
import dev.sqdevs.substracker.domain.port.SchedulerStatus
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

@Composable
fun LocalNotifyScreen(
    permissionState: PermissionState,
    schedulerStatus: SchedulerStatus,
    lockEnabled: Boolean,
    serverName: String,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onRefresh: () -> Unit,
    onReconcile: () -> Unit,
    onOpenNotificationSettings: () -> Unit,
    onOpenExactAlarmSettings: () -> Unit,
    onOpenBatterySettings: () -> Unit,
    onSendTestNotification: () -> Unit,
    onRefreshWidget: () -> Unit,
) {
    val colors = AppTheme.colors
    var message by remember { mutableStateOf<String?>(null) }
    val permissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        message = if (granted) "通知权限已授予，正在重新检查排程" else "通知权限被拒绝，本地提醒不会准时送达"
        onRefresh()
    }
    ScreenScaffold(
        title = "本地通知与小组件", subtitle = serverName, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            if (!message.isNullOrBlank()) { InfoBanner(message!!); Spacer(Modifier.height(10.dp)) }
            InfoBanner("远端通知由服务端推送，本机提醒由 Android AlarmManager 按本地计划触发；两者独立排程与展示。")
            Spacer(Modifier.height(12.dp))
            SectionCard(title = "系统权限与能力") {
                PermissionRow("通知权限", permissionState.notifications, "POST_NOTIFICATIONS / 通知通道 substracker_reminders", onOpenNotificationSettings)
                PermissionRow("精确闹钟", permissionState.exactAlarm, "不可用时降级为 setAndAllowWhileIdle，绝不谎报准时", onOpenExactAlarmSettings)
                PermissionRow("忽略电池优化", permissionState.batteryUnrestricted, "ROM 限制可能导致延迟或被杀；可前往系统设置调整", onOpenBatterySettings)
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (Build.VERSION.SDK_INT >= 33) {
                        AppButton("请求通知权限", { permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) }, Modifier.weight(1f))
                    } else {
                        AppButton("打开通知设置", onOpenNotificationSettings, Modifier.weight(1f))
                    }
                    AppButton("重新检查", onRefresh, Modifier.weight(1f), secondary = true)
                }
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "本机提醒排程") {
                Text("最近重排：${schedulerStatus.lastRun?.let { formatTime(it) } ?: "尚未执行"}", color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                Text("计划 ${schedulerStatus.planned} 条 · 已排入 ${schedulerStatus.scheduled} 条 · 失败 ${schedulerStatus.failed} 条", color = colors.secondaryText, fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp))
                if (schedulerStatus.failed > 0) { Spacer(Modifier.height(6.dp)); InfoBanner("部分提醒排程失败，已成功的账本保留；修复权限后可重试设备同步，不会重复发送已投递通知。", warning = true) }
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AppButton("立即重排", onReconcile, Modifier.weight(1f))
                    AppButton("发送测试通知", onSendTestNotification, Modifier.weight(1f), secondary = true)
                }
                Spacer(Modifier.height(6.dp))
                Text("排程按实例、订阅、规则、预定时间与计划版本去重；切换实例、退出、停用、删除、改期或转永久会撤销旧任务。重启、时区/日期改变与权限变化后自动重建。", color = colors.tertiaryText, fontSize = 11.sp)
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "小组件预览") {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column(Modifier.weight(1f).clip(RoundedCornerShape(18.dp)).background(Color(0xFF101B2B)).padding(14.dp)) {
                        Text("月均折算", color = Color(0x99FFFFFF), fontSize = 10.sp)
                        Text("¥0", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                        Text("活跃 0 · 临期 0", color = Color(0xCC22C55E), fontSize = 10.sp)
                        Text(if (lockEnabled) "已锁定订阅" else "打开 App 同步", color = Color(0xCCFFFFFF), fontSize = 10.sp, modifier = Modifier.padding(top = 6.dp))
                    }
                    Column(Modifier.weight(1.4f).clip(RoundedCornerShape(18.dp)).background(Color(0xFF101B2B)).padding(14.dp)) {
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Text("SubsTracker", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                            Text("月均 ¥0 · 临期 0", color = Color(0x99FFFFFF), fontSize = 10.sp)
                        }
                        Text("2×2 概览 / 4×2 临期", color = Color(0xCCFFFFFF), fontSize = 11.sp, modifier = Modifier.padding(top = 12.dp))
                        Text("未来到期最多展示 5 条，点击经深链进入同一认证与路由", color = Color(0x80FFFFFF), fontSize = 10.sp, modifier = Modifier.padding(top = 4.dp))
                    }
                }
                Spacer(Modifier.height(10.dp))
                AppButton("刷新小组件快照", onRefreshWidget, Modifier.fillMaxWidth(), secondary = true)
                Spacer(Modifier.height(6.dp))
                Text(if (lockEnabled) "应用锁已开启：组件仅显示通用锁图标与脱敏摘要，不显示订阅名与金额。" else "隐私策略跟随应用锁；移除实例时旧快照会被清理。", color = colors.tertiaryText, fontSize = 11.sp)
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun PermissionRow(title: String, granted: Boolean, summary: String, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title, color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                Spacer(Modifier.width(6.dp))
                Pill(if (granted) "已授权" else "未授权 / 受限", if (granted) colors.online else colors.amber)
            }
            Text(summary, color = colors.secondaryText, fontSize = 11.sp)
        }
        AppButton("设置", onClick, secondary = true)
    }
}

private fun formatTime(raw: String): String {
    val instant = runCatching { Instant.parse(raw) }.getOrNull() ?: return raw
    return instant.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("MM-dd HH:mm:ss"))
}
