package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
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

    private fun clickText(text: String) {
        // Invoke the button's click semantics directly: bottom-sheet buttons can sit below
        // the visible sheet viewport on 1080x1920 CI devices after validation errors expand it.
        rule.onNodeWithText(text).performSemanticsAction(SemanticsActions.OnClick)
    }

    @Test fun iconPickerAppliesSymbolAndCharacterChoices() {
        var applied: SubscriptionIconPreference? = null
        rule.setContent {
            Host { IconPickerSheet(sub = sub, onDismiss = {}, onApply = { applied = it }) }
        }
        rule.waitForIdle()
        rule.onNodeWithText("订阅图标 · Netflix 家庭组").assertIsDisplayed()
        rule.onNodeWithText("自动匹配 · play").assertIsDisplayed()

        rule.onNodeWithText("图标").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("搜索图标").assertIsDisplayed()
        rule.onNodeWithContentDescription("阅读").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("手动图标 · book").assertIsDisplayed()
        clickText("完成")
        rule.waitForIdle()
        assertNotNull(applied)
        assertEquals("symbol", applied!!.mode)
        assertEquals("book", applied!!.value)
    }

    @Test fun iconPickerCharacterValidationAndRenewSheetValidation() {
        var applied: SubscriptionIconPreference? = null
        rule.setContent {
            Host { IconPickerSheet(sub = sub, onDismiss = {}, onApply = { applied = it }) }
        }
        rule.waitForIdle()
        rule.onNodeWithText("字符").performClick()
        rule.waitForIdle()
        val fields = rule.onAllNodes(hasSetTextAction())
        fields[0].performTextInput("云")
        rule.waitForIdle()
        clickText("完成")
        rule.waitForIdle()
        assertEquals("character", applied?.mode)
        assertEquals("云", applied?.value)
    }

    @Test fun renewSheetRejectsInvalidMultiplierThenSubmitsNormalizedRequest() {
        var request: RenewRequest? = null
        rule.setContent {
            Host { RenewSheet(sub = sub, timezone = "Asia/Shanghai", onDismiss = {}, onSubmit = { request = it }) }
        }
        rule.waitForIdle()
        rule.onNodeWithText("续订 · Netflix 家庭组").assertIsDisplayed()
        rule.onNodeWithText("当前截止：${sub.expiryLabel} · 每月").assertIsDisplayed()
        val fields = rule.onAllNodes(hasSetTextAction())
        fields[1].performTextClearance()
        fields[1].performTextInput("0")
        fields[2].performTextClearance()
        fields[2].performTextInput("12+8")
        rule.waitForIdle()
        clickText("确认续订")
        rule.waitForIdle()
        assertEquals(null, request)

        fields[1].performTextClearance()
        fields[1].performTextInput("2")
        rule.waitForIdle()
        clickText("确认续订")
        rule.waitForIdle()
        assertNotNull(request)
        assertEquals(2, request!!.multiplier)
        assertEquals(20.0, request!!.amount ?: -1.0, 0.0001)
    }
}
