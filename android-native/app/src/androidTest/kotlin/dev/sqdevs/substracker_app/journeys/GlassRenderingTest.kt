package dev.sqdevs.substracker_app.journeys

import android.content.Context
import android.os.Build
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker.design.glass.GlassAgsProbe
import dev.sqdevs.substracker.design.glass.GlassEnvironment
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker_app.ui.GlassLabScreen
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
        rule.onNodeWithText(env.tier.label).assertIsDisplayed()
        if (!env.reason.isNullOrBlank()) rule.onNodeWithText(env.reason!!).assertIsDisplayed()
    }
}
