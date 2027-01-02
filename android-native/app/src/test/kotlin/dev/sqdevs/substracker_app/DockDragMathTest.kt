package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.glass.DockDragMath
import dev.sqdevs.substracker.design.glass.DockGesturePhase
import dev.sqdevs.substracker.design.glass.DockMotionController
import dev.sqdevs.substracker.design.glass.GlassLensMath
import dev.sqdevs.substracker.design.glass.releaseSlots
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class DockDragMathTest {
    @Test fun fractionalDragFollowsFingerAndThresholdsOnlyForPreviewHaptic() {
        assertEquals(0.25f, DockDragMath.continuousPosition(0f, 0.25f, 4), 0.0001f)
        assertEquals(0.49f, DockDragMath.continuousPosition(0f, 0.49f, 4), 0.0001f)
        assertEquals(0.51f, DockDragMath.continuousPosition(0f, 0.51f, 4), 0.0001f)
        assertEquals(0, DockDragMath.previewIndex(0.49f, 4))
        assertEquals(1, DockDragMath.previewIndex(0.51f, 4))
        assertFalse(DockDragMath.shouldCommit(0, 0))
        assertFalse(DockDragMath.shouldCommit(DockDragMath.previewIndex(0.25f, 4), 0))
        assertTrue(DockDragMath.shouldCommit(DockDragMath.previewIndex(0.52f, 4), 0))
        val reverse = DockDragMath.continuousPosition(0.8f, -0.3f, 4)
        assertEquals(0.5f, reverse, 0.0001f)
    }

    @Test fun overdragIsSymmetricAndBoundedOnBothEnds() {
        for (excess in listOf(0.4f, 2.0f, 10.0f)) {
            val left = DockDragMath.continuousPosition(0f, -excess, 4)
            val right = DockDragMath.continuousPosition(3f, excess, 4)
            assertTrue("left=$left out of bounds", left < 0f && left >= -0.4501f)
            assertTrue("right=$right out of bounds", right > 3f && right <= 3.4501f)
            assertEquals("asymmetric overdrag at excess=$excess", abs(left), right - 3f, 0.0001f)
            assertEquals(0, DockDragMath.previewIndex(left, 4))
            assertEquals(3, DockDragMath.previewIndex(right, 4))
        }
    }

    @Test fun slotSpeedIsIndependentOfDensity() {
        for (w in listOf(100f, 200f, 300f)) {
            val sampled = DockDragMath.velocitySlotsPerSecond(listOf(0L to 0f, 20L to (0.04f * w / w)))
            assertEquals(2f, releaseSlots(sampled, 0L, false), 0.001f)
            assertEquals(0f, releaseSlots(sampled, 70L, false), 0f)
            assertEquals(0f, releaseSlots(sampled, 0L, true), 0f)
        }
        assertEquals(4f, releaseSlots(18f, 0L, false), 0.0001f)
        assertEquals(-4f, releaseSlots(-18f, 0L, false), 0.0001f)
        assertEquals(0f, releaseSlots(Float.NaN, 0L, false), 0f)
        assertEquals(0f, releaseSlots(Float.POSITIVE_INFINITY, 0L, false), 0f)
        assertEquals(0f, releaseSlots(3f, 65L, false), 0f)
    }

    @Test fun motionControllerInterruptsCommitsOnceAndSuppressesEcho() {
        val c = DockMotionController(initialSelected = 0, initialCount = 4)
        assertEquals(DockGesturePhase.IDLE, c.phase)

        // Start drag from an in-flight settle position (0.35), move to 1.05.
        c.onDragStart(currentRenderedSlots = 0.35f, selectedIndex = 0, count = 4, uptimeMs = 100L)
        assertEquals(DockGesturePhase.DRAGGING, c.phase)
        assertEquals(1L, c.gestureId)
        assertEquals(0, c.commitCountInGesture)

        c.onDragDelta(deltaPx = 40f, slotPx = 100f, isRtl = false, uptimeMs = 116L)
        c.onDragDelta(deltaPx = 30f, slotPx = 100f, isRtl = false, uptimeMs = 132L)
        val decision = c.onDragEnd(nowUptimeMs = 140L)
        assertEquals(DockGesturePhase.SETTLING, c.phase)
        assertTrue(decision.shouldCommit)
        assertEquals(1, decision.targetSlot)
        assertEquals(1, c.commitCountInGesture)
        assertTrue(decision.velocitySlotsPerSec in -4f..4f)

        // Echoed external selection matches pendingTarget -> must NOT restart spring.
        assertFalse(c.onExternalSelection(selectedIndex = 1, count = 4))
        assertEquals(1, c.committedTarget)

        // Cancel commits zero and targets committed slot.
        c.onDragStart(currentRenderedSlots = 1f, selectedIndex = 1, count = 4, uptimeMs = 300L)
        c.onDragDelta(deltaPx = 180f, slotPx = 100f, isRtl = false, uptimeMs = 320L)
        val cancelled = c.onDragCancel()
        assertFalse(cancelled.shouldCommit)
        assertEquals(0, c.commitCountInGesture)
        assertEquals(1, cancelled.targetSlot)
        assertEquals(0f, cancelled.velocitySlotsPerSec, 0f)

        // RTL flips dx exactly once (negative dx moves toward higher logical slot).
        c.onResetForConfigChange(selectedIndex = 0, count = 4)
        c.onDragStart(currentRenderedSlots = 0f, selectedIndex = 0, count = 4, uptimeMs = 500L)
        val rtlPreview = c.onDragDelta(deltaPx = -100f, slotPx = 100f, isRtl = true, uptimeMs = 520L)
        assertEquals(1, rtlPreview)
        assertEquals(1.0f, c.dragPosSlots, 0.001f)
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
        val off = prefs.copy(glassButtons = false)
        val button = dev.sqdevs.substracker.domain.logic.GlassSpecResolver.resolve(
            dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.ICON_BUTTON, false, off, true, false,
        )
        val dock = dev.sqdevs.substracker.domain.logic.GlassSpecResolver.resolve(
            dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.DOCK_BASE, false, off, true, false,
        )
        assertTrue(button.forceSolid)
        assertFalse(dock.forceSolid)
        assertEquals(0f, GlassLensMath.displacementPx(47.25f, 47.25f, 36.75f), 0.0001f)
    }

    @Test fun velocityIsTimeSampledAndConsistentAt60And120Hz() {
        fun samples(hz: Int): List<Pair<Long, Float>> {
            val stepMs = 1000 / hz
            return (0..100 step stepMs).map { t -> 1_000_000L + t to (t / 100f) * 0.5f }
        }
        val v60 = DockDragMath.velocitySlotsPerSecond(samples(60))
        val v120 = DockDragMath.velocitySlotsPerSecond(samples(120))
        assertEquals(5f, v60, 0.15f)
        assertEquals(5f, v120, 0.15f)
        assertEquals(v60, v120, 0.15f)
        val rev = listOf(0L to 0f, 16L to 0.4f, 32L to 0.8f, 48L to 0.6f, 64L to 0.3f)
        val rv = DockDragMath.velocitySlotsPerSecond(rev)
        assertTrue("reversal velocity should be negative, got $rv", rv < -5f)
        assertEquals(0f, DockDragMath.velocitySlotsPerSecond(listOf(10L to 0f, 10L to 1f)), 0.0001f)
        assertEquals(0f, DockDragMath.velocitySlotsPerSecond(emptyList()), 0.0001f)
    }
}
