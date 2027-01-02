package dev.sqdevs.substracker.feature.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.DragHandle
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.ArrowUpward
import androidx.compose.material.icons.rounded.RestartAlt
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.Icon
import top.yukonga.miuix.kmp.basic.Slider
import top.yukonga.miuix.kmp.basic.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.EmptyState
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.components.SwitchRow
import dev.sqdevs.substracker.design.glass.BackdropHost
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalMiuixBackdrop
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.glass.isMiuixLiquidGlassRuntimeAvailable
import dev.sqdevs.substracker.design.glass.rememberGlassBackdropSource
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import top.yukonga.miuix.kmp.blur.layerBackdrop
import top.yukonga.miuix.kmp.blur.rememberLayerBackdrop
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.DockScrollMode
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.model.GlassMaterialTuning
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.sanitizeDockLabel
import androidx.compose.ui.platform.LocalContext

private data class AppearanceSnapshot(
    val nav: NavigationPreferences,
    val preset: AppThemePreset,
    val mode: String,
    val glass: Boolean,
    val reduceMotion: Boolean,
)

@Composable
fun AppearanceScreen(
    navPrefs: NavigationPreferences,
    themePreset: AppThemePreset,
    themeMode: String,
    glassEnabled: Boolean,
    reduceMotion: Boolean,
    savedPreset: NavigationPreferences?,
    savedPresetName: String?,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onApply: (nav: NavigationPreferences, preset: AppThemePreset, mode: String, glass: Boolean, reduceMotion: Boolean) -> Unit,
    onSavePreset: (NavigationPreferences, String) -> Unit,
    onDeletePreset: () -> Unit,
) {
    val colors = AppTheme.colors
    val context = LocalContext.current
    val applied = AppearanceSnapshot(navPrefs, themePreset, themeMode, glassEnabled, reduceMotion)
    var draftNav by remember { mutableStateOf(navPrefs) }
    var draftPreset by remember { mutableStateOf(themePreset) }
    var draftMode by remember { mutableStateOf(themeMode) }
    var draftGlass by remember { mutableStateOf(glassEnabled) }
    var draftReduceMotion by remember { mutableStateOf(reduceMotion) }
    var undoSnapshot by remember { mutableStateOf(applied) }
    var previewIndex by remember { mutableStateOf(0) }
    var message by remember { mutableStateOf<String?>(null) }
    var showDiscard by remember { mutableStateOf(false) }
    var showReset by remember { mutableStateOf(false) }
    var showSavePreset by remember { mutableStateOf(false) }
    var showDeletePreset by remember { mutableStateOf(false) }
    var presetName by remember { mutableStateOf(savedPresetName ?: "我的预设") }
    val dirty = draftNav.normalize() != applied.nav || draftPreset != applied.preset || draftMode != applied.mode || draftGlass != applied.glass || draftReduceMotion != applied.reduceMotion

    fun applyCurrent(nav: NavigationPreferences = draftNav, preset: AppThemePreset = draftPreset, mode: String = draftMode, glass: Boolean = draftGlass, reduce: Boolean = draftReduceMotion) {
        val cleanNav = nav.normalize()
        undoSnapshot = AppearanceSnapshot(applied.nav, applied.preset, applied.mode, applied.glass, applied.reduceMotion)
        onApply(cleanNav, preset, mode, glass, reduce)
        draftNav = cleanNav; draftPreset = preset; draftMode = mode; draftGlass = glass; draftReduceMotion = reduce
        message = "已应用；已写入本机偏好（底部导航真实预览与设置保持一致）"
    }

    val env = LocalGlassEnvironment.current
    val previewSource = rememberGlassBackdropSource(draftGlass && env.tier.allowsBackdrop, env.tier)
    val icons = mapOf(
        DockId.SUBSCRIPTIONS to androidx.compose.material.icons.Icons.Rounded.Subscriptions,
        DockId.DASHBOARD to androidx.compose.material.icons.Icons.Rounded.Dashboard,
        DockId.LOGS to androidx.compose.material.icons.Icons.Rounded.Article,
        DockId.SETTINGS to androidx.compose.material.icons.Icons.Rounded.Settings,
    )
    val previewItems = remember(draftNav) {
        draftNav.visibleOrder.map { id -> DockItem(id, draftNav.labelFor(id), icons[id] ?: androidx.compose.material.icons.Icons.Rounded.Settings) }
    }

    ScreenScaffold(
        title = "外观与导航", subtitle = null, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = { if (dirty) showDiscard = true else onBack() },
        actions = listOf(TopBarAction(Icons.Rounded.RestartAlt, "恢复默认", { showReset = true }, secondary = true)),
        modals = {
            if (showDiscard) AppDialog(show = true, title = "还有未应用的更改", summary = "离开后草稿不会写入真实偏好；底部导航库与业务路由未被修改。", confirmText = "放弃更改", dismissText = "继续编辑", destructive = true,
                onConfirm = { showDiscard = false; onBack() }, onDismiss = { showDiscard = false })
            if (showReset) AppDialog(show = true, title = "恢复默认导航与材质？", summary = "将草稿重置为默认底栏顺序、显示与默认材质参数；点击「应用」后才会写入真实偏好。", confirmText = "恢复默认",
                onConfirm = { showReset = false; draftNav = NavigationPreferences.DEFAULT; draftGlass = true; draftPreset = AppThemePreset.VERCEL_BLACK; draftMode = "system"; draftReduceMotion = false; message = "已恢复默认草稿，请点击应用使其生效" },
                onDismiss = { showReset = false })
            if (showSavePreset) {
                AppDialog(show = true, title = "保存自定义预设", summary = "保存当前草稿为单个本地预设；旧预设会被覆盖，不新增不兼容的枚举值。", confirmText = "保存",
                    onConfirm = {
                        val name = presetName.trim().ifBlank { "我的预设" }
                        onSavePreset(draftNav, name); showSavePreset = false; message = "已保存自定义预设：$name"
                    }, onDismiss = { showSavePreset = false }) {
                    AppTextField(presetName, { presetName = it }, "预设名称", Modifier.fillMaxWidth())
                }
            }
            if (showDeletePreset) AppDialog(show = true, title = "删除自定义预设？", destructive = true, confirmText = "删除", summary = "将删除本机保存的旧单预设；当前已应用的偏好不受影响。",
                onConfirm = { showDeletePreset = false; onDeletePreset(); message = "已删除自定义预设" }, onDismiss = { showDeletePreset = false })
        },
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (!message.isNullOrBlank()) InfoBanner(message!!)
            SectionCard(title = "主题与模式") {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf("system" to "跟随系统", "light" to "浅色", "dark" to "深色").forEach { (mode, label) ->
                        ChoiceChip(label, draftMode == mode) { draftMode = mode }
                    }
                }
                Spacer(Modifier.height(10.dp))
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    AppThemePreset.entries.forEach { preset ->
                        Row(
                            Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(if (draftPreset == preset) colors.accent.copy(alpha = 0.12f) else colors.fill1)
                                .clickable { draftPreset = preset }.padding(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Box(Modifier.size(26.dp).clip(CircleShape).background(Color(preset.darkBg)).then(Modifier))
                            Spacer(Modifier.width(6.dp))
                            Box(Modifier.size(26.dp).clip(CircleShape).background(Color(preset.accent)))
                            Spacer(Modifier.width(10.dp))
                            Text(preset.label, color = colors.onBackground, fontSize = 14.sp, fontWeight = if (draftPreset == preset) FontWeight.Bold else FontWeight.Normal, modifier = Modifier.weight(1f))
                            if (draftPreset == preset) Text("已选择", color = colors.accent, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                SwitchRow("全局玻璃材质", "关闭后所有区域使用实色/渐变降级；开启时按 API 能力分层渲染", draftGlass, { draftGlass = it })
                SwitchRow("独立操作键玻璃", "顶部与表单的图标/保存按钮启用材质；高频行内按钮始终轻量", draftNav.glassButtons, { draftNav = draftNav.copy(glassButtons = it) })
                SwitchRow("减少动态效果", "降低动效并关闭实时折射，优先可读性", draftReduceMotion, { draftReduceMotion = it })
            }

            SectionCard(title = "真实底栏实时预览") {
                val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
                val previewMiuixEnabled = isIosParity &&
                    isMiuixLiquidGlassRuntimeAvailable() &&
                    env.tier.allowsRefraction &&
                    draftGlass &&
                    !draftReduceMotion
                val previewMiuixBackdrop = if (previewMiuixEnabled) {
                    rememberLayerBackdrop {
                        drawRect(colors.background)
                        drawContent()
                    }
                } else null
                Box(Modifier.fillMaxWidth().height(230.dp).clip(RoundedCornerShape(20.dp))) {
                    BackdropHost(
                        source = previewSource,
                        modifier = Modifier.fillMaxWidth().height(230.dp),
                        content = {
                            Column(
                                Modifier.fillMaxWidth()
                                    .then(if (previewMiuixBackdrop != null) Modifier.layerBackdrop(previewMiuixBackdrop) else Modifier)
                                    .verticalScroll(rememberScrollState()),
                            ) {
                                Box(Modifier.fillMaxWidth().height(70.dp).background(androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(Color(0xFF4C8DFF), Color(0xFFF59E0B), Color(0xFFDB2777)))))
                                Box(Modifier.fillMaxWidth().height(60.dp).background(Color(0xFFF5F6F8)))
                                Box(Modifier.fillMaxWidth().height(70.dp).background(Color(0xFF05070B)))
                                Box(Modifier.fillMaxWidth().height(80.dp).background(androidx.compose.ui.graphics.Brush.horizontalGradient(listOf(Color(0xFF059669), Color(0xFF0EA5E9), Color(0xFF7C3AED)))))
                                Text("这里有滚动彩卡、黑白文字与明亮/深色分区，供观察折射、边缘高光与可读性。", color = Color.White, fontSize = 12.sp, modifier = Modifier.padding(12.dp))
                                Box(Modifier.fillMaxWidth().height(100.dp).background(Color(0xFFF7C948)))
                                Box(Modifier.fillMaxWidth().height(100.dp).background(Color(0xFF1B1D22)))
                            }
                        },
                        overlay = { s ->
                            androidx.compose.runtime.CompositionLocalProvider(
                                LocalBackdropSource provides s,
                                LocalMiuixBackdrop provides previewMiuixBackdrop,
                            ) {
                                if (previewItems.isNotEmpty()) {
                                    Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp)) {
                                        LiquidDock(
                                            items = previewItems.map { DockItem(it.id, it.label, icons[it.id] ?: it.icon) },
                                            selectedIndex = previewIndex.coerceIn(0, previewItems.lastIndex),
                                            onSelect = { previewIndex = it },
                                            onReselect = { previewIndex = it },
                                            prefs = draftNav,
                                            searchPlacement = draftNav.search,
                                            lumaEstimate = 0.55f,
                                        )
                                    }
                                }
                            }
                        },
                    )
                }
                Spacer(Modifier.height(6.dp))
                Text("预览与实装使用同一 LiquidDock 渲染组件；拖动指示器、切换明暗仅影响预览，不改变真实导航栈。", color = colors.tertiaryText, fontSize = 11.sp)
            }

            SectionCard(title = "底栏布局与行为") {
                Text("显示模式", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Row(Modifier.padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ChoiceChip("图文", draftNav.labels == DockLabels.BOTH) { draftNav = draftNav.copy(labels = DockLabels.BOTH) }
                    ChoiceChip("仅图标", draftNav.labels == DockLabels.ICONS) { draftNav = draftNav.copy(labels = DockLabels.ICONS) }
                    ChoiceChip("仅文字", draftNav.labels == DockLabels.TEXT) { draftNav = draftNav.copy(labels = DockLabels.TEXT) }
                }
                Text("搜索入口", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Row(Modifier.padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ChoiceChip("顶部", draftNav.search == DockSearch.TOP) { draftNav = draftNav.copy(search = DockSearch.TOP) }
                    ChoiceChip("内嵌", draftNav.search == DockSearch.INLINE) { draftNav = draftNav.copy(search = DockSearch.INLINE) }
                    ChoiceChip("独立", draftNav.search == DockSearch.DETACHED) { draftNav = draftNav.copy(search = DockSearch.DETACHED) }
                }
                Text("滚动收起", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Row(Modifier.padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ChoiceChip("固定", draftNav.scroll == DockScrollMode.FIXED) { draftNav = draftNav.copy(scroll = DockScrollMode.FIXED) }
                    ChoiceChip("紧凑", draftNav.scroll == DockScrollMode.COMPACT, enabled = draftNav.labels != DockLabels.TEXT) { draftNav = draftNav.copy(scroll = DockScrollMode.COMPACT) }
                    ChoiceChip("隐藏", draftNav.scroll == DockScrollMode.HIDE) { draftNav = draftNav.copy(scroll = DockScrollMode.HIDE) }
                }
                Text("动效", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                Row(Modifier.padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ChoiceChip("无动效", draftNav.motion == DockMotion.STATIC) { draftNav = draftNav.copy(motion = DockMotion.STATIC) }
                    ChoiceChip("标准", draftNav.motion == DockMotion.STANDARD) { draftNav = draftNav.copy(motion = DockMotion.STANDARD) }
                    ChoiceChip("灵动", draftNav.motion == DockMotion.BOUNCY) { draftNav = draftNav.copy(motion = DockMotion.BOUNCY) }
                }
                if (draftNav.labels == DockLabels.TEXT && draftNav.scroll == DockScrollMode.COMPACT) {
                    InfoBanner("文字模式与「紧凑」冲突：有效滚动固定为 fixed，草稿保留原值。", warning = true)
                }
                Spacer(Modifier.height(4.dp))
                SwitchRow("悬浮底栏", "关闭后贴底全宽显示", draftNav.floating, { draftNav = draftNav.copy(floating = it) })
                SwitchRow("拖动切换", "横向拖动指示器后松手提交一次；纵向滑动交给列表", draftNav.drag, { draftNav = draftNav.copy(drag = it) })
                SwitchRow("触感反馈", "越过槽位最多触发一次触感", draftNav.haptics, { draftNav = draftNav.copy(haptics = it) })
                SliderRow("底栏高度", draftNav.height.toFloat(), 56f..76f, "${draftNav.height}dp", { draftNav = draftNav.copy(height = NavigationPreferences.normalizeHeight(it.toInt())) })
                SliderRow("宽度百分比", (draftNav.widthPercent ?: 100).toFloat(), 74f..100f, if (draftNav.widthPercent == null) "自适应" else "${draftNav.widthPercent}%", {
                    val v = it.toInt(); draftNav = draftNav.copy(widthPercent = if (v >= 100) null else v)
                })
                SliderRow("左右边距", draftNav.sideMargin.toFloat(), 0f..32f, "${draftNav.sideMargin}dp", { draftNav = draftNav.copy(sideMargin = it.toInt()) })
                SliderRow("底部间距", draftNav.bottomGap.toFloat(), 8f..36f, "${draftNav.bottomGap}dp", { draftNav = draftNav.copy(bottomGap = it.toInt()) })
            }

            SectionCard(title = "底栏项目与标签") {
                draftNav.order.forEachIndexed { index, id ->
                    val hidden = draftNav.hidden.contains(id)
                    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(id.defaultLabel, color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                if (DockId.protectedIds.contains(id)) { Spacer(Modifier.width(6.dp)); Text("不可隐藏", color = colors.tertiaryText, fontSize = 10.sp) }
                            }
                            Text(if (hidden) "已隐藏（从订阅更多进入）" else "显示中", color = colors.secondaryText, fontSize = 11.sp)
                        }
                        if (!DockId.protectedIds.contains(id)) {
                            Text(if (hidden) "显示" else "隐藏", color = colors.accent, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                                    draftNav = draftNav.copy(hidden = if (hidden) draftNav.hidden - id else draftNav.hidden + id)
                                }.padding(8.dp))
                        }
                        val dragDensity = androidx.compose.ui.platform.LocalDensity.current
                        var dragAccum by remember(id) { mutableStateOf(0f) }
                        Icon(
                            Icons.Rounded.DragHandle, "拖动排序", tint = colors.secondaryText,
                            modifier = Modifier.pointerInput(id, draftNav.order) {
                                detectDragGesturesAfterLongPress { change, dragAmount ->
                                    change.consume()
                                    dragAccum += dragAmount.y
                                    val threshold = 44.dp.toPx()
                                    if (dragAccum > threshold && index < draftNav.order.lastIndex) {
                                        val list = draftNav.order.toMutableList(); val moved = list.removeAt(index); list.add(index + 1, moved); draftNav = draftNav.copy(order = list); dragAccum = 0f
                                    } else if (dragAccum < -threshold && index > 0) {
                                        val list = draftNav.order.toMutableList(); val moved = list.removeAt(index); list.add(index - 1, moved); draftNav = draftNav.copy(order = list); dragAccum = 0f
                                    }
                                }
                            }.padding(8.dp).size(19.dp),
                        )
                        Icon(Icons.Rounded.ArrowUpward, "上移", tint = if (index == 0) colors.tertiaryText else colors.onBackground,
                            modifier = Modifier.clip(CircleShape).clickable(enabled = index > 0) {
                                val list = draftNav.order.toMutableList(); val removed = list.removeAt(index); list.add(index - 1, removed); draftNav = draftNav.copy(order = list)
                            }.padding(8.dp).size(19.dp))
                        Icon(Icons.Rounded.ArrowDownward, "下移", tint = if (index == draftNav.order.lastIndex) colors.tertiaryText else colors.onBackground,
                            modifier = Modifier.clip(CircleShape).clickable(enabled = index < draftNav.order.lastIndex) {
                                val list = draftNav.order.toMutableList(); val removed = list.removeAt(index); list.add(index + 1, removed); draftNav = draftNav.copy(order = list)
                            }.padding(8.dp).size(19.dp))
                    }
                    var labelText by remember(id, draftNav.labelsById[id]) { mutableStateOf(draftNav.labelsById[id] ?: "") }
                    AppTextField(labelText, { input ->
                        val clean = sanitizeDockLabel(input)
                        labelText = input
                        draftNav = draftNav.copy(labelsById = if (clean.isEmpty()) draftNav.labelsById - id else draftNav.labelsById + (id to clean))
                    }, "标签（留空恢复「${id.defaultLabel}」，最多 4 个字素）", Modifier.fillMaxWidth(), singleLine = true)
                }
            }

            SectionCard(title = "玻璃材质与八参数") {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ChoiceChip("清透", draftNav.preset == GlassPreset.CLEAR) { draftNav = draftNav.copy(preset = GlassPreset.CLEAR) }
                    ChoiceChip("均衡", draftNav.preset == GlassPreset.CUSTOM) { draftNav = draftNav.copy(preset = GlassPreset.CUSTOM, material = GlassMaterialTuning()) }
                    ChoiceChip("磨砂", draftNav.preset == GlassPreset.FROSTED) { draftNav = draftNav.copy(preset = GlassPreset.FROSTED) }
                    ChoiceChip("纯色", draftNav.preset == GlassPreset.SOLID) { draftNav = draftNav.copy(preset = GlassPreset.SOLID) }
                }
                Spacer(Modifier.height(6.dp))
                val m = draftNav.material
                fun update(block: (GlassMaterialTuning) -> GlassMaterialTuning) {
                    draftNav = draftNav.copy(material = block(m).normalized(), preset = GlassPreset.CUSTOM)
                }
                SliderRow("模糊半径", m.blur, 0f..24f, "%.1f dp".format(m.blur), { update { c -> c.copy(blur = it) } })
                SliderRow("浅色染色", m.alphaLight, 0.10f..0.95f, "%.2f".format(m.alphaLight), { update { c -> c.copy(alphaLight = it) } })
                SliderRow("深色染色", m.alphaDark, 0.10f..0.95f, "%.2f".format(m.alphaDark), { update { c -> c.copy(alphaDark = it) } })
                SliderRow("折射强度", m.refraction, 0f..24f, "%.1f dp".format(m.refraction), { update { c -> c.copy(refraction = it) } })
                SliderRow("边缘高光", m.highlight, 0f..1.2f, "%.2f".format(m.highlight), { update { c -> c.copy(highlight = it) } })
                SliderRow("可读性遮罩", m.readability, 0f..1f, "%.2f".format(m.readability), { update { c -> c.copy(readability = it) } })
                SliderRow("指示器强度", m.indicatorStrength, 0f..1.2f, "%.2f".format(m.indicatorStrength), { update { c -> c.copy(indicatorStrength = it) } })
                SliderRow("色散", m.dispersion, 0f..1f, "%.2f".format(m.dispersion), { update { c -> c.copy(dispersion = it) } })
                Spacer(Modifier.height(6.dp))
                Text("三锚点清透/均衡/磨砂为连续参数曲线；均衡落盘为 custom，不引入不兼容旧枚举。滑块只改草稿，点击「应用」才写入。", color = colors.tertiaryText, fontSize = 11.sp)
            }

            SectionCard(title = "预设管理") {
                Text(if (savedPreset == null) "尚无已保存的自定义预设。" else "已保存预设：${savedPresetName ?: "未命名"}", color = colors.secondaryText, fontSize = 13.sp)
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AppButton("保存自定义", { showSavePreset = true }, Modifier.weight(1f), secondary = true)
                    AppButton("加载预设", { savedPreset?.let { p -> draftNav = p; previewIndex = 0; message = "已加载预设到草稿，请点击应用" } }, Modifier.weight(1f), secondary = true, enabled = savedPreset != null)
                }
                if (savedPreset != null) {
                    Spacer(Modifier.height(8.dp))
                    AppButton("删除预设", { showDeletePreset = true }, Modifier.fillMaxWidth(), secondary = true, destructive = true)
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                AppButton("撤销", { val u = undoSnapshot; draftNav = u.nav; draftPreset = u.preset; draftMode = u.mode; draftGlass = u.glass; draftReduceMotion = u.reduceMotion; message = "已恢复到上次应用前的快照（尚未写入）" }, Modifier.weight(1f), secondary = true)
                AppButton("应用", { applyCurrent() }, Modifier.weight(1f))
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun ChoiceChip(label: String, selected: Boolean, enabled: Boolean = true, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(label, color = if (!enabled) colors.tertiaryText else if (selected) Color.White else colors.onBackground, fontSize = 13.sp,
        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2)
            .clickable(enabled = enabled, onClick = onClick).padding(horizontal = 12.dp, vertical = 8.dp))
}

@Composable
private fun SliderRow(label: String, value: Float, range: ClosedFloatingPointRange<Float>, valueText: String, onChange: (Float) -> Unit) {
    val colors = AppTheme.colors
    Column(Modifier.padding(vertical = 2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, color = colors.onBackground, fontSize = 13.sp, modifier = Modifier.weight(1f))
            Text(valueText, color = colors.secondaryText, fontSize = 12.sp)
        }
        Slider(
            value = value.coerceIn(range.start, range.endInclusive),
            onValueChange = onChange,
            valueRange = range,
            colors = SliderDefaults.sliderColors(
                foregroundColor = colors.accent,
                backgroundColor = colors.fill2,
                thumbColor = Color.White,
            ),
            modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
        )
    }
}
