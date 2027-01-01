package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Article
import androidx.compose.material.icons.rounded.Dashboard
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Subscriptions
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.SideRail
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import top.yukonga.miuix.kmp.basic.Scaffold

class AccessibilitySemanticsTest {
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
            Scaffold(
                modifier = Modifier.fillMaxSize(), containerColor = Color.Transparent,
                contentWindowInsets = WindowInsets(0, 0, 0, 0),
            ) { _ -> content() }
        }
    }

    @Test fun sideRailExposesTabRoleLabelSelectedStateAndClickForTalkBack() {
        var selected = -1
        rule.setContent {
            Host {
                SideRail(
                    items = items, selectedIndex = 0, onSelect = { selected = it }, onReselect = {},
                    expanded = true,
                )
            }
        }
        for (label in listOf("订阅", "仪表盘", "日志", "设置")) {
            val node = rule.onNodeWithContentDescription(label)
            node.assertIsDisplayed()
                .assertHasClickAction()
                .assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab))
            assertEquals(label == "订阅", node.fetchSemanticsNode().config[SemanticsProperties.Selected])
        }
        rule.onNodeWithContentDescription("设置").performClick()
        assertEquals(3, selected)
    }

    @Test fun collapsedSideRailAndDockKeepAccessibleTapTargets() {
        var selected = -1
        var action = 0
        rule.setContent {
            Host {
                androidx.compose.foundation.layout.Column {
                    SideRail(
                        items = items, selectedIndex = 1, onSelect = { selected = it }, onReselect = {},
                        expanded = false,
                    )
                    LiquidDock(
                        items = items, selectedIndex = 1, onSelect = { selected = it }, onReselect = {},
                        prefs = NavigationPreferences.DEFAULT,
                    )
                    GlassAction(Icons.Rounded.Settings, "打开设置", { action++ })
                }
            }
        }
        // Both the collapsed rail and the dock expose the same labelled tab semantics.
        assertEquals(2, rule.onAllNodesWithContentDescription("订阅").fetchSemanticsNodes().size)
        for (i in 0..1) {
            rule.onAllNodesWithContentDescription("订阅")[i].assertIsDisplayed()
                .assertHasClickAction()
                .assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab))
        }
        rule.onNodeWithContentDescription("打开设置").assertIsDisplayed()
            .assertHasClickAction()
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Button))
            .performClick()
        assertEquals(1, action)
        // Second "设置" node is the dock item; click selects index 3.
        rule.onAllNodesWithContentDescription("设置")[1].performClick()
        assertEquals(3, selected)
    }
}
