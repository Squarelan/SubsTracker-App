// Clean-room Apache 2.0 implementation of liquid glass optical primitives for SubsTracker.
// Conceptually inspired by compose-miuix-ui/miuix and Kyant0/AndroidLiquidGlass (both Apache 2.0).

package dev.sqdevs.substracker.design.glass

import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.CornerBasedShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.addOutline
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import top.yukonga.miuix.kmp.blur.Backdrop
import top.yukonga.miuix.kmp.blur.BackdropEffectScope
import top.yukonga.miuix.kmp.blur.LayerBackdrop
import top.yukonga.miuix.kmp.blur.colorControls
import top.yukonga.miuix.kmp.blur.highlight.BloomStroke
import top.yukonga.miuix.kmp.blur.highlight.Highlight
import top.yukonga.miuix.kmp.blur.highlight.LightPosition
import top.yukonga.miuix.kmp.blur.highlight.LightSource
import top.yukonga.miuix.kmp.blur.runtimeShaderEffect
import top.yukonga.miuix.kmp.blur.sensor.rememberDeviceTilt
import top.yukonga.miuix.kmp.shader.isRuntimeShaderSupported
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

/** Provides the active [LayerBackdrop] recorded by the sibling content tree (API 33+). */
val LocalMiuixBackdrop = staticCompositionLocalOf<LayerBackdrop?> { null }

/** Returns true only when running on Android 13+ (API 33+) with AGSL RuntimeShader support. */
fun isMiuixLiquidGlassRuntimeAvailable(): Boolean =
    Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && isRuntimeShaderSupported()

/** Clean-room AGSL shaders for rounded-SDF refraction, 7-tap chromatic dispersion, and fingertip glow. */
object LiquidGlassShaders {
    const val ROUNDED_RECT_LENS_AGSL = """
        uniform shader content;
        uniform float2 size;
        uniform float2 offset;
        uniform float4 cornerRadii;
        uniform float refractionHeight;
        uniform float refractionAmount;
        uniform float depthEffect;
        uniform float dispersion;

        float cornerRadiusForPoint(float2 centered, float4 r) {
            if (centered.x < 0.0) {
                return (centered.y < 0.0) ? r.x : r.w;
            }
            return (centered.y < 0.0) ? r.y : r.z;
        }

        float sdRoundedBox(float2 p, float2 halfExtents, float radius) {
            float2 q = abs(p) - halfExtents + radius;
            return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
        }

        float2 boxNormal(float2 p, float2 halfExtents, float radius) {
            float e = 1.0;
            float dx = sdRoundedBox(p + float2(e, 0.0), halfExtents, radius)
                     - sdRoundedBox(p - float2(e, 0.0), halfExtents, radius);
            float dy = sdRoundedBox(p + float2(0.0, e), halfExtents, radius)
                     - sdRoundedBox(p - float2(0.0, e), halfExtents, radius);
            float2 g = float2(dx, dy);
            float m = max(length(g), 0.0001);
            return g / m;
        }

        half4 spectralSample(float2 uv, float2 shift, float dispAmount) {
            if (dispAmount <= 0.001) {
                return content.eval(uv + shift);
            }
            // 7-tap normalized RGB wavelength weights along the refracted ray.
            float3 w0 = float3(1.00, 0.02, 0.00);
            float3 w1 = float3(0.75, 0.35, 0.00);
            float3 w2 = float3(0.28, 0.80, 0.05);
            float3 w3 = float3(0.04, 0.96, 0.25);
            float3 w4 = float3(0.00, 0.65, 0.72);
            float3 w5 = float3(0.02, 0.22, 0.96);
            float3 w6 = float3(0.18, 0.00, 1.00);
            float spread = dispAmount * 0.26;
            float3 accum = float3(0.0);
            float3 norm = w0 + w1 + w2 + w3 + w4 + w5 + w6;
            half a = 0.0;

            half4 s0 = content.eval(uv + shift * (1.0 - spread * 1.000));
            half4 s1 = content.eval(uv + shift * (1.0 - spread * 0.667));
            half4 s2 = content.eval(uv + shift * (1.0 - spread * 0.333));
            half4 s3 = content.eval(uv + shift);
            half4 s4 = content.eval(uv + shift * (1.0 + spread * 0.333));
            half4 s5 = content.eval(uv + shift * (1.0 + spread * 0.667));
            half4 s6 = content.eval(uv + shift * (1.0 + spread * 1.000));

            accum += float3(s0.rgb) * w0 + float3(s1.rgb) * w1 + float3(s2.rgb) * w2
                   + float3(s3.rgb) * w3 + float3(s4.rgb) * w4 + float3(s5.rgb) * w5
                   + float3(s6.rgb) * w6;
            a = (s0.a + s1.a + s2.a + s3.a + s4.a + s5.a + s6.a) / 7.0;
            return half4(half3(accum / max(norm, float3(0.001))), a);
        }

        half4 main(float2 coord) {
            float2 halfSize = size * 0.5;
            float2 centeredCoord = coord - offset - halfSize;
            float radius = min(cornerRadiusForPoint(centeredCoord, cornerRadii), min(halfSize.x, halfSize.y));
            float sd = sdRoundedBox(centeredCoord, halfSize, radius);
            if (sd > 0.0 || refractionHeight <= 0.5 || refractionAmount <= 0.5) {
                return content.eval(coord);
            }
            float edgeDepth = clamp(-sd / max(refractionHeight, 1.0), 0.0, 1.0);
            float profile = 1.0 - sqrt(max(1.0 - (1.0 - edgeDepth) * (1.0 - edgeDepth), 0.0));
            float2 n = boxNormal(centeredCoord, halfSize, radius);
            float2 shift = -n * (refractionAmount * profile);
            if (depthEffect > 0.5) {
                float2 radial = centeredCoord / max(halfSize, float2(1.0));
                float r2 = clamp(dot(radial, radial), 0.0, 1.0);
                shift -= radial * (refractionAmount * 0.16 * (1.0 - r2));
            }
            return spectralSample(coord, shift, dispersion);
        }
    """

    const val FINGERTIP_GLOW_AGSL = """
        uniform float2 resolution;
        uniform float2 touch;
        uniform float radius;
        uniform float intensity;

        half4 main(float2 coord) {
            float d = length(coord - touch);
            float t = clamp(d / max(radius, 1.0), 0.0, 1.0);
            float glow = (0.5 + 0.5 * cos(t * 3.14159265)) * intensity;
            return half4(half3(glow), half(glow));
        }
    """

    /** Compiles both AGSL shaders against the platform compiler on API 33+. */
    @RequiresApi(Build.VERSION_CODES.TIRAMISU)
    fun compileLiquidShadersForTest(): Boolean = runCatching {
        android.graphics.RuntimeShader(ROUNDED_RECT_LENS_AGSL)
        android.graphics.RuntimeShader(FINGERTIP_GLOW_AGSL)
        true
    }.getOrDefault(false)
}

/** Boosts backdrop saturation for vibrant liquid-glass tint transmission. */
fun BackdropEffectScope.liquidVibrancy(saturation: Float = 1.5f) {
    if (!isRuntimeShaderSupported()) return
    colorControls(saturation = saturation.coerceIn(0.8f, 2.0f))
}

/**
 * Applies rounded-rect SDF refraction and optional 7-tap chromatic dispersion.
 * All pixel-space uniforms are divided by [BackdropEffectScope.downscaleFactor] so geometry
 * aligns correctly when chained after `blur(...)`.
 */
fun BackdropEffectScope.liquidLens(
    refractionHeightPx: Float,
    refractionAmountPx: Float,
    depthEffect: Boolean = false,
    dispersion: Float = 0f,
) {
    if (!isRuntimeShaderSupported()) return
    if (refractionHeightPx <= 0.5f || refractionAmountPx <= 0.5f) return
    val w = size.width
    val h = size.height
    if (w <= 1f || h <= 1f) return

    val maxR = min(w, h) * 0.5f
    val (tl, tr, br, bl) = resolveCornerRadii(shape, size, this, layoutDirection, maxR)
    val neededPadding = refractionAmountPx
    if (neededPadding > padding) padding = neededPadding

    val sf = downscaleFactor.toFloat().coerceAtLeast(1f)
    val key = if (dispersion > 0.001f) "SubsLiquidLensDisp" else "SubsLiquidLens"
    runtimeShaderEffect(
        key = key,
        shaderString = LiquidGlassShaders.ROUNDED_RECT_LENS_AGSL,
        uniformShaderName = "content",
    ) {
        setFloatUniform("size", w / sf, h / sf)
        setFloatUniform("offset", padding / sf, padding / sf)
        setFloatUniform("cornerRadii", tl / sf, tr / sf, br / sf, bl / sf)
        setFloatUniform("refractionHeight", refractionHeightPx / sf)
        setFloatUniform("refractionAmount", refractionAmountPx / sf)
        setFloatUniform("depthEffect", if (depthEffect) 1f else 0f)
        setFloatUniform("dispersion", dispersion.coerceIn(0f, 1f))
    }
}

private data class CornerRadiiPx(val tl: Float, val tr: Float, val br: Float, val bl: Float)

private fun resolveCornerRadii(
    shape: Shape,
    size: Size,
    density: Density,
    layoutDirection: LayoutDirection,
    maxR: Float,
): CornerRadiiPx = when (shape) {
    CircleShape -> CornerRadiiPx(maxR, maxR, maxR, maxR)
    is CornerBasedShape -> {
        val ts = shape.topStart.toPx(size, density).coerceIn(0f, maxR)
        val te = shape.topEnd.toPx(size, density).coerceIn(0f, maxR)
        val be = shape.bottomEnd.toPx(size, density).coerceIn(0f, maxR)
        val bs = shape.bottomStart.toPx(size, density).coerceIn(0f, maxR)
        if (layoutDirection == LayoutDirection.Rtl) {
            CornerRadiiPx(tl = te, tr = ts, br = bs, bl = be)
        } else {
            CornerRadiiPx(tl = ts, tr = te, br = be, bl = bs)
        }
    }
    else -> {
        val outline = shape.createOutline(size, layoutDirection, density)
        if (outline is Outline.Rounded) {
            val rr = outline.roundRect
            CornerRadiiPx(
                tl = rr.topLeftCornerRadius.safeMax().coerceIn(0f, maxR),
                tr = rr.topRightCornerRadius.safeMax().coerceIn(0f, maxR),
                br = rr.bottomRightCornerRadius.safeMax().coerceIn(0f, maxR),
                bl = rr.bottomLeftCornerRadius.safeMax().coerceIn(0f, maxR),
            )
        } else CornerRadiiPx(0f, 0f, 0f, 0f)
    }
}

private fun CornerRadius.safeMax(): Float = maxOf(x, y)

/** Composites multiple backdrops in order (page backdrop first, magnified active tab layer on top). */
class CombinedLayerBackdrop(
    private vararg val layers: Backdrop,
) : Backdrop {
    override val isCoordinatesDependent: Boolean = layers.any { it.isCoordinatesDependent }

    override fun DrawScope.drawBackdrop(
        density: Density,
        coordinates: LayoutCoordinates?,
        layerBlock: (GraphicsLayerScope.() -> Unit)?,
        downscaleFactor: Int,
    ) {
        for (layer in layers) {
            with(layer) {
                drawBackdrop(density, coordinates, layerBlock, downscaleFactor)
            }
        }
    }
}

/** Draws soft inward shadow strokes clipped to [shape] without extra offscreen allocation at rest. */
fun Modifier.liquidInnerShadow(
    shape: Shape,
    radius: Dp,
    alpha: Float,
    color: Color = Color.Black,
): Modifier {
    if (alpha <= 0.005f || radius <= 0.dp) return this
    return this.drawWithContent {
        drawContent()
        val rPx = radius.toPx()
        if (rPx <= 0.5f) return@drawWithContent
        val outline = shape.createOutline(size, layoutDirection, this)
        val clip = Path().apply { addOutline(outline) }
        clipPath(clip) {
            val steps = 4
            for (i in 1..steps) {
                val frac = i.toFloat() / steps
                val strokeW = rPx * 2f * frac
                val stepAlpha = alpha * (1f - frac * 0.65f) / steps * 1.8f
                drawPath(
                    path = clip,
                    color = color.copy(alpha = stepAlpha.coerceIn(0f, 0.35f)),
                    style = Stroke(width = strokeW),
                )
            }
        }
    }
}

/** Returns a quantized gravity light direction in radians; read `.value` inside draw lambdas only. */
@Composable
fun rememberQuantizedGravityAngle(
    enabled: Boolean,
    stepDegrees: Float = 3f,
    fallbackDeg: Float = -45f,
): State<Float> {
    if (!enabled) {
        val rad = (fallbackDeg * PI / 180.0).toFloat()
        return remember(rad) { mutableFloatStateOf(rad) }
    }
    val tiltState = rememberDeviceTilt(smoothing = 0.15f)
    return remember(tiltState, stepDegrees, fallbackDeg) {
        derivedStateOf {
            val t = tiltState.value
            val deg = quantizeAngleDegrees(t.gravityX, t.gravityY, stepDegrees, fallbackDeg)
            (deg * PI / 180.0).toFloat()
        }
    }
}

/** Builds a specular dual-peak rim highlight aligned to [angleRad] for `miuix-blur`. */
fun buildLiquidSpecularHighlight(
    angleRad: Float,
    width: Dp,
    alpha: Float,
    dark: Boolean,
): Highlight {
    val lx = 0.5f + 0.55f * cos(angleRad)
    val ly = 0.7f + 0.55f * sin(angleRad)
    return Highlight(
        width = width,
        alpha = alpha.coerceIn(0f, 1f),
        style = BloomStroke(
            color = Color.White.copy(alpha = if (dark) 0.10f else 0.18f),
            innerBlurRadius = 2.2.dp,
            primaryLight = LightSource(
                position = LightPosition(lx, ly, -0.12f),
                color = Color.White,
                intensity = 1f,
            ),
            secondaryLight = LightSource(
                position = LightPosition(0.5f, 0.7f, 0f),
                color = Color.White,
                intensity = 0f,
            ),
            dualPeak = true,
        ),
    )
}

/** Simple helper creating a soft radial fingertip glow brush at [touch] inside draw scope. */
fun DrawScope.drawFingertipGlow(
    touch: Offset,
    radiusPx: Float,
    intensity: Float,
) {
    if (intensity <= 0.005f || radiusPx <= 1f) return
    drawCircle(
        brush = androidx.compose.ui.graphics.Brush.radialGradient(
            colors = listOf(
                Color.White.copy(alpha = (0.34f * intensity).coerceIn(0f, 0.4f)),
                Color.White.copy(alpha = (0.12f * intensity).coerceIn(0f, 0.2f)),
                Color.Transparent,
            ),
            center = touch,
            radius = radiusPx,
        ),
        radius = radiusPx,
        center = touch,
    )
}
