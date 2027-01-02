package dev.sqdevs.substracker.feature.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Backup
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.Cloud
import androidx.compose.material.icons.rounded.Code
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Schedule
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.Storage
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Update
import androidx.compose.material.icons.rounded.Widgets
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
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppSheet
import dev.sqdevs.substracker.design.components.BrandMark
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.components.PreferenceRow
import dev.sqdevs.substracker.design.components.ReferenceHairline
import dev.sqdevs.substracker.design.components.ReferenceSection
import dev.sqdevs.substracker.design.components.ReferenceSettingsIcon
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.rememberScrollCollapse
import dev.sqdevs.substracker.design.glass.smoothstep
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker.domain.model.ServerProfile
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

@Composable
fun SettingsHomeScreen(
    profiles: List<ServerProfile>,
    activeServerId: String?,
    activeName: String,
    activeBaseUrl: String,
    activeUsername: String,
    lastSyncAt: Long?,
    syncing: Boolean,
    offline: Boolean,
    serverVersion: String?,
    appVersion: String,
    lockEnabled: Boolean,
    updateAvailable: Boolean,
    chrome: ShellChrome,
    onRefresh: () -> Unit,
    onAddInstance: () -> Unit,
    onSwitchInstance: (String) -> Unit,
    onEditInstance: (ServerProfile) -> Unit,
    onRemoveInstance: (ServerProfile) -> Unit,
    onOpenAccount: () -> Unit,
    onOpenSchedule: () -> Unit,
    onOpenChannels: () -> Unit,
    onOpenMcp: () -> Unit,
    onOpenBackup: () -> Unit,
    onOpenLocalNotify: () -> Unit,
    onOpenArchivedTrash: () -> Unit = {},
    onOpenAppearance: () -> Unit,
    onOpenUpdate: () -> Unit,
    onOpenGlassLab: () -> Unit,
    onLogout: () -> Unit,
    onLogoutAll: () -> Unit,
    onOpenQaComparison: (() -> Unit)? = null,
    qaBuildTag: String? = null,
    leadingNavigationIcon: (@Composable () -> Unit)? = null,
    showDock: Boolean = true,
    isDefaultPassword: Boolean = false,
    enabledNotifierCount: Int = 0,
    selectedSection: String? = null,
) {
    val layoutDirection = LocalLayoutDirection.current
    val colors = AppTheme.colors
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    val listState = rememberLazyListState()
    val density = LocalDensity.current
    val collapsePx = with(density) { 72.dp.toPx() }
    val collapse = smoothstep(0f, 1f, rememberScrollCollapse(listState, collapsePx))
    var showServers by remember { mutableStateOf(false) }
    var removeTarget by remember { mutableStateOf<ServerProfile?>(null) }
    var confirmLogout by remember { mutableStateOf(false) }
    var confirmLogoutAll by remember { mutableStateOf(false) }
    LaunchedEffect(chrome.scrollToTopTick) { if (chrome.scrollToTopTick > 0) listState.animateScrollToItem(0) }

    ScreenScaffold(
        title = "设置",
        subtitle = "$activeName · $activeBaseUrl",
        collapse = collapse, glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
        showDock = showDock, dockItems = chrome.dockItems, selectedDockIndex = chrome.selectedDockIndex,
        onDockSelect = chrome.onDockSelect, onDockReselect = chrome.onDockReselect, navPrefs = chrome.prefs,
        navigationIcon = leadingNavigationIcon,
        actions = listOf(
            TopBarAction(Icons.Rounded.SwapHoriz, "实例管理", { showServers = true }, secondary = true),
            TopBarAction(Icons.Rounded.Refresh, "刷新设置", onRefresh, enabled = !syncing),
        ),
        modals = {
            if (showServers) {
                AppSheet(show = true, title = "服务器实例", onDismiss = { showServers = false }) {
                    profiles.forEach { p ->
                        Row(
                            Modifier.fillMaxWidth().padding(vertical = 8.dp).clip(RoundedCornerShape(14.dp)).background(colors.fill1).padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            BrandMark(32.dp)
                            Spacer(Modifier.width(10.dp))
                            Column(Modifier.weight(1f)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(p.name, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                                    if (p.id == activeServerId) { Spacer(Modifier.width(6.dp)); Pill("当前", colors.online) }
                                }
                                Text("${p.baseUrl} · ${p.username}", color = colors.secondaryText, fontSize = 12.sp)
                            }
                            if (p.id != activeServerId) Text("切换", color = colors.accent, fontSize = 13.sp, fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.clip(RoundedCornerShape(10.dp)).androidx_clickable { onSwitchInstance(p.id); showServers = false }.padding(8.dp))
                            Text("编辑", color = colors.accent, fontSize = 13.sp,
                                modifier = Modifier.clip(RoundedCornerShape(10.dp)).androidx_clickable { showServers = false; onEditInstance(p) }.padding(8.dp))
                            Icon(Icons.Rounded.Delete, "移除 ${p.name}", tint = colors.danger,
                                modifier = Modifier.androidx_clickable { removeTarget = p }.padding(8.dp).size(20.dp))
                        }
                    }
                    Spacer(Modifier.height(6.dp))
                    AppButton("添加新实例", { showServers = false; onAddInstance() }, Modifier.fillMaxWidth(), secondary = true)
                    Spacer(Modifier.height(12.dp))
                }
            }
            removeTarget?.let { p ->
                AppDialog(show = true, title = "移除实例？", destructive = true, confirmText = "移除",
                    summary = "将移除 ${p.name}（${p.baseUrl}）的本机缓存、图标队列、提醒账本与登录凭据；服务端数据不受影响。若本机有未同步图标会一并丢弃。",
                    onConfirm = { onRemoveInstance(p); removeTarget = null }, onDismiss = { removeTarget = null })
            }
            if (confirmLogout) AppDialog(show = true, title = "退出当前实例？", summary = "将清除本机保存的登录令牌；实例信息和缓存保留，重新登录后可继续使用。",
                onConfirm = { confirmLogout = false; onLogout() }, onDismiss = { confirmLogout = false })
            if (confirmLogoutAll) AppDialog(show = true, title = "退出全部实例？", summary = "将清除所有实例的登录令牌；各实例本机数据保留。",
                onConfirm = { confirmLogoutAll = false; onLogoutAll() }, onDismiss = { confirmLogoutAll = false })
        },
    ) { padding ->
        LazyColumn(
            state = listState, modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = padding.calculateStartPadding(layoutDirection), end = padding.calculateEndPadding(layoutDirection), top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding()),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (offline) item(key = "offline") { InfoBanner("当前离线，设置页显示缓存状态；写操作需要网络。", warning = true) }
            if (isIosParity) {
                if (isDefaultPassword) {
                    item(key = "defaultPwdBanner") {
                        ReferenceSection {
                            Row(Modifier.fillMaxWidth().padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                                ReferenceSettingsIcon(Icons.Rounded.Lock, iosPalette.warning)
                                Spacer(Modifier.width(12.dp))
                                Column(Modifier.weight(1f)) {
                                    Text("正在使用默认密码", color = iosPalette.label, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                                    Text("建议前往「账号与应用锁」尽快修改管理员密码。", color = iosPalette.secondaryLabel, fontSize = 12.sp)
                                }
                            }
                        }
                    }
                }
                item(key = "iosAccount") {
                    ReferenceSection(header = "账号与实例") {
                        IosKvRow("实例", activeName)
                        ReferenceHairline(startInset = 16.dp)
                        IosKvRow("地址", activeBaseUrl)
                        ReferenceHairline(startInset = 16.dp)
                        IosKvRow("账号", activeUsername)
                        ReferenceHairline(startInset = 16.dp)
                        IosKvRow("服务端版本", serverVersion ?: "未知")
                        ReferenceHairline(startInset = 16.dp)
                        IosSettingsNavRow("切换或管理实例", Icons.Rounded.SwapHoriz, Color(0xFF5856D6), selected = false, onClick = { showServers = true })
                        ReferenceHairline(startInset = 56.dp)
                        IosSettingsNavRow("账号与应用锁", Icons.Rounded.Lock, iosPalette.accent, selected = selectedSection == "account", onClick = onOpenAccount)
                    }
                }
                item(key = "iosNotify") {
                    ReferenceSection(header = "通知与小组件") {
                        IosSettingsNavRow("时区与通知时段", Icons.Rounded.Schedule, iosPalette.warning, selected = selectedSection == "schedule", onClick = onOpenSchedule)
                        ReferenceHairline(startInset = 56.dp)
                        IosSettingsNavRow(
                            "通知渠道", Icons.AutoMirrored.Rounded.Send, iosPalette.accent,
                            trailingText = if (enabledNotifierCount > 0) "$enabledNotifierCount 已启用" else null,
                            selected = selectedSection == "channels", onClick = onOpenChannels,
                        )
                        ReferenceHairline(startInset = 56.dp)
                        IosSettingsNavRow("本地通知与小组件", Icons.Rounded.Notifications, iosPalette.destructive, selected = selectedSection == "local-notify", onClick = onOpenLocalNotify)
                    }
                }
                item(key = "iosAppearance") {
                    ReferenceSection(header = "外观与导航") {
                        IosSettingsNavRow("外观与导航", Icons.Rounded.Palette, Color(0xFF1C1C1E), selected = selectedSection == "appearance", onClick = onOpenAppearance)
                        ReferenceHairline(startInset = 56.dp)
                        IosSettingsNavRow("玻璃渲染诊断", Icons.Rounded.Tune, Color(0xFF007978), selected = selectedSection == "glass-lab", onClick = onOpenGlassLab)
                        if (onOpenQaComparison != null) {
                            ReferenceHairline(startInset = 56.dp)
                            IosSettingsNavRow("P7 玻璃三版对照（仅 QA）", Icons.Rounded.Tune, iosPalette.accent, selected = false, onClick = onOpenQaComparison)
                        }
                    }
                }
                item(key = "iosData") {
                    ReferenceSection(header = "数据与集成") {
                        IosSettingsNavRow("MCP 与第三方 API", Icons.Rounded.Code, Color(0xFF5856D6), selected = selectedSection == "mcp", onClick = onOpenMcp)
                        ReferenceHairline(startInset = 56.dp)
                        IosSettingsNavRow("已归档与回收站", Icons.Rounded.DeleteSweep, Color(0xFF8E8E93), selected = selectedSection == "history", onClick = onOpenArchivedTrash)
                        ReferenceHairline(startInset = 56.dp)
                        IosSettingsNavRow("备份与恢复", Icons.Rounded.Backup, iosPalette.positive, selected = selectedSection == "backup", onClick = onOpenBackup)
                    }
                }
                item(key = "iosVersion") {
                    ReferenceSection(header = "版本") {
                        IosSettingsNavRow(
                            "版本与更新", Icons.Rounded.Update, iosPalette.accent,
                            trailingText = if (updateAvailable) "有更新" else appVersion.substringBefore("-"),
                            selected = selectedSection == "update", onClick = onOpenUpdate,
                        )
                    }
                }
                item(key = "iosLogout") {
                    ReferenceSection {
                        Box(Modifier.fillMaxWidth().clickable { confirmLogout = true }.padding(horizontal = 16.dp, vertical = 13.dp)) {
                            Text("退出当前实例", color = iosPalette.destructive, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                        }
                        ReferenceHairline(startInset = 16.dp)
                        Box(Modifier.fillMaxWidth().clickable { confirmLogoutAll = true }.padding(horizontal = 16.dp, vertical = 13.dp)) {
                            Text("退出全部实例", color = iosPalette.destructive, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                        }
                    }
                }
            } else {
                item(key = "instance") {
                SectionCard(title = "当前实例") {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        BrandMark(44.dp)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(activeName, color = colors.onBackground, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                            Text("$activeBaseUrl · $activeUsername", color = colors.secondaryText, fontSize = 12.sp)
                            Text(
                                when {
                                    syncing -> "正在同步…"
                                    lastSyncAt != null -> "最近同步 " + runCatching { Instant.ofEpochMilli(lastSyncAt).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")) }.getOrDefault("")
                                    else -> "尚未同步"
                                },
                                color = colors.tertiaryText, fontSize = 11.sp,
                            )
                        }
                        AppButton("切换", { showServers = true }, secondary = true)
                    }
                    Spacer(Modifier.height(8.dp))
                    AppButton("添加实例", { onAddInstance() }, Modifier.fillMaxWidth(), secondary = true)
                }
            }
            item(key = "account") {
                SectionCard(title = "账号与安全") {
                    PreferenceRow("账号与应用锁", if (lockEnabled) "应用锁已开启 · 后台超过 5 秒需重新验证" else "应用锁未开启", Icons.Rounded.Lock, colors.accent, onClick = onOpenAccount)
                    SettingsRowDivider()
                    PreferenceRow("时区与调度", "实例时区、通知时段与下一次提醒预览", Icons.Rounded.Schedule, colors.accent, onClick = onOpenSchedule)
                }
            }
            item(key = "notify_group") {
                SectionCard(title = "通知与组件") {
                    PreferenceRow("通知渠道", "11 种渠道与 32 个字段，支持试发", Icons.Rounded.Notifications, Color(0xFFB45309), onClick = onOpenChannels)
                    SettingsRowDivider()
                    PreferenceRow("本地通知与小组件", "权限、排程、测试通知与 2×2 / 4×2 组件", Icons.Rounded.Widgets, Color(0xFF8339BB), onClick = onOpenLocalNotify)
                }
            }
            item(key = "appearance") {
                SectionCard(title = "外观与导航") {
                    PreferenceRow("外观与导航", "主题、五套配色、实时底栏预览与自定义材质", Icons.Rounded.Palette, Color(0xFFBF2676), onClick = onOpenAppearance)
                    SettingsRowDivider()
                    PreferenceRow("玻璃渲染诊断（本机）", "查看当前渲染路径、降级原因与设备信息", Icons.Rounded.Tune, Color(0xFF007978), onClick = onOpenGlassLab)
                    if (onOpenQaComparison != null) {
                        SettingsRowDivider()
                        PreferenceRow(
                            "P7 玻璃三版对照（仅 QA）",
                            "纯内存 32 行演示 · P6 / 仅修运动 / 新玻璃 · ${qaBuildTag ?: ""}",
                            Icons.Rounded.Tune,
                            colors.accent,
                            onClick = onOpenQaComparison,
                        )
                    }
                }
            }
            item(key = "data") {
                SectionCard(title = "集成与数据") {
                    PreferenceRow("已归档与回收站", "同一页分段查看已归档与回收站，搜索/恢复均以服务端为准", Icons.Rounded.DeleteSweep, colors.accent, onClick = onOpenArchivedTrash)
                    SettingsRowDivider()
                    PreferenceRow("MCP 与第三方 API", "令牌、端点与客户端配置示例", Icons.Rounded.Code, Color(0xFF494BC2), onClick = onOpenMcp)
                    SettingsRowDivider()
                    PreferenceRow("备份与恢复", "导出默认不含密钥；导入 5MiB 上限与预检", Icons.Rounded.Backup, Color(0xFF147D4A), onClick = onOpenBackup)
                }
            }
            item(key = "update") {
                SectionCard(title = "版本") {
                    PreferenceRow("Android 原生版本", "$appVersion · 服务端 ${serverVersion ?: "未知"}", Icons.Rounded.Update, colors.accent,
                        valueText = if (updateAvailable) "有更新" else "", onClick = onOpenUpdate)
                }
            }
            item(key = "logout") {
                SectionCard(title = "会话") {
                    AppButton("退出当前实例", { confirmLogout = true }, Modifier.fillMaxWidth(), secondary = true)
                    Spacer(Modifier.height(8.dp))
                    AppButton("退出全部实例", { confirmLogoutAll = true }, Modifier.fillMaxWidth(), secondary = true)
                }
            }
            }
            item(key = "footer") {
                Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text("SubsTracker · Kotlin + Jetpack Compose + Miuix", color = colors.tertiaryText, fontSize = 11.sp)
                    Text("iOS 与 Web 端未做任何修改；本构建为独立原生预览，不发布、不部署。", color = colors.tertiaryText, fontSize = 11.sp)
                }
            }
            item(key = "tail") { Spacer(Modifier.height(20.dp)) }
        }
    }
}

private fun Modifier.androidx_clickable(onClick: () -> Unit): Modifier =
    this.clickable(onClick = onClick)

@Composable
private fun SettingsRowDivider() {
    androidx.compose.foundation.layout.Box(
        Modifier.fillMaxWidth().padding(start = 46.dp).height(0.5.dp).background(AppTheme.colors.border),
    )
}

@Composable
private fun IosKvRow(label: String, value: String) {
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, color = palette.label, fontSize = 15.sp)
        Spacer(Modifier.width(12.dp))
        Text(value, color = palette.secondaryLabel, fontSize = 14.sp, maxLines = 1,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
            textAlign = androidx.compose.ui.text.style.TextAlign.End, modifier = Modifier.weight(1f))
    }
}

@Composable
private fun IosSettingsNavRow(
    title: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    iconBg: Color,
    trailingText: String? = null,
    selected: Boolean = false,
    onClick: () -> Unit,
) {
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    Row(
        Modifier.fillMaxWidth()
            .background(if (selected) palette.sidebarSelectedFill else Color.Transparent)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ReferenceSettingsIcon(icon, iconBg)
        Spacer(Modifier.width(12.dp))
        Text(title, color = if (selected) palette.accent else palette.label, fontSize = 15.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, modifier = Modifier.weight(1f))
        if (!trailingText.isNullOrBlank()) {
            Text(trailingText, color = palette.secondaryLabel, fontSize = 13.sp, modifier = Modifier.padding(end = 6.dp))
        }
        Icon(Icons.Rounded.ChevronRight, null, tint = palette.tertiaryLabel, modifier = Modifier.size(18.dp))
    }
}
