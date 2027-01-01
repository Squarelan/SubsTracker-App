package dev.sqdevs.substracker_app.journeys

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.feature.auth.LoginScreen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class AuthJourneyTest {
    @get:Rule val rule = createComposeRule()

    @Test fun loginFormEditsAndRejectsEmptySubmit() {
        var submitted = 0
        var cancelClicked = false
        rule.setContent {
            SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
                LoginScreen(
                    profiles = emptyList(), prefillName = "", prefillBaseUrl = "", prefillUsername = "",
                    busy = false, error = null, canCancel = true, hasOfflineCache = false, editingProfileId = null,
                    onLogin = { _, _, _, _, _ -> submitted++ },
                    onCancel = { cancelClicked = true },
                    onSwitchProfile = {}, onEditProfile = {}, onRemoveProfile = {},
                    onRenameProfile = { _, _ -> }, onOfflineCache = {},
                )
            }
        }
        rule.onNodeWithText("取消").assertIsDisplayed().performClick()
        assertTrue(cancelClicked)
        rule.onNodeWithText("登录").performClick()
        assertTrue(rule.onAllNodesWithText("请输入服务器地址").fetchSemanticsNodes().isNotEmpty())
        assertEquals(0, submitted)

        val fields = rule.onAllNodes(hasSetTextAction())
        fields[0].performTextInput("https://subs.example.test")
        fields[1].performTextInput("Home")
        fields[2].performTextInput("admin")
        fields[3].performTextInput("secret123")
        rule.onNodeWithText("登录").performClick()
        rule.waitForIdle()
        assertEquals(1, submitted)
    }

    @Test fun emptySubmitNeverCallsNetwork() {
        var submitted = 0
        rule.setContent {
            SubsTrackerTheme(AppThemePreset.CLASSIC_BLUE_BLACK, "dark") {
                LoginScreen(
                    profiles = emptyList(), prefillName = "", prefillBaseUrl = "", prefillUsername = "",
                    busy = false, error = null, canCancel = false, hasOfflineCache = true, editingProfileId = null,
                    onLogin = { _, _, _, _, _ -> submitted++ }, onCancel = {},
                    onSwitchProfile = {}, onEditProfile = {}, onRemoveProfile = {},
                    onRenameProfile = { _, _ -> }, onOfflineCache = {},
                )
            }
        }
        rule.onNodeWithText("登录").performClick()
        assertTrue(rule.onAllNodesWithText("请输入服务器地址").fetchSemanticsNodes().isNotEmpty())
        rule.onNodeWithText("离线查看上次缓存").assertIsDisplayed()
        assertFalse(submitted > 0)
    }
}
