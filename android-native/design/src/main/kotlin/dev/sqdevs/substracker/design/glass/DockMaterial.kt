package dev.sqdevs.substracker.design.glass

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * Explicit rendering path for glass surfaces.
 * Zero optical effect at rest selects [TINT_ONLY] (translucent), NEVER opaque [DEGRADED].
 */
enum class MaterialPath {
    FULL,
    BLUR,
    TINT_ONLY,
    DEGRADED,
    SOLID,
}

fun selectPath(
    solid: Boolean,
    failed: Boolean,
    needsEffect: Boolean,
    canLens: Boolean,
    wantsLens: Boolean,
    hasBlur: Boolean,
): MaterialPath = when {
    solid -> MaterialPath.SOLID
    failed -> MaterialPath.DEGRADED
    !needsEffect -> MaterialPath.TINT_ONLY
    canLens && wantsLens -> MaterialPath.FULL
    hasBlur -> MaterialPath.BLUR
    else -> MaterialPath.DEGRADED
}

fun needsBackdropEffect(blurSigmaPx: Float, bandPx: Float, amountPx: Float): Boolean =
    blurSigmaPx > 0.05f || (bandPx > 0.5f && amountPx > 0.5f)

/** WCAG 2.1 relative luminance for an sRGB color (ignoring alpha). */
fun relativeLuminance(color: Color): Float {
    fun linearize(channel: Float): Float {
        val c = channel.coerceIn(0f, 1f)
        return if (c <= 0.04045f) c / 12.92f else ((c + 0.055f) / 1.055f).pow(2.4f)
    }
    return 0.2126f * linearize(color.red) +
        0.7152f * linearize(color.green) +
        0.0722f * linearize(color.blue)
}

/** WCAG contrast ratio between [foreground] (composited over [background] if translucent) and [background]. */
fun contrastRatio(foreground: Color, background: Color): Float {
    val bgOpaque = background.copy(alpha = 1f)
    val fgOpaque = if (foreground.alpha < 1f) foreground.compositeOver(bgOpaque) else foreground
    val l1 = relativeLuminance(fgOpaque)
    val l2 = relativeLuminance(bgOpaque)
    val light = max(l1, l2)
    val dark = min(l1, l2)
    return (light + 0.05f) / (dark + 0.05f)
}

/** Outcome of foreground contrast selection for a button surface. */
data class ResolvedButtonForeground(
    val iconColor: Color,
    val scrimColor: Color?,
    val contrastRatio: Float,
)

private val DarkInk = Color(0xFF101318)
private val LightInk = Color.White

/**
 * Picks crisp dark or light foreground meeting [minRatio] (3.0 for icons, 4.5 for small text).
 * If neither ink reaches [minRatio] against [compositedBg], adds the lightest local soft scrim
 * needed to guarantee legibility without changing the global theme.
 */
fun chooseReadableForeground(compositedBg: Color, minRatio: Float = 3.0f): Pair<Color, Color?> {
    val opaque = compositedBg.copy(alpha = 1f)
    val rWhite = contrastRatio(LightInk, opaque)
    val rDark = contrastRatio(DarkInk, opaque)
    val bestInk = if (rWhite >= rDark) LightInk else DarkInk
    val bestRatio = max(rWhite, rDark)
    if (bestRatio >= minRatio) return bestInk to null

    val scrimBase = if (bestInk == LightInk) Color.Black else Color.White
    var alpha = 0.08f
    while (alpha <= 0.65f) {
        val candidateBg = scrimBase.copy(alpha = alpha).compositeOver(opaque)
        if (contrastRatio(bestInk, candidateBg) >= minRatio) {
            return bestInk to scrimBase.copy(alpha = alpha)
        }
        alpha += 0.06f
    }
    return bestInk to scrimBase.copy(alpha = 0.65f)
}

/**
 * Independent foreground solver for [dev.sqdevs.substracker.design.components.GlassAction].
 * - Accent/save buttons NEVER use the accent color for both fill and icon (fixes P6 1.47:1 bug).
 * - Non-accent header buttons use header readability, NEVER bottom dock sampling (fixes P6 1.04:1 bug).
 */
fun resolveGlassActionForeground(
    accent: Boolean,
    accentColor: Color,
    tintAlpha: Float,
    isDark: Boolean,
    headerForegroundDark: Boolean,
    pageBg: Color,
    opticalActive: Boolean,
    minRatio: Float = 3.0f,
): ResolvedButtonForeground {
    val baseSurface = if (accent) accentColor else if (isDark) Color.Black else Color.White
    val effectiveAlpha = if (accent) tintAlpha.coerceIn(0.65f, 1f) else if (opticalActive) tintAlpha.coerceIn(0.24f, 0.92f) else 0.92f
    val compositedBg = baseSurface.copy(alpha = effectiveAlpha).compositeOver(pageBg.copy(alpha = 1f))
    if (accent) {
        val (ink, scrim) = chooseReadableForeground(compositedBg, minRatio)
        val finalBg = if (scrim != null) scrim.compositeOver(compositedBg) else compositedBg
        return ResolvedButtonForeground(ink, scrim, contrastRatio(ink, finalBg))
    }
    val preferred = if (headerForegroundDark) DarkInk else LightInk
    val preferredRatio = contrastRatio(preferred, compositedBg)
    if (preferredRatio >= minRatio) {
        return ResolvedButtonForeground(preferred, null, preferredRatio)
    }
    val (ink, scrim) = chooseReadableForeground(compositedBg, minRatio)
    val finalBg = if (scrim != null) scrim.compositeOver(compositedBg) else compositedBg
    return ResolvedButtonForeground(ink, scrim, contrastRatio(ink, finalBg))
}
