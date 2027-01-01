package dev.sqdevs.substracker_app.journeys

import dev.sqdevs.substracker.design.glass.AdaptiveLayout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AdaptiveLayoutTest {
    @Test fun breakpointsMatchHandoffThresholds() {
        // 390x844 phone / 844x390 landscape: compact bottom dock
        assertFalse(AdaptiveLayout.shouldUseSideRail(390f, 844f))
        assertFalse(AdaptiveLayout.shouldUseSideRail(844f, 390f))
        // 720x600 threshold and 840x800 tablet: side rail, no dual pane yet
        assertTrue(AdaptiveLayout.shouldUseSideRail(720f, 600f))
        assertTrue(AdaptiveLayout.shouldUseSideRail(840f, 800f))
        assertEquals(80, AdaptiveLayout.sideRailWidthDp(720f))
        assertEquals(80, AdaptiveLayout.sideRailWidthDp(840f))
        assertEquals(196, AdaptiveLayout.sideRailWidthDp(1080f))
        assertEquals(196, AdaptiveLayout.sideRailWidthDp(1280f))
        assertFalse(AdaptiveLayout.shouldUseDualPane(840f, 800f, subscriptionsTab = true))
        // 1080 width collapses rail to 80 to preserve 880+dp for dual pane
        assertEquals(80, AdaptiveLayout.sideRailWidthForDualPaneDp(1080f))
        assertTrue(AdaptiveLayout.availableDualPaneWidthDp(1080f) >= 880f)
        assertTrue(AdaptiveLayout.shouldUseDualPane(1080f, 800f, subscriptionsTab = true))
        // 1280x800 keeps expanded 196 rail and still has >= 880dp content
        assertEquals(196, AdaptiveLayout.sideRailWidthForDualPaneDp(1280f))
        assertTrue(AdaptiveLayout.availableDualPaneWidthDp(1280f) >= 880f)
        assertTrue(AdaptiveLayout.shouldUseDualPane(1280f, 800f, subscriptionsTab = true))
        assertFalse(AdaptiveLayout.shouldUseDualPane(1280f, 800f, subscriptionsTab = false))
    }

    @Test fun breakpointsMoveExactlyAtPlusOrMinusOneDp() {
        assertFalse(AdaptiveLayout.shouldUseSideRail(719f, 600f))
        assertTrue(AdaptiveLayout.shouldUseSideRail(720f, 600f))
        assertFalse(AdaptiveLayout.shouldUseSideRail(720f, 599f))
        assertTrue(AdaptiveLayout.shouldUseSideRail(720f, 600f))
        assertFalse(AdaptiveLayout.expandedRail(1079f))
        assertTrue(AdaptiveLayout.expandedRail(1080f))
        // Minimum width that reaches 880dp available with 80dp rail + 40dp chrome
        assertFalse(AdaptiveLayout.shouldUseDualPane(999f, 800f, subscriptionsTab = true))
        assertTrue(AdaptiveLayout.shouldUseDualPane(1000f, 800f, subscriptionsTab = true))
    }
}
