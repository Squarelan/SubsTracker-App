package dev.sqdevs.substracker_app.journeys

import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.rounded.BarChart
import androidx.compose.material.icons.rounded.Layers
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.LiquidDock
import dev.sqdevs.substracker.design.glass.LiquidGlassDockSurface
import dev.sqdevs.substracker.design.glass.LiquidGlassShaders
import dev.sqdevs.substracker.design.glass.isMiuixLiquidGlassRuntimeAvailable
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import top.yukonga.miuix.kmp.blur.layerBackdrop
import top.yukonga.miuix.kmp.blur.rememberLayerBackdrop

@RunWith(AndroidJUnit4::class)
class LiquidGlassDockTest {
    @get:Rule val rule = createComposeRule()

    private val dockItems = listOf(
        DockItem(DockId.SUBSCRIPTIONS, "订阅", Icons.Rounded.Layers),
        DockItem(DockId.DASHBOARD, "仪表盘", Icons.Rounded.BarChart),
        DockItem(DockId.LOGS, "日志", Icons.AutoMirrored.Rounded.FormatListBulleted),
        DockItem(DockId.SETTINGS, "设置", Icons.Rounded.Settings),
    )

    @Test fun liquidGlassShadersAndDockSurfaceRespectApiGateAndPrefs() {
        var selected by mutableIntStateOf(0)
        var reselected = 0
        var searchClicks = 0
        var prefs by mutableStateOf(NavigationPreferences.DEFAULT)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            assertTrue(
                "ROUNDED_RECT_LENS_AGSL and FINGERTIP_GLOW_AGSL must compile cleanly on API 33+",
                LiquidGlassShaders.compileLiquidShadersForTest(),
            )
            rule.setContent {
                val backdrop = rememberLayerBackdrop {
                    drawRect(Color(0xFFF2F2F7))
                    drawContent()
                }
                CompositionLocalProvider(LocalUiExperienceMode provides UiExperienceMode.IOS_PARITY) {
                    SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
                        Box(Modifier.fillMaxSize()) {
                            Box(
                                Modifier.fillMaxSize()
                                    .layerBackdrop(backdrop)
                                    .background(Brush.verticalGradient(listOf(Color(0xFF0A85FF), Color(0xFF34C759), Color(0xFFFF9500)))),
                            )
                            LiquidGlassDockSurface(
                                items = dockItems,
                                selectedIndex = selected,
                                onSelect = { selected = it },
                                onReselect = { reselected++ },
                                prefs = prefs,
                                backdrop = backdrop,
                                searchPlacement = prefs.search,
                                onSearch = { searchClicks++ },
                                modifier = Modifier.align(Alignment.BottomCenter),
                            )
                        }
                    }
                }
            }
            rule.waitForIdle()
            for (label in listOf("订阅", "仪表盘", "日志", "设置")) {
                rule.onNodeWithContentDescription(label).assertIsDisplayed()
            }
            rule.onNodeWithContentDescription("仪表盘").performClick()
            rule.waitForIdle()
            assertEquals(1, selected)
            rule.onNodeWithContentDescription("仪表盘").performClick()
            rule.waitForIdle()
            assertEquals(1, reselected)

            // Recompose across key NavigationPreferences variants without crash
            rule.runOnIdle {
                prefs = NavigationPreferences(
                    floating = false,
                    labels = DockLabels.ICONS,
                    height = 72,
                    search = DockSearch.INLINE,
                    preset = GlassPreset.CLEAR,
                )
            }
            rule.waitForIdle()
            rule.onNodeWithContentDescription("搜索订阅").assertIsDisplayed().performClick()
            rule.waitForIdle()
            assertEquals(1, searchClicks)

            rule.runOnIdle {
                prefs = NavigationPreferences(
                    floating = true,
                    labels = DockLabels.TEXT,
                    height = 56,
                    preset = GlassPreset.FROSTED,
                )
            }
            rule.waitForIdle()
            rule.onNodeWithContentDescription("设置").assertIsDisplayed()
        } else {
            // API < 33: must degrade cleanly with no VerifyError or crash
            assertFalse("API < 33 must report miuix liquid glass unavailable", isMiuixLiquidGlassRuntimeAvailable())
            rule.setContent {
                CompositionLocalProvider(LocalUiExperienceMode provides UiExperienceMode.IOS_PARITY) {
                    SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
                        Box(Modifier.fillMaxSize()) {
                            LiquidDock(
                                items = dockItems,
                                selectedIndex = selected,
                                onSelect = { selected = it },
                                onReselect = { reselected++ },
                                prefs = prefs,
                                modifier = Modifier.align(Alignment.BottomCenter),
                            )
                        }
                    }
                }
            }
            rule.waitForIdle()
            rule.onNodeWithContentDescription("订阅").assertIsDisplayed().performClick()
            assertEquals(1, reselected)
        }
    }
}
