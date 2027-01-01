package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.GlassMaterialTuning
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences

enum class GlassSurfaceRole { DOCK_BASE, DOCK_INDICATOR, ICON_BUTTON, SAVE_BUTTON, SUBTLE_ROW_BUTTON, MENU_CONTAINER, SHEET }

data class GlassResolvedSpec(
    val blurRadiusDp: Float,
    val tintAlpha: Float,
    val refractionHeightDp: Float,
    val refractionAmountDp: Float,
    val highlightAlpha: Float,
    val innerShadowAlpha: Float,
    val chromaticAberration: Float,
    val vibrancy: Float,
    val readabilityScrimAlpha: Float,
    val useBackdropFilter: Boolean,
    val forceSolid: Boolean,
)

object GlassSpecResolver {
    fun resolve(
        role: GlassSurfaceRole,
        isDark: Boolean,
        prefs: NavigationPreferences,
        globalGlassEnabled: Boolean,
        disableAnimations: Boolean,
        isPressed: Boolean = false,
        dragProgress: Float = 0f,
    ): GlassResolvedSpec {
        val dp = dragProgress.coerceIn(0f, 1f)
        val isActionRole = role == GlassSurfaceRole.ICON_BUTTON || role == GlassSurfaceRole.SAVE_BUTTON
        if (role == GlassSurfaceRole.SUBTLE_ROW_BUTTON) {
            val solid = !globalGlassEnabled || !prefs.glassButtons || prefs.preset == GlassPreset.SOLID
            return GlassResolvedSpec(
                blurRadiusDp = 0f,
                tintAlpha = if (solid) (if (isDark) 0.90f else 0.96f) else (if (isDark) 0.24f else 0.36f),
                refractionHeightDp = 0f, refractionAmountDp = 0f,
                highlightAlpha = if (solid) 0.14f else if (isPressed) 0.44f else 0.24f,
                innerShadowAlpha = 0f, chromaticAberration = 0f, vibrancy = 1f,
                readabilityScrimAlpha = 0f, useBackdropFilter = false, forceSolid = solid,
            )
        }
        val forceSolid = !globalGlassEnabled || disableAnimations || prefs.preset == GlassPreset.SOLID ||
            (isActionRole && !prefs.glassButtons)
        if (forceSolid) return GlassResolvedSpec(
            0f, if (isDark) 0.94f else 0.96f, 0f, 0f, 0.18f, 0f, 0f, 1f, 0f, false, true,
        )
        val m: GlassMaterialTuning = prefs.material
        val baseAlpha = if (isDark) m.alphaDark else m.alphaLight
        val presetBlurScale = when (prefs.preset) { GlassPreset.CLEAR -> 0.65f; GlassPreset.FROSTED -> 1.45f; else -> 1f }
        val presetAlphaDelta = when (prefs.preset) { GlassPreset.CLEAR -> -0.10f; GlassPreset.FROSTED -> 0.18f; else -> 0f }
        val presetRefractionScale = when (prefs.preset) { GlassPreset.CLEAR -> 1.15f; GlassPreset.FROSTED -> 0.70f; else -> 1f }
        fun clampAlpha(v: Float) = v.coerceIn(0.10f, 0.94f)
        return when (role) {
            GlassSurfaceRole.DOCK_BASE -> GlassResolvedSpec(
                blurRadiusDp = (m.blur * presetBlurScale).coerceAtMost(24f),
                tintAlpha = clampAlpha(baseAlpha + presetAlphaDelta),
                refractionHeightDp = (18f * presetRefractionScale).coerceAtMost(24f),
                refractionAmountDp = (m.refraction * presetRefractionScale).coerceAtMost(24f),
                highlightAlpha = m.highlight.coerceIn(0f, 1.2f), innerShadowAlpha = 0f,
                chromaticAberration = 0f, vibrancy = 1.45f,
                readabilityScrimAlpha = (m.readability * 0.16f).coerceIn(0f, 0.20f),
                useBackdropFilter = true, forceSolid = false,
            )
            GlassSurfaceRole.DOCK_INDICATOR -> GlassResolvedSpec(
                blurRadiusDp = (3f * dp).coerceAtMost(6f),
                tintAlpha = (if (isDark) 0.20f else 0.15f) * (1f - 0.55f * dp),
                refractionHeightDp = (10f * dp * m.indicatorStrength).coerceAtMost(16f),
                refractionAmountDp = (14f * dp * m.indicatorStrength).coerceAtMost(20f),
                highlightAlpha = ((0.42f + 0.36f * dp) * (0.65f + 0.35f * m.highlight)).coerceAtMost(1.2f),
                innerShadowAlpha = 0.15f * dp,
                chromaticAberration = (m.dispersion * dp * 0.7f).coerceAtMost(0.9f),
                vibrancy = 1.35f, readabilityScrimAlpha = 0f, useBackdropFilter = true, forceSolid = false,
            )
            GlassSurfaceRole.ICON_BUTTON -> GlassResolvedSpec(
                blurRadiusDp = (6f * presetBlurScale).coerceAtMost(18f),
                tintAlpha = clampAlpha((if (isDark) 0.34f else 0.50f) + presetAlphaDelta * 0.7f),
                refractionHeightDp = 8f * presetRefractionScale,
                refractionAmountDp = (6f * presetRefractionScale).coerceAtMost(12f),
                highlightAlpha = ((if (isPressed) 0.72f else 0.52f) * (0.75f + 0.25f * m.highlight)).coerceAtMost(1.15f),
                innerShadowAlpha = if (isPressed) 0.10f else 0f,
                chromaticAberration = 0f, vibrancy = 1.30f,
                readabilityScrimAlpha = (m.readability * 0.12f).coerceIn(0f, 0.18f),
                useBackdropFilter = true, forceSolid = false,
            )
            GlassSurfaceRole.SAVE_BUTTON -> GlassResolvedSpec(
                blurRadiusDp = (6f * presetBlurScale).coerceAtMost(16f),
                tintAlpha = clampAlpha((if (isDark) 0.78f else 0.84f) + presetAlphaDelta * 0.3f),
                refractionHeightDp = 9f * presetRefractionScale,
                refractionAmountDp = (7f * presetRefractionScale).coerceAtMost(12f),
                highlightAlpha = if (isPressed) 0.62f else 0.44f,
                innerShadowAlpha = if (isPressed) 0.10f else 0f,
                chromaticAberration = 0f, vibrancy = 1.25f,
                readabilityScrimAlpha = (m.readability * 0.08f).coerceIn(0f, 0.12f),
                useBackdropFilter = true, forceSolid = false,
            )
            GlassSurfaceRole.MENU_CONTAINER -> GlassResolvedSpec(
                blurRadiusDp = (16f * presetBlurScale).coerceIn(4f, 24f),
                tintAlpha = clampAlpha(if (isDark) 0.82f else 0.85f),
                refractionHeightDp = 10f * presetRefractionScale,
                refractionAmountDp = 5f * presetRefractionScale,
                highlightAlpha = 0.28f, innerShadowAlpha = 0f, chromaticAberration = 0f, vibrancy = 1.20f,
                readabilityScrimAlpha = (m.readability * 0.18f).coerceIn(0f, 0.24f),
                useBackdropFilter = true, forceSolid = false,
            )
            GlassSurfaceRole.SHEET -> GlassResolvedSpec(
                blurRadiusDp = (12f * presetBlurScale).coerceIn(4f, 22f),
                tintAlpha = clampAlpha(if (isDark) 0.78f else 0.84f),
                refractionHeightDp = 14f * presetRefractionScale,
                refractionAmountDp = 10f * presetRefractionScale,
                highlightAlpha = 0.48f, innerShadowAlpha = 0f, chromaticAberration = 0f, vibrancy = 1.25f,
                readabilityScrimAlpha = (m.readability * 0.12f).coerceIn(0f, 0.18f),
                useBackdropFilter = true, forceSolid = false,
            )
            GlassSurfaceRole.SUBTLE_ROW_BUTTON -> GlassResolvedSpec(0f, 0.3f, 0f, 0f, 0f, 0f, 0f, 1f, 0f, false, true)
        }
    }
}
