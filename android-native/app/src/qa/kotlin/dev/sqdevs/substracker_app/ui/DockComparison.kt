package dev.sqdevs.substracker_app.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.DockTraceFrame
import dev.sqdevs.substracker.design.glass.GlassShaderTelemetry
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.LocalAppChromeHost
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalChromeBackdropSource
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.LocalGlassForegroundDark
import dev.sqdevs.substracker.design.glass.LocalNavigationPreferences
import dev.sqdevs.substracker.design.glass.MaterialPath
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.glass.rememberGlassBackdropSource
import dev.sqdevs.substracker.design.glass.rememberReadabilityDark
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionActions
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionsScreen
import dev.sqdevs.substracker_app.BuildConfig
import dev.sqdevs.substracker_app.ui.p6.P6LiquidDock
import java.io.File
import java.time.Instant
import java.time.ZoneId

/**
 * Three-way in-app comparison variant (QA build ONLY).
 * - [P6]: Frozen Preview 6 dock implementation (unit bug + 0.92 white flash)
 * - [MOTION]: New slot-only motion controller + old P6 material fallback
 * - [GLASS]: New slot-only motion controller + new MaterialPath translucent glass
 */
enum class Variant(val key: String, val label: String) {
    P6("p6", "P6 原样"),
    MOTION("motion", "仅修运动"),
    GLASS("glass", "新玻璃"),
}

/** Deterministic pure in-memory 32-row fixture; NEVER touches Room/DataStore/SessionStore/Reminders. */
object QaDemoFixtures {
    val categories = listOf("影音", "效率", "云服务", "开发", "健康", "阅读")

    fun subscriptions(count: Int = 32, timezone: String = "Asia/Shanghai"): List<Subscription> {
        val today = Instant.now().atZone(ZoneId.of(timezone)).toLocalDate()
        val entries = listOf(
            Triple("Netflix 家庭版", "cycle", "影音"),
            Triple("iCloud+ 2TB", "cycle", "云服务"),
            Triple("Spotify Duo", "cycle", "影音"),
            Triple("GitHub Copilot", "cycle", "开发"),
            Triple("ChatGPT Plus", "reset", "效率"),
            Triple("Notion Plus", "cycle", "效率"),
            Triple("OneDrive 1TB", "cycle", "云服务"),
            Triple("Apple Music", "cycle", "影音"),
            Triple("YouTube Premium", "cycle", "影音"),
            Triple("JetBrains 全家桶", "cycle", "开发"),
            Triple("Obsidian Sync", "cycle", "阅读"),
            Triple("Claude Pro", "reset", "效率"),
            Triple("阿里云轻量", "once", "云服务"),
            Triple("Nintendo Online", "cycle", "影音"),
            Triple("Keep 会员", "cycle", "健康"),
            Triple("Kindle Unlimited", "reset", "阅读"),
            Triple("Surge 永久买断", "lifetime", "开发"),
            Triple("RayCast Pro", "cycle", "效率"),
            Triple("CleanShot X", "lifetime", "效率"),
            Triple("Bilibili 大会员", "cycle", "影音"),
            Triple("腾讯云域名", "once", "云服务"),
            Triple("Figma Pro", "cycle", "开发"),
            Triple("Readwise Reader", "cycle", "阅读"),
            Triple("Tailscale Personal", "cycle", "云服务"),
            Triple("Infuse Pro", "lifetime", "影音"),
            Triple("1Password 家庭", "cycle", "效率"),
            Triple("Dropbox Plus", "reset", "云服务"),
            Triple("Linear Standard", "cycle", "开发"),
            Triple("Strava 订阅", "cycle", "健康"),
            Triple("百度网盘 SVIP", "cycle", "云服务"),
            Triple("Disney+ 标准", "once", "影音"),
            Triple("Cloudflare Pro", "cycle", "开发"),
        )
        return (0 until count).map { idx ->
            val (baseName, mode, cat) = entries[idx % entries.size]
            val offsetDays = when {
                idx % 9 == 0 -> -2 - (idx % 3)
                idx % 4 == 0 -> idx % 6
                else -> 12 + idx * 3
            }
            val expiry = if (mode == "lifetime") null else today.plusDays(offsetDays.toLong()).toString()
            val currency = if (idx % 3 == 0) "USD" else "CNY"
            val amount = if (currency == "USD") 4.99 + (idx % 5) * 5.0 else 15.0 + (idx % 8) * 18.0
            Subscription(
                id = "qa-demo-${idx + 1}",
                name = if (idx < entries.size) baseName else "$baseName #${idx + 1}",
                subscriptionMode = mode,
                customType = cat,
                category = cat,
                expiryDay = expiry,
                expiryDate = expiry,
                periodValue = if (idx % 5 == 0) 1 else if (idx % 2 == 0) 1 else 3,
                periodUnit = if (idx % 5 == 0) "year" else "month",
                amount = amount,
                currency = currency,
                isActive = true,
                autoRenew = mode == "cycle",
                expiryAction = if (mode == "once") "archive" else null,
                lifecycleState = "normal",
                notes = "QA 纯内存演示数据，不影响真实实例与提醒",
            )
        }
    }

    fun noopActions(): SubscriptionActions = SubscriptionActions(
        onEdit = {}, onClone = {},
        onDelete = { _, cb -> cb(false, "QA 演示只读") },
        onToggle = { _, _, cb -> cb(false, "QA 演示只读") },
        onRenew = { _, _, cb -> cb(false, "QA 演示只读") },
        onTestNotify = { _, cb -> cb(false, "QA 演示只读") },
        onChangeIcon = { _, _, _, cb -> cb(false, "QA 演示只读") },
        onResolveIcon = { _, _, _, _, cb -> cb(false, "QA 演示只读") },
        onUpdatePayment = { _, _, _, cb -> cb(false, "QA 演示只读") },
        onDeletePayment = { _, _, cb -> cb(false, "QA 演示只读") },
        onReplaceReminders = { _, _, cb -> cb(false, null, "QA 演示只读") },
        onAcknowledge = { _, _, cb -> cb(false, "QA 演示只读") },
        onApplyPreset = { _, cb -> cb(false, "QA 演示只读") },
    )
}

fun exportQaTraceCsv(context: Context, frames: List<DockTraceFrame>, fileName: String = "single.csv"): File {
    val dir = context.getExternalFilesDir("qa-traces") ?: File(context.filesDir, "qa-traces")
    dir.mkdirs()
    val out = File(dir, fileName)
    val text = buildString {
        appendLine(DockTraceFrame.CSV_HEADER)
        frames.forEach { appendLine(it.toCsvRow()) }
    }
    out.writeText(text, Charsets.UTF_8)
    return out
}

@Composable
fun DockComparisonHost(
    initialVariant: Variant = Variant.GLASS,
    lastSessionDiagnostic: String? = null,
    onClose: (() -> Unit)? = null,
    listState: LazyListState = rememberLazyListState(),
) {
    val context = LocalContext.current
    var variant by remember { mutableStateOf(initialVariant) }
    var themeMode by remember { mutableStateOf("light") }
    var navPrefs by remember { mutableStateOf(NavigationPreferences.DEFAULT.copy(preset = GlassPreset.CUSTOM)) }
    var selectedTab by remember { mutableIntStateOf(0) }
    var selectedSubId by remember { mutableStateOf<String?>("qa-demo-1") }
    var hudExpanded by remember { mutableStateOf(true) }
    var basePath by remember { mutableStateOf(MaterialPath.SOLID) }
    var indicatorPath by remember { mutableStateOf(MaterialPath.TINT_ONLY) }
    var recording by remember { mutableStateOf(false) }
    var statusMessage by remember { mutableStateOf<String?>(null) }
    val traceFrames = remember { mutableStateListOf<DockTraceFrame>() }

    val subscriptions = remember { QaDemoFixtures.subscriptions(32) }
    val actions = remember { QaDemoFixtures.noopActions() }
    val dockItems = remember {
        listOf(
            DockItem(DockId.SUBSCRIPTIONS, "订阅", Icons.Rounded.Subscriptions),
            DockItem(DockId.DASHBOARD, "仪表盘", Icons.Rounded.Dashboard),
            DockItem(DockId.LOGS, "日志", Icons.Rounded.Article),
            DockItem(DockId.SETTINGS, "设置", Icons.Rounded.Settings),
        )
    }

    SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, themeMode) {
        val isDark = AppTheme.isDark
        val env = remember(themeMode) { detectGlassEnvironment(context, glassEnabled = true, reduceMotion = false) }
        val source = rememberGlassBackdropSource(glassEnabled = true, tier = env.tier)
        var dockWindowRect by remember { mutableStateOf(android.graphics.Rect()) }
        val adaptiveForegroundDark = rememberReadabilityDark(
            source = source,
            fallbackDark = !isDark,
            enabled = true,
        ) { dockWindowRect.takeIf { it.width() > 0 && it.top > 0 } }
        val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
        val chrome = ShellChrome(
            dockItems = dockItems,
            selectedDockIndex = selectedTab,
            prefs = navPrefs,
            glassEnabled = true,
            reduceMotion = false,
            onDockSelect = { selectedTab = it },
            onDockReselect = { selectedTab = it },
        )

        // Exact MainShell single-backdrop-host pattern: ScreenScaffold creates the SOLE BackdropHost(source)
        // and reserves dock bottom padding; the QA dock sits as a sibling overlay above it (never recursive!).
        CompositionLocalProvider(
            LocalAppChromeHost provides true,
            LocalChromeBackdropSource provides source,
            LocalNavigationPreferences provides navPrefs,
            LocalGlassEnvironment provides env,
            LocalGlassForegroundDark provides adaptiveForegroundDark,
        ) {
            Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
                SubscriptionsScreen(
                    subscriptions = subscriptions,
                    categories = QaDemoFixtures.categories,
                    timezone = "Asia/Shanghai",
                    serverName = "QA 对照 · ${variant.label}",
                    lastSyncAt = null,
                    syncing = false,
                    offline = false,
                    syncError = null,
                    chrome = chrome,
                    actions = actions,
                    onRefresh = {},
                    onAdd = {},
                    onOpen = { selectedSubId = it },
                    onOpenServers = {},
                    onOpenHistory = {},
                    showDock = true,
                    selectedId = selectedSubId,
                    listState = listState,
                )

                CompositionLocalProvider(LocalBackdropSource provides source) {
                    // Mount strictly ONE dock renderer at a time; share identical state/list/theme.
                    Box(
                        Modifier
                            .align(Alignment.BottomCenter)
                            .padding(bottom = navBottom + navPrefs.bottomGap.dp)
                            .onGloballyPositioned { coords ->
                                val b = coords.boundsInWindow()
                                dockWindowRect = android.graphics.Rect(b.left.toInt(), b.top.toInt(), b.right.toInt(), b.bottom.toInt())
                            }
                    ) {
                        when (variant) {
                            Variant.P6 -> P6LiquidDock(
                                items = dockItems,
                                selectedIndex = selectedTab,
                                onSelect = { selectedTab = it },
                                onReselect = { selectedTab = it },
                                prefs = navPrefs,
                            )
                            Variant.MOTION -> LiquidDock(
                                items = dockItems,
                                selectedIndex = selectedTab,
                                onSelect = { selectedTab = it },
                                onReselect = { selectedTab = it },
                                prefs = navPrefs,
                                legacyMaterialFallback = true,
                                onMaterialPathsChanged = { b, i -> basePath = b; indicatorPath = i },
                                onTraceFrame = if (recording) { frame -> traceFrames.add(frame) } else null,
                            )
                            Variant.GLASS -> LiquidDock(
                                items = dockItems,
                                selectedIndex = selectedTab,
                                onSelect = { selectedTab = it },
                                onReselect = { selectedTab = it },
                                prefs = navPrefs,
                                legacyMaterialFallback = false,
                                onMaterialPathsChanged = { b, i -> basePath = b; indicatorPath = i },
                                onTraceFrame = if (recording) { frame -> traceFrames.add(frame) } else null,
                            )
                        }
                    }
                }

                // Compact collapsible QA overlay HUD at top (never modifies real preferences).
                Column(
                    Modifier
                        .align(Alignment.TopCenter)
                        .padding(top = statusTop + 6.dp, start = 10.dp, end = 10.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(Color(0xDD111827))
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                ) {
                    Row(
                        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Variant.entries.forEach { v ->
                            HudChip(
                                text = v.label,
                                selected = variant == v,
                                tag = "qa-variant-${v.key}",
                                onClick = { variant = v },
                            )
                        }
                        HudChip(
                            text = if (themeMode == "dark") "深色" else "浅色",
                            selected = false,
                            tag = "qa-theme-toggle",
                            onClick = { themeMode = if (themeMode == "dark") "light" else "dark" },
                        )
                        HudChip(
                            text = when (navPrefs.preset) {
                                GlassPreset.CLEAR -> "清透"
                                GlassPreset.FROSTED -> "磨砂"
                                GlassPreset.SOLID -> "纯色"
                                else -> "均衡"
                            },
                            selected = false,
                            tag = "qa-preset-cycle",
                            onClick = {
                                val next = when (navPrefs.preset) {
                                    GlassPreset.CUSTOM -> GlassPreset.CLEAR
                                    GlassPreset.CLEAR -> GlassPreset.FROSTED
                                    GlassPreset.FROSTED -> GlassPreset.SOLID
                                    else -> GlassPreset.CUSTOM
                                }
                                navPrefs = navPrefs.copy(preset = next)
                            },
                        )
                        HudChip(
                            text = if (recording) "停录(${traceFrames.size})" else "录帧",
                            selected = recording,
                            tag = "qa-record-trace",
                            onClick = {
                                if (!recording) {
                                    traceFrames.clear()
                                    recording = true
                                    statusMessage = "开始录制逐帧轨迹，请执行单槽 0->1 拖动"
                                } else {
                                    recording = false
                                    statusMessage = "已停止录制，共 ${traceFrames.size} 帧"
                                }
                            },
                        )
                        HudChip(
                            text = "导出CSV",
                            selected = false,
                            tag = "qa-export-trace",
                            onClick = {
                                recording = false
                                if (traceFrames.isEmpty()) {
                                    statusMessage = "暂无帧数据，请先点「录帧」再拖动"
                                } else {
                                    val file = exportQaTraceCsv(context, traceFrames)
                                    statusMessage = "已导出 ${traceFrames.size} 帧 → ${file.name}"
                                }
                            },
                        )
                        if (onClose != null) {
                            HudChip("退出", false, "qa-close", onClose)
                        }
                        HudChip(if (hudExpanded) "收起" else "详情", false, "qa-hud-toggle") {
                            hudExpanded = !hudExpanded
                        }
                    }
                    if (hudExpanded) {
                        Spacer(Modifier.height(4.dp))
                        Text(
                            "QA ${BuildConfig.VERSION_NAME} · sha ${BuildConfig.GIT_SHA} · ${variant.name} · " +
                                "路径 ${basePath.name}/${indicatorPath.name} · Shader ${GlassShaderTelemetry.count()} · " +
                                "选中 ${selectedSubId ?: "-"} · 列表 ${listState.firstVisibleItemIndex}:${listState.firstVisibleItemScrollOffset}" +
                                (if (!lastSessionDiagnostic.isNullOrBlank()) " · 登录诊断 $lastSessionDiagnostic" else ""),
                            color = Color(0xFFE5E7EB),
                            fontSize = 10.sp,
                            modifier = Modifier.testTag("qa-status"),
                        )
                        if (!statusMessage.isNullOrBlank()) {
                            Text(statusMessage!!, color = Color(0xFF93C5FD), fontSize = 10.sp)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun HudChip(text: String, selected: Boolean, tag: String, onClick: () -> Unit) {
    Text(
        text = text,
        color = if (selected) Color.White else Color(0xFFE5E7EB),
        fontSize = 11.sp,
        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(if (selected) Color(0xFF2563EB) else Color(0xFF374151))
            .clickable(onClick = onClick)
            .padding(horizontal = 9.dp, vertical = 4.dp)
            .testTag(tag),
    )
}
