package dev.sqdevs.substracker_app.journeys

import android.content.Context
import android.os.Build
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker.design.glass.GlassAgsProbe
import dev.sqdevs.substracker.design.glass.GlassEnvironment
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker_app.ui.GlassLabIcons
import dev.sqdevs.substracker_app.ui.GlassLabMode
import dev.sqdevs.substracker_app.ui.GlassLabScreen
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class GlassRenderingTest {
    @get:Rule val rule = createComposeRule()

    private fun isEmulator(): Boolean =
        Build.FINGERPRINT.startsWith("generic") || Build.MODEL.contains("sdk_gphone", true) ||
            Build.HARDWARE.contains("ranchu") || Build.HARDWARE.contains("goldfish")

    @Test fun tierCapabilitiesDistinguishFallbackBlurAndAgsllPaths() {
        assertFalse(GlassQualityTier.BASIC.allowsBackdrop)
        assertFalse(GlassQualityTier.BASIC.allowsRefraction)
        assertTrue(GlassQualityTier.BLUR_ONLY.allowsBackdrop)
        assertFalse(GlassQualityTier.BLUR_ONLY.allowsRefraction)
        assertTrue(GlassQualityTier.FULL.allowsBackdrop)
        assertTrue(GlassQualityTier.FULL.allowsRefraction)
        assertTrue(GlassQualityTier.FULL.label.contains("AGSL"))
        assertTrue(GlassQualityTier.BASIC.label.contains("降级"))
    }

    @Test fun emulatorEnvironmentReportsDegradedPathAndNeverClaimsOpticalRefraction() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val env = detectGlassEnvironment(context, glassEnabled = true, reduceMotion = false)
        assertTrue(env.apiLevel >= 24)
        assertTrue(env.model.isNotBlank())
        if (isEmulator()) {
            assertEquals(GlassQualityTier.BASIC, env.tier)
            assertFalse(env.tier.allowsBackdrop)
            assertFalse(env.tier.allowsRefraction)
            assertNotNull(env.reason)
            assertTrue(env.reason!!.contains("模拟器") || env.reason!!.contains("降级"))
        }
    }

    @Test fun agslProbeRecordsShaderPathSeparatelyFromUiPolicy() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val env = detectGlassEnvironment(context, glassEnabled = true, reduceMotion = false)
        val eligible = GlassAgsProbe.isApiEligible()
        assertEquals(Build.VERSION.SDK_INT >= 33, eligible)
        if (!eligible) {
            assertFalse(GlassAgsProbe.compileLensShader())
            assertEquals(GlassQualityTier.BASIC, env.tier)
        } else {
            val compiled = GlassAgsProbe.compileLensShader()
            // Compilation is recorded separately: on SwiftShader emulators the UI still
            // degrades to BASIC and must never be reported as a native FULL refraction pass.
            if (isEmulator()) {
                assertEquals(GlassQualityTier.BASIC, env.tier)
                assertFalse(env.tier.allowsRefraction)
            } else if (compiled) {
                assertEquals(GlassQualityTier.FULL, env.tier)
            } else {
                assertEquals(GlassQualityTier.BASIC, env.tier)
            }
        }
    }

    @Test fun glassLabScreenShowsActiveTierAndDegradationReason() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val env = detectGlassEnvironment(context, glassEnabled = true, reduceMotion = false)
        rule.setContent {
            SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
                GlassLabScreen(
                    chrome = ShellChrome(glassEnabled = true, reduceMotion = false),
                    onBack = {},
                )
            }
        }
        rule.waitForIdle()
        rule.onNodeWithText("当前渲染路径").assertIsDisplayed()
        // Unique tag avoids duplicate FULL matches (path row + background row) on real devices.
        rule.onNodeWithTag("glass-lab-tier-value").assertIsDisplayed().assertTextContains(env.tier.label, substring = false)
        if (!env.reason.isNullOrBlank()) rule.onNodeWithText(env.reason!!).assertIsDisplayed()
    }

    @Test fun glassLabUsesRealNavIconsAndIndependentTopBottomBackgrounds() {
        val items = GlassLabIcons.items()
        assertEquals(listOf("订阅", "仪表盘", "日志", "设置"), items.map { it.label })
        assertEquals(4, items.map { it.icon.name }.toSet().size)
        assertFalse(items.any { it.icon.name.contains("ArrowBack") })
        assertEquals(GlassLabMode.entries.map { it.label }, listOf("真实底栏", "零折射", "单层折射", "无材质"))

        rule.setContent {
            SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "dark") {
                GlassLabScreen(chrome = ShellChrome(glassEnabled = true, reduceMotion = false), onBack = {})
            }
        }
        rule.waitForIdle()
        for (label in listOf("订阅", "仪表盘", "日志", "设置")) {
            rule.onNodeWithContentDescription(label).performScrollTo().assertIsDisplayed()
        }
        val stage = rule.onNodeWithTag("glass-lab-stage")
        stage.performScrollTo()
        rule.waitForIdle()
        rule.onNodeWithTag("glass-lab-status").assertTextContains("模式：真实底栏", substring = true)

        if (Build.VERSION.SDK_INT >= 26) {
            val initial = captureStage()
            rule.onNodeWithText("切换顶部 A/B").performScrollTo().performClick()
            rule.waitForIdle()
            val topChanged = captureStage()
            val topRoiTop = roiDiff(initial, topChanged, 0.05f, 0.05f, 0.95f, 0.30f)
            val topRoiLens = roiDiff(initial, topChanged, 0.12f, 0.80f, 0.88f, 0.94f)
            assertTrue("top toggle must visibly change top ROI, diff=$topRoiTop", topRoiTop > 8f)
            assertTrue("top toggle must not change lens/bottom ROI, diff=$topRoiLens", topRoiLens < 0.05f)

            rule.onNodeWithText("切换底纹 C/D").performScrollTo().performClick()
            rule.waitForIdle()
            val bottomChanged = captureStage()
            val bottomRoiTop = roiDiff(topChanged, bottomChanged, 0.05f, 0.05f, 0.95f, 0.30f)
            val bottomRoiLens = roiDiff(topChanged, bottomChanged, 0.12f, 0.80f, 0.88f, 0.94f)
            assertTrue("bottom texture toggle must not change top ROI, diff=$bottomRoiTop", bottomRoiTop < 0.05f)
            assertTrue("bottom texture toggle must visibly reach the dock lens ROI, diff=$bottomRoiLens", bottomRoiLens > 0.5f)
        }
        for ((tag, label) in listOf(
            "lab-mode-zero" to "零折射", "lab-mode-lens" to "单层折射",
            "lab-mode-solid" to "无材质", "lab-mode-real" to "真实底栏",
        )) {
            rule.onNodeWithTag(tag).performScrollTo().performClick()
            rule.waitForIdle()
            rule.onNodeWithTag("glass-lab-status").assertTextContains("模式：$label", substring = true)
        }
    }

    private fun captureStage(): PixelMap = rule.onNodeWithTag("glass-lab-stage").captureToImage().toPixelMap()

    private fun roiDiff(a: PixelMap, b: PixelMap, x0: Float, y0: Float, x1: Float, y1: Float): Float {
        val left = (a.width * x0).toInt().coerceIn(0, a.width - 1)
        val right = (a.width * x1).toInt().coerceIn(left + 1, a.width)
        val top = (a.height * y0).toInt().coerceIn(0, a.height - 1)
        val bottom = (a.height * y1).toInt().coerceIn(top + 1, a.height)
        var sum = 0.0
        var count = 0
        for (y in top until bottom step 2) for (x in left until right step 2) {
            val ca = a[x, y]; val cb = b[x, y]
            sum += abs(ca.red - cb.red) + abs(ca.green - cb.green) + abs(ca.blue - cb.blue)
            count += 3
        }
        return if (count == 0) 0f else (sum / count).toFloat() * 255f
    }
}
