package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.glass.FoldInfo
import dev.sqdevs.substracker.design.glass.ReferenceWorkspace
import dev.sqdevs.substracker.design.glass.refColumns
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReferenceWorkspaceTest {
    @Test fun ipadProjectionAndBoundaryThresholds() {
        assertEquals(listOf(3, 2, 1, 3), listOf(1194, 768, 390, 1194).map { refColumns(it).count })
        assertEquals(dev.sqdevs.substracker.design.glass.RefColumns(3, 220, 300, 420), refColumns(942))
        assertEquals(dev.sqdevs.substracker.design.glass.RefColumns(3, 224, 390, 564), refColumns(1180))
        assertEquals(dev.sqdevs.substracker.design.glass.RefColumns(3, 250, 340, 480), refColumns(1072, large = true))
        assertEquals(1, refColumns(820, large = true).count)
        assertEquals(2, refColumns(820, large = false).count)
        assertEquals(1, refColumns(720, large = false).count)
        assertEquals(2, refColumns(721, large = false).count)
        assertEquals(2, refColumns(941, large = false).count)
        assertEquals(1, refColumns(820, large = true).count)
        assertEquals(2, refColumns(821, large = true).count)
        assertEquals(2, refColumns(1071, large = true).count)
    }

    @Test fun all3922WidthAndAccessibilityCasesMatchPythonInvariant() {
        var count = 0
        for (w in 240..2200) {
            for (ax in listOf(false, true)) {
                val m = ReferenceWorkspace.resolve(windowWidth = w, large = ax)
                val c = m.columns
                assertEquals("width sum mismatch at w=$w ax=$ax", w, c.rail + c.list + c.detail + (c.count - 1))
                assertEquals("bottomTabs mismatch at w=$w ax=$ax", c.count == 1, c.bottomTabs)
                val minRail = if (ax) 250 else 220
                val minList = if (ax) 340 else 300
                val minDetail = if (ax) 480 else 420
                if (c.count >= 2) {
                    assertTrue("list < min at w=$w ax=$ax", c.list >= minList)
                    assertTrue("detail < min at w=$w ax=$ax", c.detail >= minDetail)
                }
                if (c.count == 3) {
                    assertTrue("rail < min at w=$w ax=$ax", c.rail >= minRail)
                }
                val expectedCanvas = w - c.rail - if (c.count == 3) 1 else 0
                assertEquals(expectedCanvas, m.dashboardCanvas)
                val expectedCols = if (ax) {
                    if (expectedCanvas >= 780) 2 else 1
                } else {
                    when {
                        expectedCanvas >= 860 -> 3
                        expectedCanvas >= 360 -> 2
                        else -> 1
                    }
                }
                assertEquals(expectedCols, m.dashboardMetricColumns)
                assertEquals(!ax && expectedCanvas >= 760, m.chartsSideBySide)
                count++
            }
        }
        assertEquals(3922, count)
    }

    @Test fun matchesAllSampleRowsFromLayoutCsv() {
        val widths = listOf(
            320, 359, 360, 390, 402, 412, 540, 600, 720, 721, 722, 759, 760, 768,
            779, 780, 820, 821, 822, 859, 860, 941, 942, 943, 1024, 1071, 1072, 1073,
            1180, 1194, 1280, 1366, 1600,
        )
        for (ax in listOf(false, true)) {
            for (w in widths) {
                val m = ReferenceWorkspace.resolve(windowWidth = w, large = ax)
                if (ax) {
                    assertFalse("accessibility never shows side-by-side charts", m.chartsSideBySide)
                }
                if (w < 360) assertEquals(1, m.dashboardMetricColumns)
            }
        }
        assertEquals(480, ReferenceWorkspace.resolve(1180, large = false).loginFormMaxWidth)
        assertEquals(520, ReferenceWorkspace.resolve(1180, large = true).loginFormMaxWidth)
        assertEquals(620, ReferenceWorkspace.resolve(1180, large = false).editorFormMaxWidth)
        assertEquals(680, ReferenceWorkspace.resolve(1180, large = true).editorFormMaxWidth)
    }

    @Test fun systemSidebarAndFoldHingeFallbacks() {
        val withSys = ReferenceWorkspace.resolve(windowWidth = 1000, systemSidebarWidth = 220, large = false)
        assertEquals(3, withSys.columns.count)
        assertEquals(220, withSys.columns.rail)

        val foldWide = FoldInfo(
            halfOpened = true, verticalHinge = true, separating = true,
            hingeLeftDp = 420f, hingeTopDp = 0f, hingeRightDp = 440f, hingeBottomDp = 800f,
        )
        val folded = ReferenceWorkspace.resolveWithFold(1000, foldWide, large = false)
        assertEquals(2, folded.columns.count)
        assertEquals(420, folded.columns.list)
        assertEquals(560, folded.columns.detail)

        val foldNarrow = FoldInfo(
            halfOpened = true, verticalHinge = true, separating = true,
            hingeLeftDp = 280f, hingeTopDp = 0f, hingeRightDp = 300f, hingeBottomDp = 800f,
        )
        assertEquals(1, ReferenceWorkspace.resolveWithFold(680, foldNarrow, large = false).columns.count)
    }
}
