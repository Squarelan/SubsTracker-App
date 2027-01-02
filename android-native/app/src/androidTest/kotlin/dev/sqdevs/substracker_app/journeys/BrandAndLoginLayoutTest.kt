package dev.sqdevs.substracker_app.journeys

import android.graphics.BitmapFactory
import android.os.Build
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.DarkMode
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.WindowInsets
import androidx.compose.ui.test.then
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.core.graphics.Insets
import androidx.core.view.WindowInsetsCompat
import androidx.test.platform.app.InstrumentationRegistry
import dev.sqdevs.substracker.design.components.BrandAssets
import dev.sqdevs.substracker_app.R
import dev.sqdevs.substracker.design.components.BrandMark
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.feature.auth.AppLockScreen
import dev.sqdevs.substracker.feature.auth.LoginScreen
import dev.sqdevs.substracker.feature.auth.StartupBrandScreen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class BrandAndLoginLayoutTest {
    @get:Rule val rule = createComposeRule()

    @Composable
    private fun Host(
        override: DeviceConfigurationOverride? = null,
        themeMode: String = "light",
        content: @Composable () -> Unit,
    ) {
        val body = @Composable {
            SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, themeMode) { content() }
        }
        if (override != null) DeviceConfigurationOverride(override) { body() } else body()
    }

    @Test fun brandMarkUsesRoundedClipAndExplicitAppThemeResourcesAgainstSystemTheme() {
        assertNotEquals(BrandAssets.markRes(true), BrandAssets.markRes(false))
        var appDark by mutableStateOf(false)
        var systemDark by mutableStateOf(true) // opposite on purpose
        rule.setContent {
            Host(
                override = DeviceConfigurationOverride.DarkMode(systemDark) then
                    DeviceConfigurationOverride.ForcedSize(DpSize(200.dp, 200.dp)),
                themeMode = if (appDark) "dark" else "light",
            ) {
                Box(Modifier.fillMaxSize().background(Color.White)) { BrandMark(100.dp) }
            }
        }
        rule.waitForIdle()
        val lightPixels = if (Build.VERSION.SDK_INT >= 26) {
            rule.onNodeWithContentDescription("SubsTracker").captureToImage().toPixelMap()
        } else null
        if (lightPixels != null) {
            val corner = lightPixels[0, 0]
            // A square (unclipped) brand image would paint blue at the corner; with the 23.5%
            // rounded clip the white test background must show through instead.
            assertTrue("BrandMark corner must be clipped to reveal background, pixel=$corner", corner.red > 0.7f && corner.green > 0.7f)
            val sample = lightPixels[(lightPixels.width * 0.08f).toInt(), (lightPixels.height * 0.5f).toInt()]
            assertTrue("light brand background should be blue", sample.blue > sample.red)
        }
        val lightSample = lightPixels?.get((lightPixels.width * 0.08f).toInt(), (lightPixels.height * 0.5f).toInt())

        // App forces dark while system is light: BrandMark must still pick the dark asset.
        appDark = true
        systemDark = false
        rule.waitForIdle()
        val darkPixels = if (Build.VERSION.SDK_INT >= 26) {
            rule.onNodeWithContentDescription("SubsTracker").captureToImage().toPixelMap()
        } else null
        if (darkPixels != null && lightSample != null) {
            val darkSample = darkPixels[(darkPixels.width * 0.08f).toInt(), (darkPixels.height * 0.5f).toInt()]
            assertTrue(
                "manual dark app theme must not use system light brand asset: light=$lightSample dark=$darkSample",
                darkSample.red < lightSample.red - 0.02f && darkSample.blue > darkSample.red,
            )
        }
    }

    private fun runLoginFlow(widthDp: Int, heightDp: Int, fontScale: Float, expectedBrandDp: Int, imeBottomPx: Int = 0) {
        var submitted: Triple<String, String, String>? = null
        val base = DeviceConfigurationOverride.ForcedSize(DpSize(widthDp.dp, heightDp.dp)) then
            DeviceConfigurationOverride.FontScale(fontScale)
        val override = if (imeBottomPx > 0) {
            val insets = WindowInsetsCompat.Builder()
                .setInsets(WindowInsetsCompat.Type.ime(), Insets.of(0, 0, 0, imeBottomPx))
                .build()
            base then DeviceConfigurationOverride.WindowInsets(insets)
        } else base
        rule.setContent {
            Host(override = override) {
                LoginScreen(
                    profiles = emptyList(), prefillName = "", prefillBaseUrl = "", prefillUsername = "",
                    busy = false, error = null, canCancel = false, hasOfflineCache = false, editingProfileId = null,
                    onLogin = { _, baseUrl, username, password, _ -> submitted = Triple(baseUrl, username, password) },
                    onCancel = {}, onSwitchProfile = {}, onEditProfile = {}, onRemoveProfile = {},
                    onRenameProfile = { _, _ -> }, onOfflineCache = {},
                )
            }
        }
        rule.waitForIdle()
        val brand = rule.onNodeWithContentDescription("SubsTracker")
        brand.assertIsDisplayed()
        val dm = InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics
        // DeviceConfigurationOverride.ForcedSize may shrink the local density to fit the requested
        // dp window into the physical screen; mirror that calculation when converting px -> dp.
        val forcedDensity = minOf(dm.density, dm.widthPixels / widthDp.toFloat(), dm.heightPixels / heightDp.toFloat())
        val brandDp = brand.fetchSemanticsNode().size.height / forcedDensity
        assertEquals(expectedBrandDp.toFloat(), brandDp, 1.5f)

        val fields = rule.onAllNodes(hasSetTextAction())
        fields[0].performScrollTo().performTextInput("https://subs.example.test")
        fields[1].performScrollTo().performTextInput("家庭实例")
        fields[2].performScrollTo().performTextInput("admin")
        fields[3].performScrollTo().performTextInput("secret123")

        // Real touch: the primary login button must be scrolled into view, displayed and clickable.
        val login = rule.onNodeWithText("登录")
        login.performScrollTo().assertIsDisplayed().assertHasClickAction().performClick()
        rule.waitForIdle()
        assertEquals(Triple("https://subs.example.test", "admin", "secret123"), submitted)
    }

    @Test fun loginFlowAt360x640Dp2xFontUses76dpBrandAndRealClick() {
        runLoginFlow(360, 640, fontScale = 2f, expectedBrandDp = 76)
    }

    @Test fun loginFlowAtLandscape640x3602xFontUses48dpBrandAndRealClick() {
        runLoginFlow(640, 360, fontScale = 2f, expectedBrandDp = 48)
    }

    @Test fun loginFlowAtTablet1280x8002xFontAndRealClick() {
        runLoginFlow(1280, 800, fontScale = 2f, expectedBrandDp = 76)
    }

    @Test fun loginFlowWithSimulatedImeInsetKeepsButtonReachableByScrollAndClick() {
        runLoginFlow(360, 640, fontScale = 2f, expectedBrandDp = 76, imeBottomPx = 700)
    }

    @Test fun lockAndStartupScreensShareTheSameBrandAssetAndClip() {
        var startup by mutableStateOf(true)
        rule.setContent {
            Host(themeMode = "dark") {
                if (startup) StartupBrandScreen("正在恢复本机会话…") else AppLockScreen(
                    reasonLabel = "冷启动保护", message = null, authenticating = false, canCancel = false,
                    onAuthenticate = {}, onCancel = {}, onExitToLogin = {},
                )
            }
        }
        rule.waitForIdle()
        val startupNode = rule.onNodeWithContentDescription("SubsTracker").assertIsDisplayed()
        val dm = InstrumentationRegistry.getInstrumentation().targetContext.resources.displayMetrics
        assertEquals(84f, startupNode.fetchSemanticsNode().size.height / dm.density, 1.5f)
        startup = false
        rule.waitForIdle()
        rule.onNodeWithContentDescription("SubsTracker").assertIsDisplayed()
        rule.onNodeWithText("SubsTracker 已锁定").assertIsDisplayed()
    }

    @Test fun splashForegroundFitsInsideSystemMaskSafeZone() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val bitmap = BitmapFactory.decodeResource(context.resources, R.drawable.brand_splash)
        assertTrue("splash drawable must decode", bitmap != null)
        val bmp = bitmap!!
        var maxRadius = 0.0
        for (y in 0 until bmp.height step 2) for (x in 0 until bmp.width step 2) {
            if (android.graphics.Color.alpha(bmp.getPixel(x, y)) > 200) {
                val dx = x - bmp.width / 2.0; val dy = y - bmp.height / 2.0
                val r = kotlin.math.sqrt(dx * dx + dy * dy)
                if (r > maxRadius) maxRadius = r
            }
        }
        val fraction = maxRadius / bmp.width
        // Android 12 splash masks the icon to a circle of ~2/3 the canvas; corners of the
        // foreground must stay inside the safe radius so arrows/calendar rings are never cut.
        assertTrue("splash content radius fraction=$fraction exceeds safe zone", fraction <= 0.34)
        assertTrue("splash content must not be empty", fraction > 0.1)
    }
}
