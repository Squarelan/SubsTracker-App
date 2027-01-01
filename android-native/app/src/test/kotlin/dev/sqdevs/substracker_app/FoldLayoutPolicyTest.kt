package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.glass.FoldInfo
import dev.sqdevs.substracker.design.glass.FoldLayoutPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FoldLayoutPolicyTest {
    @Test fun verticalHalfOpenedHingeSplitsIntoTwoUsablePanes() {
        val fold = FoldLayoutPolicy.fromFeature(
            windowWidthPx = 2200, windowHeightPx = 1800, density = 2.5f,
            hingeLeftPx = 1075, hingeTopPx = 0, hingeRightPx = 1125, hingeBottomPx = 1800,
            vertical = true, halfOpened = true, separating = true,
        )
        assertTrue(fold.halfOpened)
        assertTrue(fold.verticalHinge)
        assertTrue(fold.separating)
        assertEquals(430f, fold.hingeLeftDp, 0.01f)
        assertEquals(20f, fold.hingeWidthDp, 0.01f)
        val widths = FoldLayoutPolicy.foldDualPaneWidths(880f, fold)
        assertNotNull(widths)
        assertEquals(430f, widths!!.first, 0.01f)
        assertEquals(430f, widths.second, 0.01f)
        assertNull(FoldLayoutPolicy.tabletopSafeHeightDp(800f, fold))
    }

    @Test fun flatOrNonSeparatingFeatureDoesNotSplitPanes() {
        val flat = FoldLayoutPolicy.fromFeature(
            windowWidthPx = 2000, windowHeightPx = 1600, density = 2f,
            hingeLeftPx = 980, hingeTopPx = 0, hingeRightPx = 1020, hingeBottomPx = 1600,
            vertical = true, halfOpened = false, separating = false,
        )
        assertEquals(FoldInfo(), flat)
        assertNull(FoldLayoutPolicy.foldDualPaneWidths(1000f, flat))
    }

    @Test fun narrowPaneAroundHingeFallsBackToSinglePane() {
        val fold = FoldLayoutPolicy.fromFeature(
            windowWidthPx = 1200, windowHeightPx = 1600, density = 2f,
            hingeLeftPx = 200, hingeTopPx = 0, hingeRightPx = 240, hingeBottomPx = 1600,
            vertical = true, halfOpened = true, separating = true,
        )
        assertNull(FoldLayoutPolicy.foldDualPaneWidths(600f, fold))
    }

    @Test fun tabletopHingeReservesTopHalfSafeHeight() {
        val fold = FoldLayoutPolicy.fromFeature(
            windowWidthPx = 1600, windowHeightPx = 2000, density = 2f,
            hingeLeftPx = 0, hingeTopPx = 950, hingeRightPx = 1600, hingeBottomPx = 1050,
            vertical = false, halfOpened = true, separating = true,
        )
        assertFalse(fold.verticalHinge)
        assertEquals(475f, fold.hingeTopDp, 0.01f)
        assertEquals(475f, FoldLayoutPolicy.tabletopSafeHeightDp(1000f, fold)!!, 0.01f)
        assertNull(FoldLayoutPolicy.foldDualPaneWidths(800f, fold))
    }
}
