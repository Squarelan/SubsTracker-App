// Clean-room Apache 2.0 pure math & preference mapping for SubsTracker's liquid glass bottom bar.
// Kept free of `miuix-blur` (JVM 21 bytecode) imports so JVM 17 unit tests execute without class-init issues.

package dev.sqdevs.substracker.design.glass

import androidx.compose.runtime.Immutable
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Pure angle quantization helper (unit-tested on JVM) to prevent 50Hz sensor churn. */
fun quantizeAngleDegrees(
    gx: Float,
    gy: Float,
    stepDegrees: Float = 3f,
    fallbackDeg: Float = -45f,
): Float {
    if (!gx.isFinite() || !gy.isFinite()) return fallbackDeg
    val mag = hypot(gx.toDouble(), gy.toDouble()).toFloat()
    if (mag < 0.15f) return fallbackDeg
    val rawDeg = (atan2(gy.toDouble(), gx.toDouble()) * (180.0 / PI)).toFloat()
    val safeStep = stepDegrees.coerceAtLeast(0.5f)
    return (rawDeg / safeStep).roundToInt() * safeStep
}

/** Pure rubber-band overscroll helper in dp, symmetrically clamped to [-maxDp, +maxDp]. */
fun rubberBandDisplacement(positionSlots: Float, maxSlot: Float, maxDp: Float): Float {
    if (maxDp <= 0f) return 0f
    val overscroll = when {
        positionSlots < 0f -> positionSlots
        positionSlots > maxSlot -> positionSlots - maxSlot
        else -> return 0f
    }
    val sign = if (overscroll < 0f) -1f else 1f
    val mag = abs(overscroll)
    return sign * (sqrt(mag) * maxDp).coerceAtMost(maxDp)
}

/** Optical parameters mapped cleanly from [NavigationPreferences] and [dev.sqdevs.substracker.domain.model.GlassMaterialTuning]. */
@Immutable
data class LiquidGlassDockParams(
    val blurDp: Float,
    val baseRefractionDp: Float,
    val baseTintAlpha: Float,
    val baseHighlightAlpha: Float,
    val pillRefractionDp: Float,
    val pillDispersion: Float,
    val pillHighlightAlpha: Float,
    val pillRestingTintAlpha: Float,
    val vibrancySaturation: Float,
    val rubberBandDp: Float,
    val pressInflateDp: Float,
    val pressedPillScale: Float,
    val activeTabMagnifyScale: Float,
)

/** Maps all user-configurable bottom-bar & glass-tuning preferences to liquid-glass parameters. */
fun resolveLiquidGlassDockParams(
    prefs: NavigationPreferences,
    dark: Boolean,
): LiquidGlassDockParams {
    val resolvedBase = GlassSpecResolver.resolve(
        role = GlassSurfaceRole.DOCK_BASE,
        isDark = dark,
        prefs = prefs,
        globalGlassEnabled = prefs.preset != GlassPreset.SOLID,
        disableAnimations = false,
    )
    val m = prefs.material
    val indicatorFactor = m.indicatorStrength.coerceIn(0.2f, 1.3f)
    val blurDp = when (prefs.preset) {
        GlassPreset.SOLID -> 0f
        GlassPreset.CLEAR -> (resolvedBase.blurRadiusDp * 0.45f).coerceIn(0f, 6f)
        GlassPreset.FROSTED -> (resolvedBase.blurRadiusDp * 0.65f).coerceIn(2f, 12f)
        GlassPreset.CUSTOM -> (m.blur * 0.45f).coerceIn(0f, 12f)
    }
    val baseRefractionDp = when (prefs.preset) {
        GlassPreset.SOLID -> 0f
        GlassPreset.FROSTED -> (resolvedBase.refractionHeightDp * 0.85f).coerceIn(0f, 18f)
        else -> resolvedBase.refractionHeightDp.coerceIn(0f, 22f)
    }
    val rawAlpha = if (dark) m.alphaDark else m.alphaLight
    val presetTintFloor = when (prefs.preset) {
        GlassPreset.CLEAR -> if (dark) 0.22f else 0.18f
        GlassPreset.FROSTED -> if (dark) 0.46f else 0.50f
        GlassPreset.SOLID -> if (dark) 0.94f else 0.96f
        GlassPreset.CUSTOM -> rawAlpha
    }
    val baseTintAlpha = if (prefs.preset == GlassPreset.SOLID) {
        presetTintFloor
    } else {
        (presetTintFloor * (0.72f + m.readability * 0.42f)).coerceIn(0.18f, 0.75f)
    }
    val vibrancy = when (prefs.preset) {
        GlassPreset.CLEAR -> 1.60f
        GlassPreset.FROSTED -> 1.25f
        GlassPreset.SOLID -> 1.0f
        GlassPreset.CUSTOM -> 1.50f
    }
    val pillScale = when (prefs.motion) {
        DockMotion.STATIC -> 1f
        DockMotion.STANDARD -> 1.32f
        DockMotion.BOUNCY -> 1.39f
    }
    val tabMagnify = when (prefs.motion) {
        DockMotion.STATIC -> 1f
        DockMotion.STANDARD -> 1.16f
        DockMotion.BOUNCY -> 1.20f
    }
    return LiquidGlassDockParams(
        blurDp = blurDp,
        baseRefractionDp = baseRefractionDp,
        baseTintAlpha = baseTintAlpha,
        baseHighlightAlpha = if (prefs.preset == GlassPreset.SOLID) 0f else m.highlight.coerceIn(0f, 1f),
        pillRefractionDp = if (prefs.preset == GlassPreset.SOLID) 0f else (10f * indicatorFactor).coerceIn(0f, 14f),
        pillDispersion = if (prefs.preset == GlassPreset.SOLID) 0f else m.dispersion.coerceIn(0f, 1f),
        pillHighlightAlpha = if (prefs.preset == GlassPreset.SOLID) 0f else (0.8f * m.highlight).coerceIn(0f, 1f),
        pillRestingTintAlpha = ((if (dark) 0.16f else 0.11f) * indicatorFactor).coerceIn(0.06f, 0.28f),
        vibrancySaturation = vibrancy,
        rubberBandDp = if (prefs.floating) 4f else 0f,
        pressInflateDp = if (prefs.floating && prefs.motion != DockMotion.STATIC) 14f else 0f,
        pressedPillScale = pillScale,
        activeTabMagnifyScale = tabMagnify,
    )
}
