package dev.sqdevs.substracker_app.journeys

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.feature.dashboard.DashboardScreen
import dev.sqdevs.substracker.domain.model.ActiveSubscriptionsSummary
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.ExchangeRatesMeta
import dev.sqdevs.substracker.domain.model.ExpenseSlice
import dev.sqdevs.substracker.domain.model.MonthlyExpense
import dev.sqdevs.substracker.domain.model.RecurringExpense
import dev.sqdevs.substracker.domain.model.YearlyExpense
import org.junit.Rule
import org.junit.Test

class DashboardRenderingTest {
    @get:Rule val rule = createComposeRule()

    private val stats = DashboardStats(
        monthlyExpense = MonthlyExpense(318.0, 12.5, "up"),
        yearlyExpense = YearlyExpense(1520.0, 126.7),
        recurringExpense = RecurringExpense(128.0, 1536.0, 6),
        exchangeRatesMeta = ExchangeRatesMeta("frankfurter", "ECB", "2027-01-01", 1L),
        activeSubscriptions = ActiveSubscriptionsSummary(8, 12, 4),
        recentPayments = emptyList(), upcomingRenewals = emptyList(),
        expenseByType = listOf(ExpenseSlice("流媒体", 120.0, 38), ExpenseSlice("开发工具", 96.0, 30)),
        expenseByCategory = listOf(ExpenseSlice("影音", 120.0, 38), ExpenseSlice("工作", 96.0, 30), ExpenseSlice("网络", 60.0, 19)),
        timezone = "Asia/Shanghai", asOf = "2027-01-01T00:00:00Z",
    )

    @Test fun dashboardShowsDistinctSummaryChartsAndLegendSelection() {
        rule.setContent {
            SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
                DashboardScreen(
                    stats = stats, loading = false, error = null, timezone = "Asia/Shanghai",
                    serverName = "Test", subscriptions = emptyList(),
                    chrome = ShellChrome(glassEnabled = false, reduceMotion = true),
                    onRefresh = {}, onOpenSubscription = {},
                )
            }
        }
        rule.onNodeWithText("本月实付").assertIsDisplayed()
        rule.onNodeWithText("¥318.00").assertIsDisplayed()
        rule.onNodeWithText("¥1520.00").assertIsDisplayed()
        rule.onNodeWithText("年度支出分类").assertIsDisplayed()
        rule.onNodeWithText("类型分布").assertIsDisplayed()
        rule.onNodeWithText("影音").performClick()
        rule.waitForIdle()
        rule.onNodeWithText("影音 · ¥120.00 · 38%（再次点击图例复位）").assertIsDisplayed()
    }
}
