package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionActions
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionsScreen
import top.yukonga.miuix.kmp.basic.Scaffold
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class SubscriptionListTest {
    @get:Rule val rule = createComposeRule()

    private val zone = "Asia/Shanghai"
    private fun date(days: Long): String = LocalDate.now(ZoneId.of(zone)).plusDays(days).toString()

    private fun sub(id: String, name: String, days: Long, active: Boolean = true, category: String = "影音", amount: Double = 10.0) =
        Subscription(
            id = id, name = name, subscriptionMode = "cycle", customType = "流媒体", category = category,
            expiryDate = date(days), periodValue = 1, periodUnit = "month", amount = amount,
            currency = "CNY", isActive = active, autoRenew = active, revision = 1,
        )

    private fun sample(): List<Subscription> = listOf(
        sub("sub-soon", "即将到期", 3, category = "影音", amount = 68.0),
        sub("sub-overdue", "已逾期订阅", -2, category = "网络", amount = 45.0),
        sub("sub-off", "停用订阅", 20, active = false, category = "工具", amount = 10.0),
        sub("sub-netflix", "Netflix 家庭组", 30, category = "影音", amount = 28.0),
    )

    private fun noopActions(deleted: MutableList<String> = mutableListOf()): SubscriptionActions = SubscriptionActions(
        onEdit = {}, onClone = {}, onDelete = { s, done -> deleted += s.id; done(true, null) },
        onToggle = { _, _, done -> done(true, null) }, onRenew = { _, _, done -> done(true, null) },
        onTestNotify = { _, done -> done(true, null) }, onChangeIcon = { _, _, _, done -> done(true, null) },
        onResolveIcon = { _, _, _, _, done -> done(true, null) }, onUpdatePayment = { _, _, _, done -> done(true, null) },
        onDeletePayment = { _, _, done -> done(true, null) }, onReplaceReminders = { _, _, done -> done(true, null, null) },
        onAcknowledge = { _, _, done -> done(true, null) }, onApplyPreset = { _, done -> done(true, null) },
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

    @Test fun quickFiltersSearchAndRowTapAreDeterministic() {
        val subs = sample()
        var opened: String? = null
        rule.setContent {
            Host {
                SubscriptionsScreen(
                    subscriptions = subs, categories = listOf("影音", "网络", "工具"),
                    timezone = zone, serverName = "Test", lastSyncAt = null, syncing = false, offline = false,
                    syncError = null, chrome = ShellChrome(glassEnabled = false, reduceMotion = true),
                    actions = noopActions(), onRefresh = {}, onAdd = {}, onOpen = { opened = it },
                    onOpenServers = {}, onOpenHistory = {},
                )
            }
        }
        rule.waitForIdle()
        // I05: list defaults to active subscriptions; the quick bar exposes ACTIVE/SOON/OVERDUE/INACTIVE.
        rule.onNodeWithText("即将到期").assertIsDisplayed()
        rule.onNodeWithText("已逾期订阅").assertIsDisplayed()
        rule.onNodeWithText("Netflix 家庭组").assertIsDisplayed()
        rule.onNodeWithText("停用订阅").assertDoesNotExist()
        rule.onNodeWithText("全部").assertDoesNotExist()

        rule.onNodeWithText("已停用").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("停用订阅").assertIsDisplayed()
        rule.onNodeWithText("即将到期").assertDoesNotExist()

        rule.onNodeWithText("7 天内").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("即将到期").assertIsDisplayed()
        rule.onNodeWithText("已逾期订阅").assertDoesNotExist()
        rule.onNodeWithText("停用订阅").assertDoesNotExist()

        rule.onNodeWithText("已逾期").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("已逾期订阅").assertIsDisplayed()
        rule.onNodeWithText("即将到期").assertDoesNotExist()

        rule.onNodeWithText("活跃").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("Netflix 家庭组").assertIsDisplayed()
        rule.onNodeWithText("停用订阅").assertDoesNotExist()
        rule.onNode(hasSetTextAction()).performTextInput("Netflix")
        rule.waitForIdle()
        rule.onNodeWithText("Netflix 家庭组").assertIsDisplayed()
        rule.onNodeWithText("即将到期").assertDoesNotExist()
        rule.onNodeWithContentDescription("清空搜索").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("即将到期").assertIsDisplayed()

        rule.onNodeWithText("即将到期").performClick()
        assertEquals("sub-soon", opened)
    }

    @Test fun filterSheetIncludeAllRevealsInactiveAndResetReturnsToActive() {
        val subs = sample()
        rule.setContent {
            Host {
                SubscriptionsScreen(
                    subscriptions = subs, categories = listOf("影音", "网络", "工具"),
                    timezone = zone, serverName = "Test", lastSyncAt = null, syncing = false, offline = false,
                    syncError = null, chrome = ShellChrome(glassEnabled = false, reduceMotion = true),
                    actions = noopActions(), onRefresh = {}, onAdd = {}, onOpen = {},
                    onOpenServers = {}, onOpenHistory = {},
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("停用订阅").assertDoesNotExist()
        rule.onNodeWithContentDescription("筛选").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("状态范围").assertIsDisplayed()
        rule.onNodeWithText("全部（含已停用）").performClick()
        rule.onNodeWithText("应用（全部）").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("停用订阅").assertIsDisplayed()
        rule.onNodeWithText("Netflix 家庭组").assertIsDisplayed()
        // Filter reset returns to active-only scope.
        rule.onNodeWithContentDescription("筛选").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("活跃/临期快捷栏").performClick()
        rule.onNodeWithText("应用（快捷筛选）").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("停用订阅").assertDoesNotExist()
    }

    @Test fun deleteSheetRequiresConfirmAndCancelDoesNothing() {
        val deleted = mutableListOf<String>()
        val subs = sample()
        rule.setContent {
            Host {
                SubscriptionsScreen(
                    subscriptions = subs, categories = listOf("影音", "网络", "工具"),
                    timezone = zone, serverName = "Test", lastSyncAt = null, syncing = false, offline = false,
                    syncError = null, chrome = ShellChrome(glassEnabled = false, reduceMotion = true),
                    actions = noopActions(deleted), onRefresh = {}, onAdd = {}, onOpen = {},
                    onOpenServers = {}, onOpenHistory = {},
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithContentDescription("更多操作：Netflix 家庭组").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("删除订阅").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("确定删除此订阅？").assertIsDisplayed()
        rule.onNodeWithText("取消").performClick()
        rule.waitForIdle()
        assertTrue(deleted.isEmpty())
        rule.onNodeWithText("确定删除此订阅？").assertDoesNotExist()

        rule.onNodeWithContentDescription("更多操作：Netflix 家庭组").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("删除订阅").performClick()
        rule.waitForIdle()
        // Swipe rows also expose a hidden "删除" action, so pick the dialog's last confirm button.
        rule.onAllNodesWithText("删除").onLast().performClick()
        rule.waitForIdle()
        assertEquals(listOf("sub-netflix"), deleted)
    }
}
