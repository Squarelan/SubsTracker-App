package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.glass.DockDragMath
import dev.sqdevs.substracker.design.glass.GlassLensMath
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DockDragMathTest {
    @Test fun fractionalDragFollowsFingerAndThresholdsOnlyForPreviewHaptic() {
        // 0.25 slot must already move fractionally; 0.49 -> 0.51 must not jump the target.
        assertEquals(0.25f, DockDragMath.continuousPosition(0f, 0.25f, 4), 0.0001f)
        assertEquals(0.49f, DockDragMath.continuousPosition(0f, 0.49f, 4), 0.0001f)
        assertEquals(0.51f, DockDragMath.continuousPosition(0f, 0.51f, 4), 0.0001f)
        assertEquals(0, DockDragMath.previewIndex(0.49f, 4))
        assertEquals(1, DockDragMath.previewIndex(0.51f, 4))
        assertFalse(DockDragMath.shouldCommit(0, 0))
        // 0.25 slot release commits nothing; 0.51+ slot commits once.
        assertFalse(DockDragMath.shouldCommit(DockDragMath.previewIndex(0.25f, 4), 0))
        assertTrue(DockDragMath.shouldCommit(DockDragMath.previewIndex(0.52f, 4), 0))
        // Reverse interruption continues from current position, no reset to start.
        val reverse = DockDragMath.continuousPosition(0.8f, -0.3f, 4)
        assertEquals(0.5f, reverse, 0.0001f)
    }

    @Test fun overdragUsesSeparateResistanceAndStaysInBounds() {
        val left = DockDragMath.continuousPosition(0f, -0.4f, 4)
        assertTrue(left < 0f && left > -0.5f)
        val right = DockDragMath.continuousPosition(3f, 0.4f, 4)
        assertTrue(right > 3f && right < 3.5f)
        assertEquals(0, DockDragMath.previewIndex(left, 4))
        assertEquals(3, DockDragMath.previewIndex(right, 4))
    }

    @Test fun selectedForegroundContrastAndIndicatorSpecRespondToDragProgress() {
        val prefs = dev.sqdevs.substracker.domain.model.NavigationPreferences.DEFAULT
        val idle = dev.sqdevs.substracker.domain.logic.GlassSpecResolver.resolve(
            dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.DOCK_INDICATOR, true, prefs, true, false, dragProgress = 0f,
        )
        val active = dev.sqdevs.substracker.domain.logic.GlassSpecResolver.resolve(
            dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.DOCK_INDICATOR, true, prefs, true, false, dragProgress = 1f,
        )
        assertTrue(active.refractionAmountDp > idle.refractionAmountDp)
        assertTrue(active.refractionHeightDp > idle.refractionHeightDp)
        assertTrue(active.highlightAlpha != idle.highlightAlpha)
        assertTrue(active.innerShadowAlpha > idle.innerShadowAlpha)
        // Buttons with glass off become solid while dock base keeps its glass spec.
        val off = prefs.copy(glassButtons = false)
        val button = dev.sqdevs.substracker.domain.logic.GlassSpecResolver.resolve(
            dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.ICON_BUTTON, false, off, true, false,
        )
        val dock = dev.sqdevs.substracker.domain.logic.GlassSpecResolver.resolve(
            dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.DOCK_BASE, false, off, true, false,
        )
        assertTrue(button.forceSolid)
        assertFalse(dock.forceSolid)
        // Edge refraction falloff stays continuous (regression guard for Preview4 fix).
        assertEquals(0f, GlassLensMath.displacementPx(47.25f, 47.25f, 36.75f), 0.0001f)
    }

    @Test fun velocityIsTimeSampledAndConsistentAt60And120Hz() {
        // Same 0.5-slot trajectory over 100ms sampled at 60Hz and 120Hz.
        fun samples(hz: Int): List<Pair<Long, Float>> {
            val stepMs = 1000 / hz
            return (0..100 step stepMs).map { t -> 1_000_000L + t to (t / 100f) * 0.5f }
        }
        val v60 = DockDragMath.velocitySlotsPerSecond(samples(60))
        val v120 = DockDragMath.velocitySlotsPerSecond(samples(120))
        assertEquals(5f, v60, 0.15f)
        assertEquals(5f, v120, 0.15f)
        assertEquals(v60, v120, 0.15f)
        // Fast reversal uses the recent window only, not the whole gesture.
        val rev = listOf(0L to 0f, 16L to 0.4f, 32L to 0.8f, 48L to 0.6f, 64L to 0.3f)
        val rv = DockDragMath.velocitySlotsPerSecond(rev)
        assertTrue("reversal velocity should be negative, got $rv", rv < -5f)
        // Duplicate timestamps or a single sample never divide by zero.
        assertEquals(0f, DockDragMath.velocitySlotsPerSecond(listOf(10L to 0f, 10L to 1f)), 0.0001f)
        assertEquals(0f, DockDragMath.velocitySlotsPerSecond(emptyList()), 0.0001f)
    }
}
