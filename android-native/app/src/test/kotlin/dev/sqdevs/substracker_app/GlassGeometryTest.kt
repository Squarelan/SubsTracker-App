package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.glass.GlassLensGeometry
import dev.sqdevs.substracker.design.glass.GlassLensMath
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker_app.ui.GlassLabMode
import dev.sqdevs.substracker_app.ui.GlassLabPresets
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class GlassGeometryTest {
    @Test fun lensHeightAndRefractionBandAreIndependentAt420Dpi() {
        // 64dp dock height, 18dp band, 420dpi (density 2.625)
        val g = GlassLensGeometry.fromDp(
            widthDp = 344f, heightDp = 64f, radiusDp = 32f, bandDp = 18f, amountDp = 14f, density = 2.625f,
        )
        assertEquals(168f, g.lensHeightPx, 0.001f)
        assertEquals(47.25f, g.bandPx, 0.001f)
        assertEquals(903f, g.lensWidthPx, 0.01f)
        assertEquals(84f, g.cornerRadiusPx, 0.001f)
        // Band must not replace lens height.
        assertNotEquals(g.lensHeightPx, g.bandPx, 0.001f)
        assertTrue(g.lensHeightPx > g.bandPx * 3f)
    }

    @Test fun edgeDisplacementVanishesContinuouslyAtInnerBandBoundary() {
        val band = 47.25f
        val amount = 14f * 2.625f
        assertEquals(0f, GlassLensMath.falloff(0f, band), 0.0001f)
        assertTrue(GlassLensMath.falloff(0.01f, band) > 0.999f)
        assertEquals(amount, GlassLensMath.displacementPx(0.01f, band, amount), 0.01f)
        assertEquals(amount * 0.5f, GlassLensMath.displacementPx(band * 0.5f, band, amount), 0.01f)
        // Approaching the inner boundary the displacement smoothly reaches exactly zero.
        val near = GlassLensMath.displacementPx(band - 0.001f, band, amount)
        val at = GlassLensMath.displacementPx(band, band, amount)
        val beyond = GlassLensMath.displacementPx(band + 5f, band, amount)
        assertEquals(0f, near, 0.001f)
        assertEquals(0f, at, 0.0001f)
        assertEquals(0f, beyond, 0.0001f)
        assertTrue(abs(near - at) < 0.001f)
        // Monotonic decay from rim to inner edge (no snap-back inside the band).
        var last = Float.MAX_VALUE
        for (i in 1..100) {
            val d = GlassLensMath.displacementPx(band * i / 100f, band, amount)
            assertTrue("not monotonic at i=$i: $d > $last", d <= last + 0.0001f)
            last = d
        }
    }

    @Test fun refractionRespondsOnAllFourSidesNotOnlyTop() {
        val hw = 100f; val hh = 50f; val r = 20f
        fun inward(x: Float, y: Float) = GlassLensMath.inwardDirection(x, y, hw, hh, r)
        // Top: inward direction points down (negative y).
        val top = inward(0f, 48.5f)
        assertEquals(0f, top.first, 0.001f); assertTrue(top.second < -0.99f)
        // Bottom: inward points up.
        val bottom = inward(0f, -48.5f)
        assertEquals(0f, bottom.first, 0.001f); assertTrue(bottom.second > 0.99f)
        // Left: inward points right.
        val left = inward(-98.5f, 0f)
        assertTrue(left.first > 0.99f); assertEquals(0f, left.second, 0.001f)
        // Right: inward points left.
        val right = inward(98.5f, 0f)
        assertTrue(right.first < -0.99f); assertEquals(0f, right.second, 0.001f)
        // Top-right corner: diagonal inward.
        val corner = inward(94f, 44f)
        assertTrue(corner.first < -0.2f && corner.second < -0.2f)
    }

    @Test fun fourLabModesResolveToDistinctRenderSpecs() {
        val base = NavigationPreferences.DEFAULT.copy(
            preset = dev.sqdevs.substracker.domain.model.GlassPreset.CUSTOM,
            material = NavigationPreferences.DEFAULT.material,
        )
        val specs = GlassLabMode.entries.associateWith { mode ->
            val prefs = GlassLabPresets.prefs(base, mode)
            GlassSpecResolver.resolve(GlassSurfaceRole.DOCK_BASE, false, prefs, true, false)
        }
        val real = specs.getValue(GlassLabMode.REAL)
        val zero = specs.getValue(GlassLabMode.ZERO)
        val lens = specs.getValue(GlassLabMode.LENS)
        val solid = specs.getValue(GlassLabMode.SOLID)
        assertTrue("real refraction should stay active and calibrated, got ${real.refractionAmountDp}", real.refractionAmountDp in 3f..12f)
        assertEquals(0f, zero.refractionAmountDp, 0.0001f)
        assertEquals(real.refractionAmountDp, lens.refractionAmountDp, 0.01f)
        assertEquals(real.blurRadiusDp, zero.blurRadiusDp, 0.01f)
        assertEquals(real.tintAlpha, zero.tintAlpha, 0.01f)
        assertTrue(solid.forceSolid)
        assertFalse(real.forceSolid || zero.forceSolid || lens.forceSolid)
        // Single-layer LENS genuinely cuts indicator refraction instead of cranking dispersion.
        assertTrue(GlassLabPresets.baseRefractionEnabled(GlassLabMode.REAL))
        assertTrue(GlassLabPresets.indicatorRefractionEnabled(GlassLabMode.REAL))
        assertFalse(GlassLabPresets.baseRefractionEnabled(GlassLabMode.ZERO))
        assertFalse(GlassLabPresets.indicatorRefractionEnabled(GlassLabMode.ZERO))
        assertTrue(GlassLabPresets.baseRefractionEnabled(GlassLabMode.LENS))
        assertFalse(GlassLabPresets.indicatorRefractionEnabled(GlassLabMode.LENS))
        assertFalse(GlassLabPresets.glassEnabled(true, GlassLabMode.SOLID))
        assertTrue(GlassLabPresets.glassEnabled(true, GlassLabMode.LENS))
        // Top A/B blocks and bottom C/D textures are distinct and high-contrast (not uniform).
        assertNotEquals(GlassLabPresets.topBlocks(0), GlassLabPresets.topBlocks(1))
        assertNotEquals(GlassLabPresets.bottomColors(0), GlassLabPresets.bottomColors(1))
        assertTrue(GlassLabPresets.topBlocks(0).map { it.second }.toSet().size >= 3)
        assertTrue(GlassLabPresets.bottomColors(0).toSet().size >= 4)
    }
}
