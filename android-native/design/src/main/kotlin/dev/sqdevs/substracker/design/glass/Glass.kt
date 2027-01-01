package dev.sqdevs.substracker.design.glass

import android.app.ActivityManager
import android.content.Context
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.RuntimeShader
import android.graphics.Shader as AndroidShader
import android.os.Build
import android.os.PowerManager
import androidx.annotation.RequiresApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.RenderEffect
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import dev.sqdevs.substracker.domain.logic.GlassResolvedSpec
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import top.yukonga.miuix.kmp.shader.isRuntimeShaderSupported
import kotlin.math.roundToInt

/** Rendering tiers recorded in diagnostics and used for graceful degradation. */
enum class GlassQualityTier(val label: String, val allowsBackdrop: Boolean, val allowsRefraction: Boolean) {
    FULL("AGSL RuntimeShader + RenderEffect", true, true),
    BLUR_ONLY("RenderEffect 局部模糊", true, false),
    BASIC("实色 / 渐变降级", false, false),
}

data class GlassEnvironment(
    val tier: GlassQualityTier,
    val apiLevel: Int,
    val model: String,
    val gpu: String? = null,
    val reason: String? = null,
    val targetFps: Int = 60,
    val recordingCount: Int = 0,
    val reduceMotion: Boolean = false,
)

val LocalGlassEnvironment = staticCompositionLocalOf { GlassEnvironment(GlassQualityTier.BASIC, 24, "unknown", reason = "default") }
val LocalBackdropSource = staticCompositionLocalOf<GlassBackdropSource?> { null }

fun detectGlassEnvironment(context: Context, glassEnabled: Boolean, reduceMotion: Boolean): GlassEnvironment {
    val api = Build.VERSION.SDK_INT
    val model = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
    val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
    val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
    val lowRam = am?.isLowRamDevice == true
    val powerSave = power?.isPowerSaveMode == true
    val emulator = Build.FINGERPRINT.startsWith("generic") || Build.MODEL.contains("sdk_gphone", true) ||
        Build.HARDWARE.contains("ranchu") || Build.HARDWARE.contains("goldfish")
    val shaderSupported = api >= 33 && !emulator && isRuntimeShaderSupported()
    val tier = when {
        !glassEnabled -> GlassQualityTier.BASIC
        reduceMotion || lowRam || powerSave || emulator -> GlassQualityTier.BASIC
        shaderSupported -> GlassQualityTier.FULL
        api >= 31 -> GlassQualityTier.BLUR_ONLY
        else -> GlassQualityTier.BASIC
    }
    val reason = when (tier) {
        GlassQualityTier.FULL -> null
        GlassQualityTier.BLUR_ONLY -> if (emulator) "模拟器 SwiftShader：仅 RenderEffect 模糊，不启用 AGSL 折射" else "API < 33：RenderEffect 局部模糊 + 静态高光"
        GlassQualityTier.BASIC -> when {
            emulator -> "模拟器 SwiftShader：使用实色/渐变降级，不将模拟器记为原生折射通过"
            !glassEnabled -> "全局玻璃关闭"
            reduceMotion -> "减少动态效果"
            lowRam -> "低内存设备"
            powerSave -> "省电模式"
            else -> "系统版本不支持 RenderEffect"
        }
    }
    return GlassEnvironment(tier, api, model, null, reason, 60, 0, reduceMotion)
}


/** Probes the AGSL RuntimeShader pipeline independently from the UI degradation policy. */
object GlassAgsProbe {
    fun isApiEligible(apiLevel: Int = Build.VERSION.SDK_INT): Boolean = apiLevel >= 33

    fun compileLensShader(): Boolean {
        if (Build.VERSION.SDK_INT < 33) return false
        return runCatching { compileLensShader33() }.getOrDefault(false)
    }

    @RequiresApi(33)
    private fun compileLensShader33(): Boolean {
        val shader = RuntimeShader(LENS_SHADER)
        shader.setFloatUniform("lensSize", 120f, 64f)
        shader.setFloatUniform("lensOffset", 0f, 0f)
        shader.setFloatUniform("cornerRadius", 32f)
        shader.setFloatUniform("refractionHeight", 12f)
        shader.setFloatUniform("refractionAmount", 8f)
        shader.setFloatUniform("dispersion", 0.2f)
        android.graphics.RenderEffect.createRuntimeShaderEffect(shader, "content")
        return true
    }
}

@Stable
class GlassBackdropSource internal constructor(
    val layer: GraphicsLayer,
    val controller: BackdropController,
) {
    var contentOrigin: Offset by mutableStateOf(Offset.Zero)
    var samplingEpoch by mutableIntStateOf(0)
        private set

    /** Requests fresh layer recording and sampling after resize, resume, preset or drag changes. */
    fun invalidate() { samplingEpoch++ }
}

@Stable
class BackdropController {
    private val tokens = linkedSetOf<Any>()
    var active: Boolean by mutableStateOf(false)
        private set
    var recordingCount: Int by mutableIntStateOf(0)
        private set
    var released: Boolean by mutableStateOf(false)
        private set
    private var enabled: Boolean = true
    private var resumed: Boolean = true

    fun acquire(token: Any) {
        tokens.add(token); refresh()
    }
    fun release(token: Any) {
        tokens.remove(token); refresh()
    }
    fun setEnvironment(enabled: Boolean, resumed: Boolean) {
        this.enabled = enabled; this.resumed = resumed; refresh()
    }
    private fun refresh() {
        val next = tokens.isNotEmpty() && enabled && resumed && !released
        if (next && !active) recordingCount++
        active = next
    }
    fun shutdown() { tokens.clear(); active = false; released = true }
}

@Composable
fun rememberGlassBackdropSource(glassEnabled: Boolean, tier: GlassQualityTier): GlassBackdropSource {
    val lifecycleOwner = LocalLifecycleOwner.current
    var resumed by remember { mutableStateOf(lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            resumed = when (event) {
                Lifecycle.Event.ON_RESUME -> true
                Lifecycle.Event.ON_STOP, Lifecycle.Event.ON_DESTROY -> false
                else -> resumed
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    val layer = rememberGraphicsLayer()
    val controller = remember { BackdropController() }
    val source = remember(layer, controller) { GlassBackdropSource(layer, controller) }
    val configuration = LocalConfiguration.current
    val density = LocalDensity.current
    DisposableEffect(controller) { onDispose { controller.shutdown() } }
    DisposableEffect(glassEnabled, tier, resumed) {
        controller.setEnvironment(glassEnabled && tier.allowsBackdrop, resumed)
        onDispose { }
    }
    LaunchedEffect(resumed) { if (resumed) source.invalidate() }
    // Geometry/density/theme changes and returning to foreground must re-record and resample.
    LaunchedEffect(
        source, configuration.screenWidthDp, configuration.screenHeightDp, configuration.orientation,
        configuration.screenLayout, configuration.fontScale, density.density, glassEnabled, tier,
    ) { source.invalidate() }
    return source
}

@Composable
fun UseGlassBackdrop(source: GlassBackdropSource?, active: Boolean = true) {
    val token = remember { Any() }
    DisposableEffect(source, active) {
        if (source != null && active) source.controller.acquire(token)
        onDispose { source?.controller?.release(token) }
    }
}

/**
 * Records pure page content into [GlassBackdropSource.layer] before any chrome overlay draws.
 * The recording is drawn normally to screen; overlays reference the same layer but never record
 * themselves, eliminating mirroring/ghosting from self-sampling.
 */
fun Modifier.backdropCapture(source: GlassBackdropSource?): Modifier {
    if (source == null) return this
    return this
        .onGloballyPositioned { source.contentOrigin = it.positionInWindow() }
        .drawWithContent {
            if (source.controller.active) {
                source.layer.record { this@drawWithContent.drawContent() }
                drawLayer(source.layer)
            } else {
                drawContent()
            }
        }
}

@Composable
fun BackdropHost(
    source: GlassBackdropSource?,
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
    overlay: @Composable (GlassBackdropSource?) -> Unit,
) {
    Box(modifier) {
        Box(Modifier.matchParentSize().backdropCapture(source)) { content() }
        overlay(source)
    }
}

/** Hysteresis readability estimator, 350ms first settle / 1.5s steady throttle. */
@Stable
class GlassReadabilityController(initialDark: Boolean) {
    var darkForeground by mutableStateOf(initialDark)
        private set
    var lastSwitchAt: Long = 0L
        private set
    private var firstStableAt: Long? = null

    fun update(luma: Float?, nowMs: Long): Boolean {
        if (luma == null || luma.isNaN()) return darkForeground
        val canSwitch = firstStableAt == null || nowMs - lastSwitchAt >= 1500
        if (luma > 0.58f && !darkForeground && canSwitch) {
            darkForeground = true; lastSwitchAt = nowMs
        } else if (luma < 0.42f && darkForeground && canSwitch) {
            darkForeground = false; lastSwitchAt = nowMs
        }
        if (firstStableAt == null) firstStableAt = nowMs + 350
        return darkForeground
    }
    fun clear() { firstStableAt = null }
}

@Composable
fun rememberReadabilityController(initialDark: Boolean): GlassReadabilityController = remember { GlassReadabilityController(initialDark) }

// ---------------------------------------------------------------------------
// AGSL optical lens (independent implementation of rounded-rect SDF refraction,
// informed by BiliPai's public interaction design and Kyant0/AndroidLiquidGlass).
// ---------------------------------------------------------------------------
private const val LENS_SHADER = """
uniform shader content;
uniform float2 lensSize;
uniform float2 lensOffset;
uniform float cornerRadius;
uniform float refractionHeight;
uniform float refractionAmount;
uniform float dispersion;

float sdRoundRect(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + float2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

float2 gradRoundRect(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + float2(r);
    if (q.x > 0.0 || q.y > 0.0) {
        float2 g = max(q, float2(0.0));
        if (length(g) > 0.0001) return normalize(g) * sign(p);
        return float2(0.0);
    }
    float blend = smoothstep(-1.0, 1.0, q.x - q.y);
    return normalize(float2(blend, 1.0 - blend)) * sign(p);
}

half4 main(float2 coord) {
    float2 halfSize = lensSize * 0.5;
    float2 p = coord + lensOffset - halfSize;
    float r = min(cornerRadius, min(halfSize.x, halfSize.y));
    float sd = sdRoundRect(p, halfSize, r);
    if (sd >= 0.0) return content.eval(coord);
    float band = min(refractionHeight, min(halfSize.x, halfSize.y));
    if (band <= 0.01) return content.eval(coord);
    float edge = -sd;
    if (edge >= band) return content.eval(coord);
    // Edge falloff: maximum at the outer rim, smoothly reaching exactly zero at the inner
    // band boundary (edge == band), matching GlassLensMath.falloff(). This avoids a seam
    // where the refracted rim suddenly snaps back to unrefracted content.
    float t = clamp(edge / band, 0.0, 1.0);
    float profile = 1.0 - smoothstep(0.0, 1.0, t);
    float2 g = gradRoundRect(p, halfSize, r);
    if (length(g) < 0.0001) return content.eval(coord);
    float d = profile * refractionAmount;
    float2 dir = -g;
    if (dispersion > 0.01) {
        half rr = content.eval(coord + dir * (d * (1.0 + dispersion * 0.045))).r;
        half4 center = content.eval(coord + dir * d);
        half bb = content.eval(coord + dir * (d * (1.0 - dispersion * 0.045))).b;
        return half4(rr, center.g, bb, center.a);
    }
    return content.eval(coord + dir * d);
}
"""

@RequiresApi(33)
private object GlassEffect33 {
    fun lens(
        widthPx: Float, heightPx: Float, radiusPx: Float,
        refractionHeightPx: Float, refractionAmountPx: Float, dispersion: Float,
    ): android.graphics.RenderEffect {
        val shader = RuntimeShader(LENS_SHADER)
        shader.setFloatUniform("lensSize", widthPx, heightPx)
        shader.setFloatUniform("lensOffset", 0f, 0f)
        shader.setFloatUniform("cornerRadius", radiusPx)
        shader.setFloatUniform("refractionHeight", refractionHeightPx)
        shader.setFloatUniform("refractionAmount", refractionAmountPx)
        shader.setFloatUniform("dispersion", dispersion.coerceIn(0f, 1f))
        return android.graphics.RenderEffect.createRuntimeShaderEffect(shader, "content")
    }
}

@RequiresApi(31)
private object GlassEffect31 {
    fun blur(sigmaPx: Float, saturation: Float, input: android.graphics.RenderEffect? = null): android.graphics.RenderEffect {
        val blur = if (input == null) {
            android.graphics.RenderEffect.createBlurEffect(sigmaPx, sigmaPx, AndroidShader.TileMode.CLAMP)
        } else {
            android.graphics.RenderEffect.createBlurEffect(sigmaPx, sigmaPx, input, AndroidShader.TileMode.CLAMP)
        }
        if (saturation == 1f) return blur
        val cm = ColorMatrix().apply { setSaturation(saturation) }
        return android.graphics.RenderEffect.createColorFilterEffect(ColorMatrixColorFilter(cm), blur)
    }

    fun combine(base: android.graphics.RenderEffect, lens: android.graphics.RenderEffect): android.graphics.RenderEffect =
        android.graphics.RenderEffect.createChainEffect(lens, base)
}

private fun buildGlassEffect(
    tier: GlassQualityTier,
    widthPx: Float, heightPx: Float, radiusPx: Float,
    blurRadiusDp: Float, saturation: Float,
    refractionHeightDp: Float, refractionAmountDp: Float, dispersion: Float,
    density: Density,
): RenderEffect? {
    if (Build.VERSION.SDK_INT < 31 || tier == GlassQualityTier.BASIC) return null
    return try {
        val sigma = (blurRadiusDp * density.density * 0.55f).coerceIn(0f, 40f)
        val base = if (sigma > 0.05f) GlassEffect31.blur(sigma, saturation) else null
        val bandPx = with(density) { refractionHeightDp.dp.toPx() }
        val amountPx = with(density) { refractionAmountDp.dp.toPx() }
        if (Build.VERSION.SDK_INT >= 33 && tier == GlassQualityTier.FULL && bandPx > 0.5f && amountPx > 0.5f) {
            val lens = GlassEffect33.lens(widthPx, heightPx, radiusPx, bandPx, amountPx, dispersion)
            (if (base != null) GlassEffect31.combine(base, lens) else lens).asComposeRenderEffect()
        } else if (base != null) base.asComposeRenderEffect() else null
    } catch (t: Throwable) {
        android.util.Log.e("GlassEffect", "buildGlassEffect failed API=${android.os.Build.VERSION.SDK_INT} tier=$tier: ${t.message}", t)
        null
    }
}

@Composable
fun GlassSurface(
    source: GlassBackdropSource?,
    tier: GlassQualityTier,
    shape: Shape,
    widthPx: Float,
    heightPx: Float,
    radiusPx: Float,
    spec: GlassResolvedSpec,
    modifier: Modifier = Modifier,
    bleed: Boolean = false,
    tintColor: Color? = null,
    content: @Composable BoxScope.() -> Unit = {},
) {
    val density = LocalDensity.current
    val useOptical = source != null && source.controller.active && tier.allowsBackdrop && spec.useBackdropFilter && !spec.forceSolid
    val samplingEpoch = source?.samplingEpoch ?: 0
    val effect = remember(useOptical, samplingEpoch, density.density, tier, widthPx, heightPx, radiusPx, spec.blurRadiusDp, spec.vibrancy, spec.refractionHeightDp, spec.refractionAmountDp, spec.chromaticAberration) {
        if (!useOptical) null else buildGlassEffect(
            tier, widthPx, heightPx, radiusPx, spec.blurRadiusDp, spec.vibrancy,
            spec.refractionHeightDp, spec.refractionAmountDp, spec.chromaticAberration, density,
        )
    }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val opticalActive = effect != null && source != null
    Box(modifier) {
        if (opticalActive) {
            Box(
                Modifier.matchParentSize()
                    .onGloballyPositioned { origin = it.positionInWindow() }
                    .graphicsLayer {
                        renderEffect = effect
                        clip = true
                        this.shape = shape
                        compositingStrategy = CompositingStrategy.Offscreen
                    }
                    .drawBehind {
                        // Subscribe draw invalidation to resampling epoch and re-align origins.
                        val epoch = source.samplingEpoch
                        val dx = (origin.x - source.contentOrigin.x).roundToInt().toFloat()
                        val dy = (origin.y - source.contentOrigin.y).roundToInt().toFloat()
                        translate(-dx, -dy) { drawLayer(source.layer) }
                    }
            )
        }
        Box(
            Modifier.matchParentSize().clip(shape)
                .background(
                    if (opticalActive) (tintColor ?: Color.White).copy(alpha = spec.tintAlpha)
                    else tintColor?.copy(alpha = 0.24f)
                        ?: fallbackGlassColor(dev.sqdevs.substracker.design.theme.AppTheme.isDark, spec.tintAlpha, dev.sqdevs.substracker.design.theme.AppTheme.colors.cardSurface)
                )
                .then(Modifier.glassRim(shape, spec.highlightAlpha))
        )
        Box(Modifier.matchParentSize(), content = content)
    }
}

/** Clear outer rim highlight; never a hard top/bottom divider line. */
fun Modifier.glassRim(shape: Shape, highlightAlpha: Float, strokeWidthDp: Float = 0.75f): Modifier = drawWithContent {
    drawContent()
    if (highlightAlpha <= 0f) return@drawWithContent
    val outline = shape.createOutline(size, layoutDirection, this)
    val path = Path().apply { addOutline(outline) }
    val brush = Brush.linearGradient(
        0f to Color.White.copy(alpha = (highlightAlpha * 0.72f).coerceIn(0f, 0.9f)),
        0.45f to Color.White.copy(alpha = (highlightAlpha * 0.10f).coerceIn(0f, 0.3f)),
        1f to Color.White.copy(alpha = (highlightAlpha * 0.46f).coerceIn(0f, 0.7f)),
        start = Offset(0f, 0f), end = Offset(size.width, size.height),
    )
    // Note: drawContent already painted children; draw only the thin rim path.
    drawPath(path, brush, style = Stroke(width = strokeWidthDp.dp.toPx()))
}

fun fallbackGlassColor(isDark: Boolean, tintAlpha: Float, background: Color): Color =
    background.copy(alpha = if (isDark) tintAlpha.coerceAtLeast(0.86f) else tintAlpha.coerceAtLeast(0.92f))

/** Blur-only RenderEffect for progressive feathering (API 31+, returns null on older devices). */
fun buildBlurEffectFor(blurRadiusDp: Float, density: Density, tier: GlassQualityTier): RenderEffect? {
    if (Build.VERSION.SDK_INT < 31 || tier == GlassQualityTier.BASIC || blurRadiusDp <= 0.05f) return null
    return try {
        val sigma = (blurRadiusDp * density.density * 0.55f).coerceIn(0f, 40f)
        if (sigma <= 0.05f) null else GlassEffect31.blur(sigma, 1f).asComposeRenderEffect()
    } catch (_: Throwable) { null }
}
