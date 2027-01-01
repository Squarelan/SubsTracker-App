package dev.sqdevs.substracker_app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.BackdropHost
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.glass.rememberGlassBackdropSource
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences

@Composable
fun GlassLabScreen(chrome: ShellChrome, onBack: () -> Unit) {
    val colors = AppTheme.colors
    ScreenScaffold(
        title = "玻璃渲染诊断", subtitle = "仅在本机展示，不上报生产服务", collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        actions = { GlassAction(Icons.Rounded.ArrowBack, "返回", onBack) },
    ) { padding ->
        val env = LocalGlassEnvironment.current
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            SectionCard(title = "当前渲染路径") {
                LabLine("路径", env.tier.label)
                LabLine("API Level", env.apiLevel.toString())
                LabLine("设备", env.model)
                LabLine("目标 FPS", env.targetFps.toString())
                LabLine("降级原因", env.reason ?: "无降级")
                LabLine("录制策略", "页面纯内容层单源录制；顶栏、底栏、弹层为同级 overlay，不自采样")
                LabLine("采样边界", "同根坐标系物理像素；只平移时以透镜原点减内容原点校准；不读取隐私层")
                LabLine("降级顺序", "减少采样/色散 → 关局部折射 → RenderEffect 模糊 → 实色/渐变")
            }
            Spacer(Modifier.height(12.dp))
            LabDemo(chrome)
            Spacer(Modifier.height(12.dp))
            InfoBanner("验收提示：固定顶栏换色时底栏内部必须变化；固定顶栏换底纹时清透档 ROI 变化更大；拖动指示器检查文字无重影、底缘无硬线、GPU 未把玻璃合成层二次采样。模拟器 SwiftShader 不能记为原生折射通过。")
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun LabDemo(chrome: ShellChrome) {
    val context = LocalContext.current
    val colors = AppTheme.colors
    val base = remember(chrome.prefs) { chrome.prefs.copy(preset = GlassPreset.CUSTOM, material = chrome.prefs.material) }
    var mode by remember { mutableStateOf("real") }
    val modePrefs = when (mode) {
        "zero" -> base.copy(material = base.material.copy(refraction = 0f, dispersion = 0f))
        "lens" -> base.copy(material = base.material.copy(refraction = 14f, dispersion = 0.5f))
        "solid" -> NavigationPreferences.DEFAULT.copy(preset = GlassPreset.SOLID, labels = DockLabels.BOTH)
        else -> base
    }
    val glassOn = mode != "solid" && chrome.glassEnabled
    val env = remember(glassOn) { detectGlassEnvironment(context, glassOn, chrome.reduceMotion) }
    val source = rememberGlassBackdropSource(glassOn, env.tier)
    val items = listOf(
        DockItem(DockId.SUBSCRIPTIONS, "订阅", androidx.compose.material.icons.Icons.Rounded.ArrowBack),
        DockItem(DockId.DASHBOARD, "仪表盘", androidx.compose.material.icons.Icons.Rounded.ArrowBack),
        DockItem(DockId.LOGS, "日志", androidx.compose.material.icons.Icons.Rounded.ArrowBack),
        DockItem(DockId.SETTINGS, "设置", androidx.compose.material.icons.Icons.Rounded.ArrowBack),
    )
    var selected by remember { mutableStateOf(0) }
    Column {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(6.dp)) {
            listOf("real" to "真实底栏", "zero" to "零折射", "lens" to "单层折射", "solid" to "无材质").forEach { (key, label) ->
                Text(label, color = if (mode == key) Color.White else colors.onBackground, fontSize = 11.sp,
                    modifier = Modifier.clip(RoundedCornerShape(50)).background(if (mode == key) colors.accent else colors.fill2)
                        .androidxClickable { mode = key }.padding(horizontal = 9.dp, vertical = 6.dp))
            }
        }
        Spacer(Modifier.height(8.dp))
        Box(Modifier.fillMaxWidth().height(240.dp).clip(RoundedCornerShape(20.dp))) {
            BackdropHost(
                source = source,
                modifier = Modifier.fillMaxWidth().height(240.dp),
                content = {
                    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState())) {
                        Box(Modifier.fillMaxWidth().height(64.dp).background(Brush.horizontalGradient(listOf(Color(0xFF2563EB), Color(0xFFEF4444), Color(0xFF22C55E)))))
                        Box(Modifier.fillMaxWidth().height(54.dp).background(Color(0xFFF5F6F8)))
                        Box(Modifier.fillMaxWidth().height(64.dp).background(Color(0xFF05070B)))
                        Box(Modifier.fillMaxWidth().height(70.dp).background(Brush.horizontalGradient(listOf(Color(0xFF14B8A6), Color(0xFF3B82F6), Color(0xFFA855F7)))))
                        Text("顶部非对称色块 A/B · 底部蓝绿斜纹 C/D · 用于检查重影、镜像、边缘折射与文字副本", color = Color.White, fontSize = 12.sp, modifier = Modifier.padding(12.dp))
                        Box(Modifier.fillMaxWidth().height(90.dp).background(Color(0xFFFBBF24)))
                        Box(Modifier.fillMaxWidth().height(90.dp).background(Color(0xFF111827)))
                    }
                },
                overlay = { s ->
                    androidx.compose.runtime.CompositionLocalProvider(LocalBackdropSource provides s) {
                        Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp)) {
                            LiquidDock(
                                items = items, selectedIndex = selected,
                                onSelect = { selected = it }, onReselect = { selected = it },
                                prefs = modePrefs.copy(scroll = dev.sqdevs.substracker.domain.model.DockScrollMode.FIXED, motion = DockMotion.STANDARD),
                                lumaEstimate = 0.5f,
                            )
                        }
                    }
                },
            )
        }
        Spacer(Modifier.height(6.dp))
        Text("模式：${when (mode) { "real" -> "真实底栏（按当前材质与系统能力）"; "zero" -> "单层零折射（仅模糊+染色+高光）"; "lens" -> "单层折射（14dp/0.5 色散）"; else -> "无材质（实色降级）" }} · 环境：${env.tier.label}", color = colors.secondaryText, fontSize = 11.sp)
    }
}

@Composable
private fun LabLine(label: String, value: String) {
    val colors = AppTheme.colors
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Text(label, color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.weight(0.28f))
        Text(value, color = colors.onBackground, fontSize = 12.sp, modifier = Modifier.weight(0.72f))
    }
}

private fun Modifier.androidxClickable(onClick: () -> Unit): Modifier =
    this.clickable(onClick = onClick)
