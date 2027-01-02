package dev.sqdevs.substracker_app.journeys

import android.graphics.Rect
import android.view.View
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker.design.glass.ReadabilitySampler
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class GlassReadabilitySamplerTest {
    @get:Rule val rule = createComposeRule()
    private lateinit var capturedView: View

    @Test fun localStripPixelCopyReturnsValidSamplesAndRecordsInvalidRectFailure() = runBlocking {
        rule.setContent {
            capturedView = LocalView.current
            Box(Modifier.fillMaxSize().background(Color(0xFF3366CC)))
        }
        rule.waitForIdle()
        val decor = capturedView
        assertTrue("view not laid out", decor.width > 0 && decor.height > 0)
        val rect = Rect(decor.width / 4, decor.height / 3, decor.width * 3 / 4, decor.height / 3 + 48)
        val result = ReadabilitySampler.sampleWindowRegion(decor, rect)
        assertNull("local strip sample should succeed, error=${result.error}", result.error)
        assertEquals(32, result.validSamples)
        assertNotNull(result.luma)
        assertTrue("sampling duration recorded", result.durationMs >= 0)

        val invalid = ReadabilitySampler.sampleWindowRegion(decor, Rect(0, 0, 0, 0))
        assertNotNull("empty rect must degrade with recorded error", invalid.error)
        assertEquals(0, invalid.validSamples)
        assertNull(invalid.luma)
    }
}
