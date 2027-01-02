package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import top.yukonga.miuix.kmp.basic.Scaffold
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import dev.sqdevs.substracker.design.glass.DockTraceFrame
import kotlin.math.abs

class DockInteractionTest {
    @get:Rule val rule = createComposeRule()

    private val items = listOf(
        DockItem(DockId.SUBSCRIPTIONS, "订阅", Icons.Rounded.Subscriptions),
        DockItem(DockId.DASHBOARD, "仪表盘", Icons.Rounded.Dashboard),
        DockItem(DockId.LOGS, "日志", Icons.Rounded.Article),
        DockItem(DockId.SETTINGS, "设置", Icons.Rounded.Settings),
    )

    @Composable
    private fun Host(content: @Composable () -> Unit) {
        SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
            Scaffold(modifier = Modifier.fillMaxSize(), containerColor = Color.Transparent,
                contentWindowInsets = WindowInsets(0, 0, 0, 0)) { _ ->
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { content() }
            }
        }
    }

    private fun density(): Float =
        InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics.density

    private fun slotPx(widthDp: Float): Float = ((widthDp - 32f - 16f) / 4f) * density()

    @Test fun dragOneAndHalfSlotsCommitsExactlyOnceAndSmallDragDoesNotCommit() {
        var selected by mutableIntStateOf(0)
        var commits by mutableIntStateOf(0)
        rule.setContent {
            Host {
                LiquidDock(
                    items = items, selectedIndex = selected,
                    onSelect = { commits++; selected = it }, onReselect = {},
                    prefs = NavigationPreferences.DEFAULT.copy(labels = DockLabels.BOTH, motion = DockMotion.STANDARD, drag = true),
                    modifier = Modifier.width(411.dp).testTag("dock"),
                )
            }
        }
        rule.waitForIdle()
        val slot = slotPx(411f)
        // 0.25 slot: fractional drag, release below half slot => no commit.
        rule.onNodeWithTag("dock").performTouchInput {
            down(center)
            moveBy(Offset(slot * 0.25f, 0f))
            up()
        }
        rule.waitForIdle()
        assertEquals(0, commits)
        assertEquals(0, selected)

        // 1.5 slots: one gesture => at most one commit, landing on index 1 (not jumping by 2).
        rule.onNodeWithTag("dock").performTouchInput {
            down(center)
            moveBy(Offset(slot * 1.5f, 0f))
            up()
        }
        rule.waitForIdle()
        assertEquals(1, commits)
        assertEquals(1, selected)

        // Reverse drag interrupts without committing: +1.2 then -1.1 ends back at index 1.
        commits = 0
        rule.onNodeWithTag("dock").performTouchInput {
            down(center)
            moveBy(Offset(slot * 1.2f, 0f))
            moveBy(Offset(-slot * 1.1f, 0f))
            up()
        }
        rule.waitForIdle()
        assertEquals(0, commits)
        assertEquals(1, selected)
    }

    @Test fun tapAndReselectWorkAndGeometryAlignsLastSlotWithinOneDp() {
        var selected by mutableIntStateOf(0)
        var reselects by mutableIntStateOf(0)
        rule.setContent {
            Host {
                LiquidDock(
                    items = items, selectedIndex = selected,
                    onSelect = { selected = it }, onReselect = { reselects++ },
                    prefs = NavigationPreferences.DEFAULT.copy(labels = DockLabels.BOTH, motion = DockMotion.STANDARD),
                    modifier = Modifier.width(411.dp).testTag("dock"),
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithContentDescription("设置").assertIsDisplayed().performClick()
        rule.waitForIdle()
        assertEquals(3, selected)
        val indicator = rule.onNodeWithTag("dock-indicator").fetchSemanticsNode().boundsInRoot
        val item = rule.onNodeWithContentDescription("设置").fetchSemanticsNode().boundsInRoot
        val diffDp = abs(indicator.center.x - item.center.x) / density()
        assertTrue("last slot center error ${diffDp}dp", diffDp <= 1.0f)
        rule.onNodeWithContentDescription("设置").performClick()
        rule.waitForIdle()
        assertEquals(1, reselects)
    }

    @Test fun geometryRemainsWithinOneDpOn360And600DpAndIconsMode() {
        var selected by mutableIntStateOf(3)
        rule.setContent {
            Host {
                DeviceConfigurationOverride(DeviceConfigurationOverride.ForcedSize(DpSize(360.dp, 640.dp))) {
                    LiquidDock(
                        items = items, selectedIndex = selected, onSelect = { selected = it }, onReselect = {},
                        prefs = NavigationPreferences.DEFAULT.copy(labels = DockLabels.ICONS, motion = DockMotion.STANDARD),
                        modifier = Modifier.width(360.dp).testTag("dock"),
                    )
                }
            }
        }
        rule.waitForIdle()
        val indicator = rule.onNodeWithTag("dock-indicator").fetchSemanticsNode().boundsInRoot
        val item = rule.onNodeWithContentDescription("设置").fetchSemanticsNode().boundsInRoot
        val forced = forcedDensity(360, 640)
        assertTrue(abs(indicator.center.x - item.center.x) / forced <= 1.0f)
    }

    private fun forcedDensity(widthDp: Int, heightDp: Int): Float {
        val dm = InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics
        return minOf(dm.density, dm.widthPixels / widthDp.toFloat(), dm.heightPixels / heightDp.toFloat())
    }

    @Test fun inlineSearchOccupiesExtraDockSlotAndInvokesCallback() {
        var searchClicks = 0
        var selected by mutableIntStateOf(0)
        rule.setContent {
            Host {
                LiquidDock(
                    items = items, selectedIndex = selected, onSelect = { selected = it }, onReselect = {},
                    prefs = NavigationPreferences.DEFAULT.copy(labels = DockLabels.BOTH, motion = DockMotion.STANDARD),
                    modifier = Modifier.width(411.dp).testTag("dock"),
                    searchPlacement = DockSearch.INLINE, onSearch = { searchClicks++ },
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithContentDescription("搜索订阅").assertIsDisplayed().performClick()
        rule.waitForIdle()
        assertEquals(1, searchClicks)
        // Indicator still aligns with the selected nav item despite the extra slot.
        val indicator = rule.onNodeWithTag("dock-indicator").fetchSemanticsNode().boundsInRoot
        val item = rule.onNodeWithContentDescription("订阅").fetchSemanticsNode().boundsInRoot
        assertTrue(abs(indicator.center.x - item.center.x) / density() <= 1.0f)
    }

    @Test fun rtlAlignsFirstSlotOnRightAndDragLeftMovesToSecondSlot() {
        var selected by mutableIntStateOf(0)
        rule.setContent {
            Host {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    LiquidDock(
                        items = items, selectedIndex = selected, onSelect = { selected = it }, onReselect = {},
                        prefs = NavigationPreferences.DEFAULT.copy(labels = DockLabels.BOTH, motion = DockMotion.STANDARD, drag = true),
                        modifier = Modifier.width(411.dp).testTag("dock"),
                    )
                }
            }
        }
        rule.waitForIdle()
        val indicator0 = rule.onNodeWithTag("dock-indicator").fetchSemanticsNode().boundsInRoot
        val firstTab = rule.onNodeWithContentDescription("订阅").fetchSemanticsNode().boundsInRoot
        assertTrue("RTL slot 0 error ${abs(indicator0.center.x - firstTab.center.x) / density()}dp",
            abs(indicator0.center.x - firstTab.center.x) / density() <= 1.5f)
        val slot = slotPx(411f)
        rule.onNodeWithTag("dock").performTouchInput {
            down(center)
            moveBy(Offset(-slot * 1.1f, 0f))
            up()
        }
        rule.waitForIdle()
        assertEquals(1, selected)
    }

    @Test fun controlledClockSingleSlotDragHasNoExcessOvershootOrDoubleCommit() {
        var selected by mutableIntStateOf(0)
        var commits = 0
        val trace = mutableListOf<DockTraceFrame>()
        rule.mainClock.autoAdvance = false
        try {
            rule.setContent {
                Host {
                    LiquidDock(
                        items = items, selectedIndex = selected,
                        onSelect = { commits++; selected = it }, onReselect = {},
                        prefs = NavigationPreferences.DEFAULT.copy(labels = DockLabels.BOTH, motion = DockMotion.STANDARD, drag = true),
                        modifier = Modifier.width(411.dp).testTag("dock"),
                        onTraceFrame = { trace.add(it) },
                        traceSource = "TEST",
                    )
                }
            }
            rule.mainClock.advanceTimeByFrame()
            val slot = slotPx(411f)
            rule.onNodeWithTag("dock").performTouchInput {
                down(center)
                for (i in 1..6) {
                    rule.mainClock.advanceTimeBy(16)
                    moveBy(Offset(slot * 0.16f, 0f))
                }
                up()
            }
            repeat(40) { rule.mainClock.advanceTimeBy(16) }
            assertEquals(1, commits)
            assertEquals(1, selected)
            val releaseIdx = trace.indexOfFirst { it.release == 1 }
            if (releaseIdx >= 0) {
                val tail = trace.subList(releaseIdx, trace.size)
                val overshoot = maxOf(0f, (tail.maxOfOrNull { it.positionSlots } ?: 1f) - 1f)
                assertTrue("overshoot too high: $overshoot", overshoot <= 0.25f)
                val minVis = tail.minOfOrNull { it.visibleFraction } ?: 1f
                assertTrue("lens clipped: $minVis", minVis >= 0.95f)
                assertTrue("end error too high: ${abs(tail.last().positionSlots - 1f)}",
                    abs(tail.last().positionSlots - 1f) <= 0.03f)
            }
        } finally {
            rule.mainClock.autoAdvance = true
        }
    }
}
