package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.feature.auth.LoginScreen
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionActions
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionFormScreen
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionsScreen
import dev.sqdevs.substracker.feature.subscriptions.DatePickerDialog
import dev.sqdevs.substracker.feature.subscriptions.SubscriptionHistoryScreen
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.model.SubscriptionHistoryPage
import dev.sqdevs.substracker.domain.logic.LunarCalendar
import top.yukonga.miuix.kmp.basic.Scaffold
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class Preview5BehaviorTest {
    @get:Rule val rule = createComposeRule()
    private val zone = "Asia/Shanghai"

    @Composable
    private fun Host(content: @Composable () -> Unit) {
        SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
            Scaffold(
                modifier = Modifier.fillMaxSize(), containerColor = Color.Transparent,
                contentWindowInsets = WindowInsets(0, 0, 0, 0),
            ) { _ -> content() }
        }
    }

    // A01: editing the same instance + empty password is a zero-network rename; typing a
    // password (or changing identity) authenticates through onLogin with editingProfileId.
    @Test fun loginEditSplitsRenameFromRelogin() {
        val profile = ServerProfile(id = "p1", name = "旧名称", baseUrl = "https://subs.example.test", username = "admin")
        var renames = mutableListOf<Pair<String, String>>()
        var logins = mutableListOf<Triple<String, String, String?>>()
        rule.setContent {
            Host {
                LoginScreen(
                    profiles = listOf(profile), prefillName = profile.name,
                    prefillBaseUrl = profile.baseUrl, prefillUsername = profile.username,
                    busy = false, error = null, canCancel = true, hasOfflineCache = false, editingProfileId = "p1",
                    onLogin = { _, baseUrl, username, password, editing -> logins += Triple(baseUrl, username, editing) },
                    onCancel = {}, onSwitchProfile = {}, onEditProfile = {}, onRemoveProfile = {},
                    onRenameProfile = { id, name -> renames += id to name }, onOfflineCache = {},
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("保存名称").assertIsDisplayed()
        rule.onNodeWithText("保存名称").performClick()
        rule.waitForIdle()
        assertEquals(listOf("p1" to "旧名称"), renames)
        assertTrue(logins.isEmpty())

        val password = rule.onAllNodes(hasSetTextAction())[3]
        password.performScrollTo().performTextInput("new-secret")
        rule.waitForIdle()
        rule.onNodeWithText("登录").performClick()
        rule.waitForIdle()
        assertEquals(1, logins.size)
        assertEquals(Triple("https://subs.example.test", "admin", "p1"), logins[0])
    }

    // A19: calculator keypad computes with exact decimal, cancel preserves the form value,
    // and division by zero cannot be applied.
    @Test fun calculatorKeypadComputesAndCancelKeepsFormAmount() {
        val existing = Subscription(
            id = "s1", name = "示例", subscriptionMode = "cycle", customType = "", category = "",
            expiryDate = LocalDate.now(ZoneId.of(zone)).plusDays(10).toString(), periodValue = 1,
            periodUnit = "month", amount = 12.0, currency = "CNY", isActive = true, autoRenew = true, revision = 1,
        )
        rule.setContent {
            Host {
                SubscriptionFormScreen(
                    editingId = "s1", existing = existing, cloneSource = null, categories = emptyList(),
                    timezone = zone, capability = null,
                    chrome = ShellChrome(glassEnabled = false, reduceMotion = true),
                    onBack = {}, onSaved = { _, _ -> },
                    onCreate = { _, _, _ -> }, onUpdate = { _, _, _, _, _ -> },
                    onCreateCategory = { _, _ -> }, serverId = "srv-a",
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithContentDescription("打开计算器").performScrollTo().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("金额计算器").assertIsDisplayed()
        listOf("C", "(", "1", "2", "+", "8", ")", "÷", "2").forEach { key ->
            rule.onAllNodesWithText(key).onLast().performClick()
            rule.waitForIdle()
        }
        rule.onNodeWithText("= 10.00").assertIsDisplayed()
        rule.onNodeWithText("使用结果").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("金额计算器").assertDoesNotExist()
        assertTrue(rule.onAllNodesWithText("10.00").fetchSemanticsNodes().isNotEmpty())

        // Cancel keeps original amount.
        rule.onNodeWithContentDescription("打开计算器").performScrollTo().performClick()
        rule.waitForIdle()
        listOf("C", "7", "+", "5").forEach { key ->
            rule.onAllNodesWithText(key).onLast().performClick()
            rule.waitForIdle()
        }
        rule.onNodeWithText("= 12.00").assertIsDisplayed()
        rule.onNodeWithText("取消").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("金额计算器").assertDoesNotExist()
        assertTrue(rule.onAllNodesWithText("10.00").fetchSemanticsNodes().isNotEmpty())

        // Division by zero shows an error and the apply button does not dismiss the dialog.
        rule.onNodeWithContentDescription("打开计算器").performScrollTo().performClick()
        rule.waitForIdle()
        listOf("C", "1", "÷", "0").forEach { key ->
            rule.onAllNodesWithText(key).onLast().performClick()
            rule.waitForIdle()
        }
        rule.onNodeWithText("使用结果").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("金额计算器").assertIsDisplayed()
    }

    private fun sampleSubs(): List<Subscription> = listOf(
        Subscription(
            id = "s1", name = "影音会员", subscriptionMode = "cycle", customType = "流媒体", category = "影音",
            expiryDate = LocalDate.now(ZoneId.of(zone)).plusDays(3).toString(), periodValue = 1,
            periodUnit = "month", amount = 20.0, currency = "CNY", isActive = true, autoRenew = true, revision = 1,
        ),
    )

    private fun noopActions(): SubscriptionActions = SubscriptionActions(
        onEdit = {}, onClone = {}, onDelete = { _, done -> done(true, null) },
        onToggle = { _, _, done -> done(true, null) }, onRenew = { _, _, done -> done(true, null) },
        onTestNotify = { _, done -> done(true, null) }, onChangeIcon = { _, _, _, done -> done(true, null) },
        onResolveIcon = { _, _, _, _, done -> done(true, null) }, onUpdatePayment = { _, _, _, done -> done(true, null) },
        onDeletePayment = { _, _, done -> done(true, null) }, onReplaceReminders = { _, _, done -> done(true, null, null) },
        onAcknowledge = { _, _, done -> done(true, null) }, onApplyPreset = { _, done -> done(true, null) },
    )

    private fun composeList(search: DockSearch): ShellChrome =
        ShellChrome(glassEnabled = false, reduceMotion = true, prefs = NavigationPreferences.DEFAULT.copy(search = search))

    @Test fun searchModeTopShowsTopFieldInlineShowsInlineFieldDetachedUsesHeaderSheet() {
        rule.setContent {
            Host {
                SubscriptionsScreen(
                    subscriptions = sampleSubs(), categories = listOf("影音"), timezone = zone,
                    serverName = "Test", lastSyncAt = null, syncing = false, offline = false, syncError = null,
                    chrome = composeList(DockSearch.TOP), actions = noopActions(), onRefresh = {},
                    onAdd = {}, onOpen = {}, onOpenServers = {}, onOpenHistory = {}, showDock = false,
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("搜索名称、类型、分类或备注").assertExists()
        rule.onNodeWithContentDescription("搜索").assertDoesNotExist()
    }

    @Test fun searchModeInlineOpensActiveSearchInsteadOfListField() {
        var tick by mutableIntStateOf(0)
        rule.setContent {
            Host {
                SubscriptionsScreen(
                    subscriptions = sampleSubs(), categories = listOf("影音"), timezone = zone,
                    serverName = "Test", lastSyncAt = null, syncing = false, offline = false, syncError = null,
                    chrome = composeList(DockSearch.INLINE), actions = noopActions(), onRefresh = {},
                    onAdd = {}, onOpen = {}, onOpenServers = {}, onOpenHistory = {}, showDock = false,
                    searchRequestTick = tick,
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("搜索名称、类型、分类或备注").assertDoesNotExist()
        tick = 1
        rule.waitForIdle()
        rule.onNodeWithText("搜索名称、类型、分类或备注").assertExists()
        rule.onNodeWithContentDescription("取消搜索").assertExists().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("搜索名称、类型、分类或备注").assertDoesNotExist()
    }

    @Test fun searchModeDetachedOpensActiveSearchWithoutHeaderButton() {
        var tick by mutableIntStateOf(0)
        rule.setContent {
            Host {
                SubscriptionsScreen(
                    subscriptions = sampleSubs(), categories = listOf("影音"), timezone = zone,
                    serverName = "Test", lastSyncAt = null, syncing = false, offline = false, syncError = null,
                    chrome = composeList(DockSearch.DETACHED), actions = noopActions(), onRefresh = {},
                    onAdd = {}, onOpen = {}, onOpenServers = {}, onOpenHistory = {}, showDock = false,
                    searchRequestTick = tick,
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("搜索名称、类型、分类或备注").assertDoesNotExist()
        rule.onNodeWithContentDescription("搜索").assertDoesNotExist()
        tick = 1
        rule.waitForIdle()
        rule.onNodeWithText("搜索订阅").assertExists()
        rule.onNodeWithText("搜索名称、类型、分类或备注").assertExists()
        rule.onNodeWithContentDescription("取消搜索").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("搜索名称、类型、分类或备注").assertDoesNotExist()
    }

    @Test fun datePickerSelectsSolarAndLunarDaysVisually() {
        var picked by mutableStateOf<LocalDate?>(null)
        var show by mutableStateOf(true)
        rule.setContent {
            Host {
                if (show) DatePickerDialog("到期日期", "2026-01-15", zone, onDismiss = { show = false }, onPick = { picked = it })
            }
        }
        rule.waitForIdle()
        rule.onNodeWithContentDescription("下个月").performClick()
        rule.waitForIdle()
        rule.onNodeWithContentDescription("公历 2026-02-10").performClick()
        rule.onNodeWithText("确定").performClick()
        rule.waitForIdle()
        assertEquals("2026-02-10", picked?.toString())

        // Lunar visual flow: switch to lunar, pick second month + first day.
        picked = null; show = false
        rule.waitForIdle()
        show = true
        rule.waitForIdle()
        rule.onNodeWithText("农历").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("二月").performClick()
        rule.waitForIdle()
        rule.onNodeWithContentDescription("农历 2月初一").performClick()
        rule.onNodeWithText("确定").performClick()
        rule.waitForIdle()
        val date = picked
        assertTrue("lunar pick must resolve to a solar date", date != null)
        val lunar = LunarCalendar.solarToLunar(date!!.year, date.monthValue, date.dayOfMonth)
        assertEquals(2, lunar?.month)
        assertEquals(1, lunar?.day)
    }

    @Test fun historySegmentsSearchAndRestoreConfirmation() {
        val loads = mutableListOf<Pair<String?, String?>>()
        var restoreCalls = 0
        val item = Subscription(
            id = "h1", name = "归档的 Netflix", subscriptionMode = "once", customType = "", category = "影音",
            expiryDate = LocalDate.now(ZoneId.of(zone)).minusDays(1).toString(), periodValue = 1, periodUnit = "month",
            amount = 10.0, currency = "CNY", isActive = false, autoRenew = false, revision = 4,
            lifecycleState = "archived", processedAt = "2027-01-01T00:00:00Z",
        )
        rule.setContent {
            Host {
                SubscriptionHistoryScreen(
                    stateName = "archived", serverName = "Test", timezone = zone,
                    chrome = ShellChrome(glassEnabled = false, reduceMotion = true), onBack = {},
                    load = { cursor, query, cb ->
                        loads += cursor to query
                        if (query == "none") cb(ApiResult.Success(SubscriptionHistoryPage(state = "archived", items = emptyList())))
                        else cb(ApiResult.Success(SubscriptionHistoryPage(state = "archived", items = listOf(item))))
                    },
                    onRestore = { _, _, cb -> restoreCalls++; cb(true, "已恢复") },
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("归档的 Netflix").assertIsDisplayed()
        // Segment switch loads trash through the same screen and search field.
        rule.onNodeWithText("回收站").performClick()
        rule.waitForIdle()
        assertTrue(loads.any { it.second == null })
        rule.onNodeWithText("已归档").performClick()
        rule.waitForIdle()
        val search = rule.onAllNodes(hasSetTextAction())[0]
        search.performTextInput("none")
        rule.onNodeWithContentDescription("搜索").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("没有匹配的历史记录").assertIsDisplayed()
        rule.onNodeWithText("清空搜索").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("归档的 Netflix").assertIsDisplayed()
        // Restore requires confirmation; cancel writes nothing.
        rule.onAllNodesWithText("恢复").onLast().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("取消归档？").assertExists()
        rule.onNodeWithText("取消").performClick()
        rule.waitForIdle()
        assertEquals(0, restoreCalls)
        rule.onAllNodesWithText("恢复").onLast().performClick()
        rule.waitForIdle()
        rule.onAllNodesWithText("恢复").onLast().performClick()
        rule.waitForIdle()
        assertEquals(1, restoreCalls)
    }

    @Test fun formDraftSurvivesStateRestoration() {
        val tester = StateRestorationTester(rule)
        tester.setContent {
            Host {
                SubscriptionFormScreen(
                    editingId = null, existing = null, cloneSource = null, categories = emptyList(),
                    timezone = zone, capability = SubscriptionModesCapability(),
                    chrome = ShellChrome(glassEnabled = false, reduceMotion = true),
                    onBack = {}, onSaved = { _, _ -> },
                    onCreate = { _, _, _ -> }, onUpdate = { _, _, _, _, _ -> },
                    onCreateCategory = { _, _ -> }, serverId = "srv-a",
                )
            }
        }
        rule.waitForIdle()
        val fields = rule.onAllNodes(hasSetTextAction())
        fields[0].performTextInput("旋转前草稿")
        rule.waitForIdle()
        tester.emulateSavedInstanceStateRestore()
        rule.waitForIdle()
        rule.onNodeWithText("旋转前草稿").assertExists()
    }
}
