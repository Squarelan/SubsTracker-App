package dev.sqdevs.substracker_app.journeys

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class GlassEnvironmentTest {
    @Test fun environmentAlwaysResolvesToSafeSupportedTier() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val env = detectGlassEnvironment(context, glassEnabled = true, reduceMotion = false)
        assertNotNull(env.tier)
        assertTrue(env.apiLevel >= 24)
        assertTrue(env.model.isNotBlank())
        // Emulators and API < 31 must degrade gracefully; no crash path is allowed.
        if (env.apiLevel < 31) assertTrue(env.tier == GlassQualityTier.BASIC)
        if (env.model.contains("sdk_gphone") || env.model.contains("Android SDK")) {
            assertTrue(env.tier == GlassQualityTier.BASIC || env.tier == GlassQualityTier.BLUR_ONLY)
            assertNotNull(env.reason)
        }
    }
}
