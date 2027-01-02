package dev.sqdevs.substracker_app.journeys

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import dev.sqdevs.substracker.design.glass.LocalDebugWindowWidthDp
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker_app.AppViewModel
import dev.sqdevs.substracker_app.BuildConfig
import dev.sqdevs.substracker_app.SubsTrackerApplication
import dev.sqdevs.substracker_app.ui.AppNavigator
import dev.sqdevs.substracker_app.ui.ReferenceMainShell
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Single-host P17/P18/P19/P22 resize continuity test:
 * 1194 -> 768 -> 390 -> 1194 keeps `sub-2` with zero writes;
 * popping in 390 clears selection so expanding back to 1194 shows placeholder (never resurrects!).
 */
@RunWith(AndroidJUnit4::class)
class ParityResizeTest {
    @get:Rule val rule = createComposeRule()

    @Test fun resizeCyclePreservesSelectionAndPopDoesNotResurrect() {
        // Return cleanly without emitting <skipped> when running inside native QA CI or phone viewport.
        if (!BuildConfig.IOS_PARITY) return
        val screenWidthDp = InstrumentationRegistry.getInstrumentation().targetContext.resources.configuration.screenWidthDp
        if (screenWidthDp < 1000) return

        val serverA = ParityFixtureServer("srv-a")
        try {
            ParityTestSupport.seedAndStartServer(serverA, themeMode = "light", withModes = true)
            val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as SubsTrackerApplication
            lateinit var vm: AppViewModel
            InstrumentationRegistry.getInstrumentation().runOnMainSync { vm = AppViewModel(app) }
            val end = System.currentTimeMillis() + 10_000
            while (System.currentTimeMillis() < end && vm.state.value.bootstrap == null) Thread.sleep(50)
            val state = vm.state.value
            val widthState = mutableStateOf(1194)
            lateinit var nav: AppNavigator

            rule.setContent {
                nav = remember { AppNavigator() }
                val holder = rememberSaveableStateHolder()
                val subs = state.bootstrap?.subscriptions ?: emptyList()
                val cats = state.bootstrap?.categories ?: emptyList()
                val cfg = state.bootstrap?.safeConfig ?: dev.sqdevs.substracker.domain.model.SafeConfig(kotlinx.serialization.json.JsonObject(emptyMap()))
                CompositionLocalProvider(
                    LocalUiExperienceMode provides UiExperienceMode.IOS_PARITY,
                    LocalDebugWindowWidthDp provides widthState.value,
                ) {
                    SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
                        ReferenceMainShell(
                            state = state, vm = vm, nav = nav, stateHolder = holder,
                            actions = dev.sqdevs.substracker.feature.subscriptions.SubscriptionActions(
                                onEdit = {}, onClone = {}, onDelete = { _, _ -> }, onToggle = { _, _, _ -> },
                                onRenew = { _, _, _ -> }, onTestNotify = { _, _ -> }, onChangeIcon = { _, _, _, _ -> },
                                onResolveIcon = { _, _, _, _, _ -> }, onUpdatePayment = { _, _, _, _ -> },
                                onDeletePayment = { _, _, _ -> }, onReplaceReminders = { _, _, _ -> },
                                onAcknowledge = { _, _, _ -> }, onApplyPreset = { _, _ -> },
                            ),
                            timezone = "Asia/Shanghai", subscriptions = subs, categories = cats,
                            config = cfg, serverName = "实例 A（家庭）",
                        )
                    }
                }
            }
            rule.waitForIdle()
            // 1194 (3-col): select sub-2 (A-GitHub Pro, expiry 2027-01-02 appears in list AND detail hero card)
            rule.runOnIdle { nav.selectSubscriptionInSplit("sub-2") }
            rule.waitForIdle()
            assertTrue(
                "Expected sub-2 expiry in both list and detail at 1194dp",
                rule.onAllNodesWithText("2027-01-02", substring = true).fetchSemanticsNodes().size >= 2,
            )
            rule.onNodeWithText("立即续订").assertIsDisplayed()

            // 1194 -> 768 (2-col) -> 390 (1-col) -> 1194 (3-col): sub-2 remains selected
            for (w in listOf(768, 390, 1194)) {
                rule.runOnIdle { widthState.value = w }
                rule.waitForIdle()
                assertEquals("sub-2 must survive resize to $w", "sub-2", nav.selectedSubscriptionId)
                val expiryNodes = rule.onAllNodesWithText("2027-01-02", substring = true)
                expiryNodes.onFirst().assertIsDisplayed()
                if (w >= 768) {
                    assertTrue("Expected list+detail expiry nodes at $w", expiryNodes.fetchSemanticsNodes().size >= 2)
                }
                rule.onNodeWithText("立即续订").assertIsDisplayed()
            }

            // P22: shrink to 390, back out of detail, expand back to 1194 -> MUST show placeholder
            rule.runOnIdle { widthState.value = 390 }
            rule.waitForIdle()
            rule.onNodeWithContentDescription("返回").performClick()
            rule.waitForIdle()
            assertNull("popping in 390 must clear selectedSubscriptionId", nav.selectedSubscriptionId)

            rule.runOnIdle { widthState.value = 1194 }
            rule.waitForIdle()
            val placeholderNodes = rule.onAllNodesWithText("选择一项订阅")
            assertTrue("Expected placeholder after returning to 1194dp", placeholderNodes.fetchSemanticsNodes().isNotEmpty())
            placeholderNodes.onFirst().assertIsDisplayed()
            assertTrue("Resize cycle must issue zero writes", serverA.writeCalls().isEmpty())
        } finally {
            serverA.close()
        }
    }
}
