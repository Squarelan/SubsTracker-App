package dev.sqdevs.substracker.design.glass

import android.app.ActivityManager
import android.content.Context
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.RuntimeShader
import android.graphics.Shader as AndroidShader
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.graphics.Bitmap
import android.graphics.Rect
import android.view.PixelCopy
import android.view.View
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
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberUpdatedState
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
import androidx.compose.ui.graphics.asAndroidBitmap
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
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import dev.sqdevs.substracker.domain.logic.GlassResolvedSpec
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume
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
/** Persistent root chrome support: one dock host and one content backdrop source across routes. */
val LocalNavigationPreferences = staticCompositionLocalOf { NavigationPreferences.DEFAULT }
val LocalAppChromeHost = staticCompositionLocalOf { false }
val LocalChromeBackdropSource = staticCompositionLocalOf<GlassBackdropSource?> { null }
val LocalDockCollapse = androidx.compose.runtime.compositionLocalOf { mutableFloatStateOf(0f) }
/** True when glass foreground should be dark over a bright sampled backdrop (null/fallback = theme). */
val LocalGlassForegroundDark = androidx.compose.runtime.compositionLocalOf { false }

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
    var samplingValidSamples by mutableIntStateOf(0)
    var lastSampleDurationMs by mutableLongStateOf(0L)
    var lastSampleError by mutableStateOf<String?>(null)
    var lastSampleLuma by mutableStateOf<Float?>(null)
    var lastSampleAt by mutableLongStateOf(0L)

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

/** Pure low-frequency luminance sampling math (no per-frame full-screen readback). */
object ReadabilityMath {
    /** 5x5 low-frequency grid over the un-contaminated content layer, skipping the outer 4% border. */
    fun grid(width: Int, height: Int, columns: Int = 5, rows: Int = 5): List<Pair<Int, Int>> {
        if (width <= 0 || height <= 0) return emptyList()
        val xPad = (width * 0.04f).toInt()
        val yPad = (height * 0.04f).toInt()
        val x0 = xPad.coerceAtMost(width - 1); val x1 = (width - 1 - xPad).coerceAtLeast(x0)
        val y0 = yPad.coerceAtMost(height - 1); val y1 = (height - 1 - yPad).coerceAtLeast(y0)
        val cols = columns.coerceAtLeast(1); val rws = rows.coerceAtLeast(1)
        val points = ArrayList<Pair<Int, Int>>(cols * rws)
        for (r in 0 until rws) for (c in 0 until cols) {
            val x = if (cols == 1) (x0 + x1) / 2 else x0 + ((x1 - x0) * c) / (cols - 1)
            val y = if (rws == 1) (y0 + y1) / 2 else y0 + ((y1 - y0) * r) / (rws - 1)
            points += x to y
        }
        return points
    }

    /** Perceived brightness in [0,1] from sRGB components in [0,1]. */
    fun perceivedLuma(r: Float, g: Float, b: Float): Float = 0.2126f * r + 0.7152f * g + 0.0722f * b

    /** Robust low-frequency mean: trims the brightest and darkest 20% so a single card cannot flip it. */
    fun trimmedMean(samples: List<Float>): Float? {
        if (samples.isEmpty()) return null
        val sorted = samples.sorted()
        val trim = (sorted.size * 0.2f).toInt().coerceAtMost((sorted.size - 1) / 2)
        val slice = sorted.subList(trim, sorted.size - trim)
        if (slice.isEmpty()) return null
        return slice.average().toFloat()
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
    private var settling = true
    val isSettling: Boolean get() = settling

    fun update(luma: Float?, nowMs: Long): Boolean {
        if (luma == null || luma.isNaN()) return darkForeground
        val stableAt = firstStableAt
        if (stableAt == null) {
            // First observation starts a 350ms stability window; never switch on a single sample.
            firstStableAt = nowMs + 350
            settling = true
            return darkForeground
        }
        if (nowMs < stableAt) return darkForeground
        settling = false
        val canSwitch = lastSwitchAt == 0L || nowMs - lastSwitchAt >= 1500
        if (luma > 0.58f && !darkForeground && canSwitch) {
            darkForeground = true; lastSwitchAt = nowMs
        } else if (luma < 0.42f && darkForeground && canSwitch) {
            darkForeground = false; lastSwitchAt = nowMs
        }
        return darkForeground
    }
    fun clear() { firstStableAt = null; settling = true }
}

@Composable
fun rememberReadabilityController(initialDark: Boolean): GlassReadabilityController = remember { GlassReadabilityController(initialDark) }

private fun windowOf(view: View): android.view.Window? {
    var c = view.context
    while (c is android.content.ContextWrapper) {
        if (c is android.app.Activity) return c.window
        c = c.baseContext
    }
    return null
}

data class LumaSampleResult(
    val luma: Float?,
    val validSamples: Int,
    val durationMs: Long,
    val error: String?,
)

/** Local low-frequency luma sampling via PixelCopy of a small strip (never full-screen readback). */
object ReadabilitySampler {
    suspend fun sampleWindowRegion(
        view: View, sourceRect: Rect, columns: Int = 8, rows: Int = 4,
    ): LumaSampleResult {
        val started = SystemClock.uptimeMillis()
        if (Build.VERSION.SDK_INT < 26) return LumaSampleResult(null, 0, 0L, "PixelCopy requires API 26")
        val window = windowOf(view)
        if (!view.isAttachedToWindow || window == null) {
            return LumaSampleResult(null, 0, 0L, "window not attached")
        }
        val rect = Rect(sourceRect)
        if (rect.width() <= 0 || rect.height() <= 0) return LumaSampleResult(null, 0, 0L, "empty sample rect")
        val cols = columns.coerceIn(1, 32)
        val rws = rows.coerceIn(1, 16)
        val dest = try {
            Bitmap.createBitmap(cols, rws, Bitmap.Config.ARGB_8888)
        } catch (t: Throwable) {
            return LumaSampleResult(null, 0, SystemClock.uptimeMillis() - started, t.message ?: "bitmap create failed")
        }
        return suspendCancellableCoroutine { cont ->
            try {
                PixelCopy.request(window, rect, dest, { copyResult ->
                    val duration = SystemClock.uptimeMillis() - started
                    if (copyResult != PixelCopy.SUCCESS) {
                        if (cont.isActive) cont.resume(LumaSampleResult(null, 0, duration, "PixelCopy code $copyResult"))
                        return@request
                    }
                    val values = ArrayList<Float>(cols * rws)
                    for (y in 0 until dest.height) for (x in 0 until dest.width) {
                        runCatching {
                            val p = dest.getPixel(x, y)
                            values += ReadabilityMath.perceivedLuma(
                                android.graphics.Color.red(p) / 255f,
                                android.graphics.Color.green(p) / 255f,
                                android.graphics.Color.blue(p) / 255f,
                            )
                        }.onFailure { err ->
                            if (cont.isActive) cont.resume(LumaSampleResult(null, values.size, duration, "getPixel: ${err.message}"))
                            return@request
                        }
                    }
                    val luma = ReadabilityMath.trimmedMean(values)
                    if (cont.isActive) cont.resume(LumaSampleResult(luma, values.size, duration, if (luma == null) "no valid samples" else null))
                }, Handler(Looper.getMainLooper()))
            } catch (t: Throwable) {
                if (cont.isActive) cont.resume(LumaSampleResult(null, 0, SystemClock.uptimeMillis() - started, t.message ?: t.javaClass.simpleName))
            }
        }
    }
}

/**
 * Samples a small strip just above the dock (local small region, low frequency) with 350ms
 * settle / 1.5s steady hysteresis. Failures keep the theme fallback and are recorded on the
 * backdrop source for diagnostics; weak/BASIC tiers never call PixelCopy.
 */
@Composable
fun rememberReadabilityDark(
    source: GlassBackdropSource?,
    fallbackDark: Boolean,
    sampleRectProvider: (() -> Rect?)? = null,
): Boolean {
    val controller = remember(source) { GlassReadabilityController(fallbackDark) }
    var dark by remember(source) { mutableStateOf(fallbackDark) }
    val view = LocalView.current
    val density = LocalDensity.current
    val latestProvider by rememberUpdatedState(sampleRectProvider)
    LaunchedEffect(source, fallbackDark) {
        controller.clear(); dark = fallbackDark
    }
    val epoch = source?.samplingEpoch ?: 0
    LaunchedEffect(source, epoch) {
        val s = source ?: return@LaunchedEffect
        controller.clear()
        while (isActive) {
            if (!s.controller.active) {
                delay(500)
                continue
            }
            val now = SystemClock.uptimeMillis()
            val dockRect = latestProvider?.invoke()
            val stripH = with(density) { 24.dp.toPx().toInt() }.coerceAtLeast(4)
            val rect: Rect? = if (dockRect != null && dockRect.width() > 0 && dockRect.top > 0) {
                val top = (dockRect.top - stripH).coerceAtLeast(0)
                Rect(dockRect.left.coerceAtLeast(0), top, dockRect.right.coerceAtLeast(1), dockRect.top.coerceAtLeast(top + 1))
            } else if (view.width > 0 && view.height > 0) {
                val top = (view.height * 0.62f).toInt().coerceIn(0, view.height - 1)
                Rect((view.width * 0.1f).toInt(), top, (view.width * 0.9f).toInt(), (top + stripH * 2).coerceAtMost(view.height))
            } else null
            if (rect == null) {
                s.lastSampleError = "no sample rect"
                s.lastSampleDurationMs = 0L
                s.lastSampleAt = now
                delay(1000)
                continue
            }
            val result = ReadabilitySampler.sampleWindowRegion(view, rect)
            s.samplingValidSamples = result.validSamples
            s.lastSampleDurationMs = result.durationMs
            s.lastSampleError = result.error
            s.lastSampleLuma = result.luma
            s.lastSampleAt = SystemClock.uptimeMillis()
            if (result.luma != null) dark = controller.update(result.luma, now)
            delay(if (controller.isSettling) 400 else 1500)
        }
    }
    return if (source != null && source.controller.active) dark else fallbackDark
}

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
                    if (opticalActive) (tintColor ?: if (dev.sqdevs.substracker.design.theme.AppTheme.isDark) Color.Black else Color.White).copy(alpha = spec.tintAlpha)
                    else tintColor?.copy(alpha = 0.24f)
                        ?: fallbackGlassColor(dev.sqdevs.substracker.design.theme.AppTheme.isDark, spec.tintAlpha, dev.sqdevs.substracker.design.theme.AppTheme.colors.cardSurface)
                )
                .then(Modifier.glassRim(shape, spec.highlightAlpha, innerShadowAlpha = spec.innerShadowAlpha))
        )
        // Readability scrim is part of the glass material (keeps labels legible over bright cards).
        if (spec.readabilityScrimAlpha > 0.001f) {
            Box(
                Modifier.matchParentSize().clip(shape).background(
                    (if (dev.sqdevs.substracker.design.theme.AppTheme.isDark) Color.Black else Color.White)
                        .copy(alpha = spec.readabilityScrimAlpha)
                )
            )
        }
        Box(Modifier.matchParentSize(), content = content)
    }
}

/** Clear outer rim highlight; never a hard top/bottom divider line. */
fun Modifier.glassRim(shape: Shape, highlightAlpha: Float, strokeWidthDp: Float = 0.75f, innerShadowAlpha: Float = 0f): Modifier = drawWithContent {
    drawContent()
    if (highlightAlpha <= 0f && innerShadowAlpha <= 0f) return@drawWithContent
    val outline = shape.createOutline(size, layoutDirection, this)
    val path = Path().apply { addOutline(outline) }
    val strokePx = strokeWidthDp.dp.toPx()
    if (innerShadowAlpha > 0.001f) {
        drawPath(path, Color.Black.copy(alpha = innerShadowAlpha.coerceIn(0f, 0.4f)), style = Stroke(width = strokePx * 2.2f))
    }
    if (highlightAlpha > 0f) {
        val brush = Brush.linearGradient(
            0f to Color.White.copy(alpha = (highlightAlpha * 0.72f).coerceIn(0f, 0.9f)),
            0.45f to Color.White.copy(alpha = (highlightAlpha * 0.10f).coerceIn(0f, 0.3f)),
            1f to Color.White.copy(alpha = (highlightAlpha * 0.46f).coerceIn(0f, 0.7f)),
            start = Offset(0f, 0f), end = Offset(size.width, size.height),
        )
        drawPath(path, brush, style = Stroke(width = strokePx))
    }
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
