package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionFormScreen
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import top.yukonga.miuix.kmp.basic.Scaffold

class DeleteConfirmJourneyTest {
    @get:Rule val rule = createComposeRule()

    private val capability = SubscriptionModesCapability(automationReady = true)
    private val chrome = ShellChrome(glassEnabled = false, reduceMotion = true)

    @Composable
    private fun Host(content: @Composable () -> Unit) {
        SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
            Scaffold(
                modifier = Modifier.fillMaxSize(), containerColor = Color.Transparent,
                contentWindowInsets = WindowInsets(0, 0, 0, 0),
            ) { _ -> content() }
        }
    }

    @Test fun createOnceDeleteRequiresRealRiskDialogBeforeSendingDeleteConfirmed() {
        var payload: JsonObject? = null
        rule.setContent {
            Host {
                SubscriptionFormScreen(
                    editingId = null, existing = null, cloneSource = null, categories = listOf("影音"),
                    timezone = "Asia/Shanghai", capability = capability, chrome = chrome,
                    onBack = {}, onSaved = { _, _ -> },
                    onCreate = { p, _, _ -> payload = p },
                    onUpdate = { _, _, _, _, _ -> }, onCreateCategory = { _, _ -> },
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("一次性").performScrollTo().performClick()
        rule.waitForIdle()
        val fields = rule.onAllNodes(hasSetTextAction())
        fields[0].performScrollTo().performTextInput("一次性测试")
        fields[2].performScrollTo().performTextInput("2027-12-31")
        rule.onNodeWithText("自动删除（7 天回收站）").performScrollTo().performClick()
        rule.waitForIdle()

        // Must show real risk dialog; no request issued yet.
        rule.onNodeWithText("创建订阅").performScrollTo().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("到期后移入回收站？").assertIsDisplayed()
        assertNull("payload must not be sent before confirmation", payload)

        rule.onNodeWithText("取消").performClick()
        rule.waitForIdle()
        assertNull(payload)
        rule.onNodeWithText("到期后移入回收站？").assertDoesNotExist()

        rule.onNodeWithText("创建订阅").performScrollTo().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("到期后移入回收站？").assertIsDisplayed()
        rule.onNodeWithText("确认自动删除").performClick()
        rule.waitForIdle()
        assertNotNull(payload)
        assertTrue(payload!!["deleteConfirmed"]?.jsonPrimitive?.booleanOrNull == true)
        assertEquals("delete", payload!!["expiryAction"]?.jsonPrimitive?.content)
        assertEquals(7, payload!!["retentionDays"]?.jsonPrimitive?.intOrNull)
        assertEquals("once", payload!!["subscriptionMode"]?.jsonPrimitive?.content)
    }

    @Test fun editRecomputesConfirmationWhenExpiryAdvancesAndNeverSendsUnconditionalTrue() {
        val existing = Subscription(
            id = "sub-once", name = "流量券", subscriptionMode = "once", category = "影音",
            expiryDate = "2099-12-31", expiryDay = "2099-12-31", expiryAction = "delete",
            isActive = true, amount = 10.0, currency = "CNY", revision = 3,
        )
        val updates = mutableListOf<JsonObject>()
        rule.setContent {
            Host {
                SubscriptionFormScreen(
                    editingId = existing.id, existing = existing, cloneSource = null, categories = listOf("影音"),
                    timezone = "Asia/Shanghai", capability = capability, chrome = chrome,
                    onBack = {}, onSaved = { _, _ -> },
                    onCreate = { _, _, _ -> },
                    onUpdate = { _, body, _, _, cb ->
                        if (body != null) updates += body
                        cb(true, existing, null)
                    },
                    onCreateCategory = { _, _ -> },
                )
            }
        }
        rule.waitForIdle()
        val fields = rule.onAllNodes(hasSetTextAction())
        // Change a non-risk field only: unchanged once(delete) should not require reconfirmation
        // and must omit deleteConfirmed entirely.
        fields[0].performScrollTo().performTextClearance()
        fields[0].performTextInput("流量券改名")
        rule.onNodeWithText("保存修改").performScrollTo().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("到期后移入回收站？").assertDoesNotExist()
        assertEquals(1, updates.size)
        assertFalse("unchanged edit must not send deleteConfirmed", updates.last().containsKey("deleteConfirmed"))

        // Moving expiry earlier (提前到期) forces a fresh risk confirmation.
        fields[2].performScrollTo().performTextClearance()
        fields[2].performTextInput("2099-12-30")
        rule.onNodeWithText("保存修改").performScrollTo().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("到期后移入回收站？").assertIsDisplayed()
        assertEquals(1, updates.size)
        rule.onNodeWithText("确认自动删除").performClick()
        rule.waitForIdle()
        assertEquals(2, updates.size)
        assertTrue(updates.last()["deleteConfirmed"]?.jsonPrimitive?.booleanOrNull == true)
        assertEquals("2099-12-30", updates.last()["expiryDate"]?.jsonPrimitive?.content)
    }
}
