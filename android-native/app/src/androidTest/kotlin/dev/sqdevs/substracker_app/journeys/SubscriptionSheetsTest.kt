package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.feature.subscriptions.IconPickerSheet
import dev.sqdevs.substracker.feature.subscriptions.RenewRequest
import dev.sqdevs.substracker.feature.subscriptions.RenewSheet
import top.yukonga.miuix.kmp.basic.Scaffold
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Rule
import org.junit.Test

/**
 * These tests always use real pointer input (`performClick`) and assert that the pinned
 * bottom-sheet action is actually displayed, enabled and clickable. They are deliberately
 * configuration-agnostic so the same class can be executed on:
 *  - 1080x1920 @420dpi (411x731dp), the CI pixel_2 profile
 *  - a narrow compact profile (e.g. 720x1280 @320dpi -> 360x640dp)
 *  - 2x font scale (compact and regular profiles)
 * The CI compact/2x stages mutate wm size/density/font_scale via adb and run this class again.
 */
class SubscriptionSheetsTest {
    @get:Rule val rule = createComposeRule()

    private val sub = Subscription(
        id = "sub-sheet", name = "Netflix 家庭组", subscriptionMode = "cycle", customType = "流媒体",
        category = "影音", expiryDate = LocalDate.now(ZoneId.of("Asia/Shanghai")).plusDays(3).toString(),
        periodValue = 1, periodUnit = "month", amount = 68.0, currency = "CNY", isActive = true, revision = 3,
    )

    @Composable
    private fun Host(content: @Composable () -> Unit) {
        SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
            Scaffold(
                modifier = Modifier.fillMaxSize(), containerColor = Color.Transparent,
                contentWindowInsets = WindowInsets(0, 0, 0, 0),
            ) { _ -> content() }
        }
    }

    /** Real touch: asserts the pinned footer button is on screen and clickable before tapping. */
    private fun clickButton(text: String) {
        val button = rule.onNodeWithText(text)
        button.assertIsDisplayed()
        button.assertHasClickAction()
        button.assertIsEnabled()
        button.performClick()
    }

    @Test fun iconPickerAppliesSymbolAndCharacterChoices() {
        var applied: SubscriptionIconPreference? = null
        rule.setContent {
            Host { IconPickerSheet(sub = sub, onDismiss = {}, onApply = { applied = it }) }
        }
        rule.waitForIdle()
        rule.onNodeWithText("订阅图标 · Netflix 家庭组").assertIsDisplayed()
        rule.onNodeWithText("自动匹配 · play").assertIsDisplayed()

        val symbolChip = rule.onNodeWithText("图标").performScrollTo()
        symbolChip.assertIsDisplayed()
        symbolChip.performClick()
        rule.waitForIdle()
        rule.onNodeWithText("搜索图标").performScrollTo().assertIsDisplayed()
        rule.onNodeWithTag("icon-grid").performScrollTo()
        rule.onNodeWithTag("icon-grid").performScrollToNode(hasContentDescription("阅读"))
        rule.onNodeWithContentDescription("阅读").assertIsDisplayed().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("手动图标 · book").performScrollTo().assertIsDisplayed()
        // The action footer must remain pinned and touchable regardless of grid height/font scale.
        clickButton("完成")
        rule.waitForIdle()
        assertNotNull(applied)
        assertEquals("symbol", applied!!.mode)
        assertEquals("book", applied!!.value)
    }

    @Test fun iconPickerCharacterValidationAndRealTouchAction() {
        var applied: SubscriptionIconPreference? = null
        rule.setContent {
            Host { IconPickerSheet(sub = sub, onDismiss = {}, onApply = { applied = it }) }
        }
        rule.waitForIdle()
        val characterChip = rule.onNodeWithText("字符").performScrollTo()
        characterChip.assertIsDisplayed()
        characterChip.performClick()
        rule.waitForIdle()
        val fields = rule.onAllNodes(hasSetTextAction())
        fields[0].performScrollTo().performTextInput("云")
        rule.waitForIdle()
        clickButton("完成")
        rule.waitForIdle()
        assertEquals("character", applied?.mode)
        assertEquals("云", applied?.value)
    }

    @Test fun renewSheetRejectsInvalidMultiplierThenSubmitsWithRealTouch() {
        var request: RenewRequest? = null
        rule.setContent {
            Host { RenewSheet(sub = sub, timezone = "Asia/Shanghai", onDismiss = {}, onSubmit = { request = it }) }
        }
        rule.waitForIdle()
        rule.onNodeWithText("续订 · Netflix 家庭组").assertIsDisplayed()
        rule.onNodeWithText("当前截止：${sub.expiryLabel} · 每月").assertIsDisplayed()
        val fields = rule.onAllNodes(hasSetTextAction())
        fields[1].performScrollTo().performClick()
        fields[1].performTextClearance()
        fields[1].performTextInput("0")
        fields[2].performScrollTo().performClick()
        fields[2].performTextClearance()
        fields[2].performTextInput("12+8")
        rule.waitForIdle()
        // Validation error expands the scrollable body, but the footer button must stay visible.
        clickButton("确认续订")
        rule.waitForIdle()
        assertEquals(null, request)
        rule.onNodeWithText("周期倍数需为 1–120 的整数").performScrollTo().assertIsDisplayed()

        fields[1].performScrollTo().performClick()
        fields[1].performTextClearance()
        fields[1].performTextInput("2")
        rule.waitForIdle()
        clickButton("确认续订")
        rule.waitForIdle()
        assertNotNull(request)
        assertEquals(2, request!!.multiplier)
        assertEquals(20.0, request!!.amount ?: -1.0, 0.0001)
    }
}
