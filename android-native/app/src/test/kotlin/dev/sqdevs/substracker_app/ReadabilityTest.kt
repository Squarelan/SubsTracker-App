package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.glass.GlassReadabilityController
import dev.sqdevs.substracker.design.glass.ReadabilityMath
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReadabilityTest {
    @Test fun gridStaysInsideContentBoundsAndCoversCornersAndCenter() {
        val points = ReadabilityMath.grid(1080, 1920)
        assertEquals(25, points.size)
        assertTrue(points.all { it.first in 43..1036 && it.second in 76..1843 })
        assertTrue(points.any { it.first in 530..550 && it.second in 950..970 }) // center cell
        assertTrue(ReadabilityMath.grid(0, 100).isEmpty())
    }

    @Test fun trimmedMeanRejectsOutlierCardAndEmptyInput() {
        assertEquals(0.5f, ReadabilityMath.trimmedMean(listOf(0.5f, 0.5f, 0.5f, 0.5f, 1f))!!, 0.0001f)
        assertNull(ReadabilityMath.trimmedMean(emptyList()))
        assertEquals(0.2126f * 1f, ReadabilityMath.perceivedLuma(1f, 0f, 0f), 0.0001f)
        assertEquals(1f, ReadabilityMath.perceivedLuma(1f, 1f, 1f), 0.0001f)
        assertEquals(0f, ReadabilityMath.perceivedLuma(0f, 0f, 0f), 0.0001f)
    }

    @Test fun controllerNeeds350msSettleThenHysteresisAnd1500msThrottle() {
        val c = GlassReadabilityController(false)
        // First sample only opens the 350ms window; no immediate flip on an edge.
        assertFalse(c.update(0.95f, 1_000L))
        assertTrue(c.isSettling)
        assertFalse(c.update(0.95f, 1_200L))
        assertTrue(c.update(0.95f, 1_400L))
        assertFalse(c.isSettling)

        // Mid-range keeps the current foreground (no flicker at the boundary).
        assertEquals(c.darkForeground, c.update(0.5f, 3_500L))
        // Hysteresis window: cannot flip back until 1500ms after last switch.
        assertTrue(c.update(0.10f, 2_400L))
        // After throttle it flips to light foreground over a dark backdrop.
        assertFalse(c.update(0.10f, 3_000L))
        // clear() requires a fresh 350ms settle again.
        c.clear(); assertTrue(c.isSettling)
        assertFalse(c.update(0.99f, 5_000L))
        assertFalse(c.update(0.99f, 5_200L))
        assertTrue(c.update(0.99f, 5_400L))
    }
}
