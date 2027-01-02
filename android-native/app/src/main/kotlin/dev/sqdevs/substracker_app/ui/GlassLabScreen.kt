package dev.sqdevs.substracker_app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.BackdropHost
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.GlassLabGeometryInfo
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.design.glass.GlassShaderTelemetry
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.MaterialPath
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.glass.rememberGlassBackdropSource
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences

/** Four diagnostic rendering modes; the mapping is pure so tests can assert they differ. */
enum class GlassLabMode(val key: String, val label: String) {
    REAL("real", "真实底栏"),
    ZERO("zero", "零折射"),
    LENS("lens", "单层折射"),
    SOLID("solid", "无材质"),
}

object GlassLabIcons {
    fun items(): List<DockItem> = listOf(
        DockItem(DockId.SUBSCRIPTIONS, "订阅", Icons.Rounded.Subscriptions),
        DockItem(DockId.DASHBOARD, "仪表盘", Icons.Rounded.Dashboard),
        DockItem(DockId.LOGS, "日志", Icons.Rounded.Article),
        DockItem(DockId.SETTINGS, "设置", Icons.Rounded.Settings),
    )
}

object GlassLabPresets {
    fun prefs(base: NavigationPreferences, mode: GlassLabMode): NavigationPreferences = when (mode) {
        GlassLabMode.REAL -> base
        GlassLabMode.ZERO -> base.copy(material = base.material.copy(refraction = 0f, dispersion = 0f))
        GlassLabMode.LENS -> base
        GlassLabMode.SOLID -> NavigationPreferences.DEFAULT.copy(preset = GlassPreset.SOLID, labels = DockLabels.BOTH)
    }

    fun baseRefractionEnabled(mode: GlassLabMode): Boolean = when (mode) {
        GlassLabMode.REAL, GlassLabMode.LENS -> true
        GlassLabMode.ZERO, GlassLabMode.SOLID -> false
    }

    fun indicatorRefractionEnabled(mode: GlassLabMode): Boolean = when (mode) {
        GlassLabMode.REAL -> true
        GlassLabMode.ZERO, GlassLabMode.LENS, GlassLabMode.SOLID -> false
    }

    fun glassEnabled(chromeEnabled: Boolean, mode: GlassLabMode): Boolean = chromeEnabled && mode != GlassLabMode.SOLID

    /** Deterministic high-contrast top blocks A/B; asymmetric so only the top background changes. */
    fun topBlocks(variant: Int): List<Pair<Float, Color>> = if (variant == 0) {
        listOf(
            0.38f to Color(0xFFE11D48),
            0.22f to Color(0xFFFACC15),
            0.40f to Color(0xFF0F172A),
        )
    } else {
        listOf(
            0.42f to Color(0xFF0F172A),
            0.26f to Color(0xFF22D3EE),
            0.32f to Color(0xFF7C3AED),
        )
    }

    /** High-contrast checker (C) vs diagonal/vertical stripes (D) behind the dock. */
    fun bottomColors(variant: Int): List<Color> = if (variant == 0) {
        listOf(Color.Black, Color.White, Color(0xFFDC2626), Color(0xFF06B6D4), Color(0xFFFACC15), Color(0xFF1D4ED8))
    } else {
        listOf(Color(0xFF111827), Color(0xFFF472B6), Color(0xFFA3E635), Color.White, Color(0xFFF97316), Color.Black)
    }
}

@Composable
fun GlassLabScreen(chrome: ShellChrome, onBack: () -> Unit) {
    val colors = AppTheme.colors
    ScreenScaffold(
        title = "玻璃渲染诊断", subtitle = "仅在本机展示，不上报生产服务", collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
    ) { padding ->
        val env = LocalGlassEnvironment.current
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            SectionCard(title = "当前渲染路径") {
                LabLine("路径", env.tier.label, Modifier.testTag("glass-lab-tier-value"))
                LabLine("API Level", env.apiLevel.toString())
                LabLine("设备", env.model)
                LabLine("目标 FPS", env.targetFps.toString())
                LabLine("降级原因", env.reason ?: "无降级")
                LabLine("录制策略", "页面纯内容层单源录制；顶栏、底栏、弹层为同级 overlay，不自采样")
                LabLine("采样边界", "同根坐标系物理像素；只平移时以透镜原点减内容原点校准；不读取隐私层")
                LabLine("降级顺序", "减少采样/色散 → 关局部折射 → RenderEffect 模糊 → 实色/渐变")
                LabLine("标题/底栏背景", if (env.tier == GlassQualityTier.FULL) "AGSL RuntimeShader + RenderEffect" else "模拟器/降级路径，不记为 AGSL 通过")
            }
            Spacer(Modifier.height(12.dp))
            LabDemo(chrome)
            Spacer(Modifier.height(12.dp))
            InfoBanner("验收提示：只切换顶部，底栏保持不变；只切换底纹，底栏应跟随。拖动指示器检查文字无重影、底缘无硬线、GPU 未把玻璃合成层二次采样。模拟器 SwiftShader 不能记为原生折射通过。")
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun LabDemo(chrome: ShellChrome) {
    val context = LocalContext.current
    val base = remember(chrome.prefs) { chrome.prefs.copy(preset = GlassPreset.CUSTOM, material = chrome.prefs.material) }
    var mode by remember { mutableStateOf(GlassLabMode.REAL) }
    var topVariant by remember { mutableIntStateOf(0) }
    var bottomVariant by remember { mutableIntStateOf(0) }
    val glassOn = GlassLabPresets.glassEnabled(chrome.glassEnabled, mode)
    val env = remember(glassOn) { detectGlassEnvironment(context, glassOn, chrome.reduceMotion) }
    val source = rememberGlassBackdropSource(glassOn, env.tier)
    val items = GlassLabIcons.items()
    var selected by remember { mutableStateOf(0) }
    var basePath by remember { mutableStateOf(MaterialPath.SOLID) }
    var indicatorPath by remember { mutableStateOf(MaterialPath.TINT_ONLY) }
    val modePrefs = remember(mode, base) { GlassLabPresets.prefs(base, mode) }
    val baseRefraction = GlassLabPresets.baseRefractionEnabled(mode)
    val indicatorRefraction = GlassLabPresets.indicatorRefractionEnabled(mode)
    Column {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            GlassLabMode.entries.forEach { item ->
                Text(
                    item.label, color = if (mode == item) Color.White else AppTheme.colors.onBackground, fontSize = 11.sp,
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(if (mode == item) AppTheme.colors.accent else AppTheme.colors.fill2)
                        .clickable { mode = item }
                        .padding(horizontal = 9.dp, vertical = 6.dp)
                        .testTag("lab-mode-${item.key}"),
                )
            }
        }
        Spacer(Modifier.height(8.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            LabToggle("切换顶部 A/B", "lab-top-toggle") { topVariant = 1 - topVariant }
            LabToggle("切换底纹 C/D", "lab-bottom-toggle") { bottomVariant = 1 - bottomVariant }
        }
        Spacer(Modifier.height(8.dp))
        Box(
            Modifier.fillMaxWidth().height(360.dp).clip(RoundedCornerShape(20.dp))
                .testTag("glass-lab-stage")
                .semantics { contentDescription = "玻璃实验室画布" }
        ) {
            BackdropHost(
                source = source,
                modifier = Modifier.fillMaxSize(),
                content = {
                    Column(Modifier.fillMaxSize()) {
                        // Top 140dp: asymmetric high-contrast blocks; far above the dock lens region.
                        Row(Modifier.fillMaxWidth().height(140.dp)) {
                            GlassLabPresets.topBlocks(topVariant).forEach { (weight, color) ->
                                Box(Modifier.weight(weight).fillMaxSize().background(color))
                            }
                        }
                        // Bottom 220dp: high-contrast checker/stripes sitting directly under the dock.
                        LabBottomTexture(
                            variant = bottomVariant,
                            modifier = Modifier.fillMaxWidth().weight(1f),
                        )
                    }
                },
                overlay = { s ->
                    androidx.compose.runtime.CompositionLocalProvider(LocalBackdropSource provides s) {
                        Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp)) {
                            LiquidDock(
                                items = items, selectedIndex = selected,
                                onSelect = { selected = it }, onReselect = { selected = it },
                                prefs = modePrefs.copy(
                                    scroll = dev.sqdevs.substracker.domain.model.DockScrollMode.FIXED,
                                    motion = DockMotion.STANDARD,
                                ),
                                lumaEstimate = 0.5f,
                                baseRefractionEnabled = baseRefraction,
                                indicatorRefractionEnabled = indicatorRefraction,
                                onMaterialPathsChanged = { b, i -> basePath = b; indicatorPath = i },
                            )
                        }
                    }
                },
            )
        }
        Spacer(Modifier.height(6.dp))
        Text(
            "模式：${mode.label} · 顶部：${if (topVariant == 0) "A" else "B"} · 底纹：${if (bottomVariant == 0) "C" else "D"} · " +
                "路径：${basePath.name}/${indicatorPath.name} · Shader 构造 ${GlassShaderTelemetry.count()} · " +
                "实际环境：${env.tier.label} · 采样重算 ${source.samplingEpoch} 次 · ${GlassLabGeometryInfo.summary(env.apiLevel)}",
            color = AppTheme.colors.secondaryText, fontSize = 11.sp,
            modifier = Modifier.testTag("glass-lab-status"),
        )
    }
}

@Composable
private fun LabToggle(label: String, tag: String, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(
        label, color = colors.onBackground, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(colors.fill2)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp)
            .testTag(tag),
    )
}

@Composable
private fun LabBottomTexture(variant: Int, modifier: Modifier = Modifier) {
    val colors = GlassLabPresets.bottomColors(variant)
    Canvas(modifier) {
        val cell = 28.dp.toPx().coerceAtLeast(1f)
        val cols = kotlin.math.ceil(size.width / cell).toInt().coerceAtLeast(1)
        val rows = kotlin.math.ceil(size.height / cell).toInt().coerceAtLeast(1)
        if (variant == 0) {
            // Checkerboard: every cell has a high-contrast neighbour.
            for (y in 0 until rows) for (x in 0 until cols) {
                val color = colors[(x + y * 2) % colors.size]
                drawRect(color, Offset(x * cell, y * cell), Size(cell + 1f, cell + 1f))
            }
        } else {
            // Diagonal stripes with hard color boundaries.
            val stripe = 22.dp.toPx().coerceAtLeast(1f)
            val span = size.width + size.height
            var i = 0
            var x = -size.height
            while (x < span) {
                val color = colors[i % colors.size]
                val path = androidx.compose.ui.graphics.Path().apply {
                    moveTo(x, 0f)
                    lineTo(x + stripe, 0f)
                    lineTo(x + stripe + size.height, size.height)
                    lineTo(x + size.height, size.height)
                    close()
                }
                drawPath(path, color)
                x += stripe
                i++
            }
        }
    }
}

@Composable
private fun LabLine(label: String, value: String, valueModifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Text(label, color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.weight(0.28f))
        Text(value, color = colors.onBackground, fontSize = 12.sp, modifier = valueModifier.weight(0.72f))
    }
}
