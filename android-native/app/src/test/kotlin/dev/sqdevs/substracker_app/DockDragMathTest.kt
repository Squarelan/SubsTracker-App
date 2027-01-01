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
}
