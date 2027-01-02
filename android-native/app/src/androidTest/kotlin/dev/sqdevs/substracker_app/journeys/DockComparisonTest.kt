package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker_app.ui.DockComparisonHost
import dev.sqdevs.substracker_app.ui.QaDemoFixtures
import dev.sqdevs.substracker_app.ui.Variant
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DockComparisonTest {
    @get:Rule val rule = createComposeRule()

    @Test fun switchingVariantsPreservesListIndexOffsetAndSelectedId() {
        var capturedState: androidx.compose.foundation.lazy.LazyListState? = null
        rule.setContent {
            val state = rememberLazyListState()
            capturedState = state
            LaunchedEffect(Unit) {
                state.scrollToItem(index = 6, scrollOffset = 42)
            }
            DockComparisonHost(initialVariant = Variant.P6, listState = state)
        }
        rule.waitForIdle()
        val initialIndex = capturedState!!.firstVisibleItemIndex
        val initialOffset = capturedState!!.firstVisibleItemScrollOffset
        assertEquals(32, QaDemoFixtures.subscriptions(32).size)

        rule.onNodeWithTag("qa-status").assertIsDisplayed().assertTextContains("选中 qa-demo-1", substring = true)
        for (tag in listOf("qa-variant-motion", "qa-variant-glass", "qa-variant-p6")) {
            rule.onNodeWithTag(tag).performClick()
            rule.waitForIdle()
            assertEquals("index changed after $tag", initialIndex, capturedState!!.firstVisibleItemIndex)
            assertEquals("offset changed after $tag", initialOffset, capturedState!!.firstVisibleItemScrollOffset)
            rule.onNodeWithTag("qa-status").assertTextContains("选中 qa-demo-1", substring = true)
        }
    }
}
