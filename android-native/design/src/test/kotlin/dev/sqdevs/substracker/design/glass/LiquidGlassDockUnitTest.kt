package dev.sqdevs.substracker.design.glass

import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.GlassMaterialTuning
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LiquidGlassDockUnitTest {
    @Test fun quantizeAngleHandlesZeroFallbackNonFiniteAndStepRounding() {
        assertEquals(-45f, quantizeAngleDegrees(0f, 0f, stepDegrees = 3f, fallbackDeg = -45f), 0.001f)
        assertEquals(-45f, quantizeAngleDegrees(0.05f, 0.05f, stepDegrees = 3f, fallbackDeg = -45f), 0.001f)
        assertEquals(-45f, quantizeAngleDegrees(Float.NaN, 1f, stepDegrees = 3f, fallbackDeg = -45f), 0.001f)
        assertEquals(0f, quantizeAngleDegrees(1f, 0f, stepDegrees = 3f), 0.001f)
        assertEquals(90f, quantizeAngleDegrees(0f, 1f, stepDegrees = 3f), 0.001f)
        assertEquals(-90f, quantizeAngleDegrees(0f, -1f, stepDegrees = 3f), 0.001f)
        // 46 degrees quantizes to nearest multiple of 3 (45 deg)
        val deg46 = Math.toRadians(46.0)
        assertEquals(
            45f,
            quantizeAngleDegrees(kotlin.math.cos(deg46).toFloat(), kotlin.math.sin(deg46).toFloat(), stepDegrees = 3f),
            0.001f,
        )
    }

    @Test fun rubberBandDisplacementClampsSymmetricallyAndIsZeroInRange() {
        assertEquals(0f, rubberBandDisplacement(0f, 3f, 4f), 0.001f)
        assertEquals(0f, rubberBandDisplacement(1.5f, 3f, 4f), 0.001f)
        assertEquals(0f, rubberBandDisplacement(3f, 3f, 4f), 0.001f)
        assertTrue(rubberBandDisplacement(-0.25f, 3f, 4f) < 0f)
        assertTrue(rubberBandDisplacement(3.25f, 3f, 4f) > 0f)
        assertEquals(-4f, rubberBandDisplacement(-10f, 3f, 4f), 0.001f)
        assertEquals(4f, rubberBandDisplacement(15f, 3f, 4f), 0.001f)
        assertEquals(0f, rubberBandDisplacement(-2f, 3f, 0f), 0.001f)
    }

    @Test fun resolveLiquidGlassDockParamsRespectsPresetsTuningAndMotion() {
        val clear = resolveLiquidGlassDockParams(NavigationPreferences(preset = GlassPreset.CLEAR), dark = false)
        val frosted = resolveLiquidGlassDockParams(NavigationPreferences(preset = GlassPreset.FROSTED), dark = false)
        val solid = resolveLiquidGlassDockParams(NavigationPreferences(preset = GlassPreset.SOLID), dark = true)
        assertTrue("Frosted blur must exceed clear blur", frosted.blurDp > clear.blurDp)
        assertTrue("Frosted tint must exceed clear tint", frosted.baseTintAlpha > clear.baseTintAlpha)
        assertEquals(0f, solid.blurDp, 0.001f)
        assertEquals(0f, solid.baseRefractionDp, 0.001f)
        assertEquals(0f, solid.pillDispersion, 0.001f)
        assertTrue(solid.baseTintAlpha >= 0.9f)

        val custom = resolveLiquidGlassDockParams(
            NavigationPreferences(
                preset = GlassPreset.CUSTOM,
                floating = false,
                motion = DockMotion.BOUNCY,
                material = GlassMaterialTuning(
                    blur = 10f,
                    alphaLight = 0.42f,
                    refraction = 18f,
                    highlight = 0.9f,
                    indicatorStrength = 1.1f,
                    dispersion = 0.65f,
                ),
            ),
            dark = false,
        )
        assertEquals(0f, custom.rubberBandDp, 0.001f)
        assertEquals(0f, custom.pressInflateDp, 0.001f)
        assertEquals(1.39f, custom.pressedPillScale, 0.001f)
        assertEquals(1.20f, custom.activeTabMagnifyScale, 0.001f)
        assertEquals(0.65f, custom.pillDispersion, 0.001f)
        assertTrue(custom.blurDp in 0f..12f)
    }
}
