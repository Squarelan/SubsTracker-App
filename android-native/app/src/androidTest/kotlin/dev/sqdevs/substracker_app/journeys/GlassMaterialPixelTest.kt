package dev.sqdevs.substracker_app.journeys

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import dev.sqdevs.substracker.design.glass.GlassSurface
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import kotlin.math.abs

class GlassMaterialPixelTest {
    @get:Rule val rule = createComposeRule()

    private fun prefs(readability: Float = 0.75f, highlight: Float = 0.46f) =
        NavigationPreferences.DEFAULT.copy(material = NavigationPreferences.DEFAULT.material.copy(readability = readability, highlight = highlight))

    @Composable
    private fun Sample(role: GlassSurfaceRole, prefs: NavigationPreferences) {
        val density = LocalDensity.current
        val px = with(density) { 120.dp.toPx() }
        val radius = with(density) { 28.dp.toPx() }
        SubsTrackerTheme(AppThemePreset.VERCEL_BLACK, "light") {
            Box(Modifier.size(180.dp).background(Color(0xFF2B6CB0)), contentAlignment = Alignment.Center) {
                GlassSurface(
                    source = null, tier = dev.sqdevs.substracker.design.glass.GlassQualityTier.BASIC,
                    shape = RoundedCornerShape(28.dp), widthPx = px, heightPx = px, radiusPx = radius,
                    spec = GlassSpecResolver.resolve(role, false, prefs, true, false),
                    modifier = Modifier.size(120.dp).testTag("glass-sample"),
                )
            }
        }
    }

    private fun diff(a: PixelMap, b: PixelMap, x0: Float, y0: Float, x1: Float, y1: Float): Float {
        val l = (a.width * x0).toInt().coerceIn(0, a.width - 1)
        val r = (a.width * x1).toInt().coerceIn(l + 1, a.width)
        val t = (a.height * y0).toInt().coerceIn(0, a.height - 1)
        val bt = (a.height * y1).toInt().coerceIn(t + 1, a.height)
        var sum = 0f; var n = 0
        for (y in t until bt step 2) for (x in l until r step 2) {
            val ca = a[x, y]; val cb = b[x, y]
            sum += abs(ca.red - cb.red) + abs(ca.green - cb.green) + abs(ca.blue - cb.blue); n += 3
        }
        return if (n == 0) 0f else sum / n * 255f
    }

    @Test fun readabilitySliderChangesInteriorMaterialPixels() {
        var readability by mutableFloatStateOf(0f)
        rule.setContent { Sample(GlassSurfaceRole.DOCK_BASE, prefs(readability = readability)) }
        rule.waitForIdle()
        val before = rule.onNodeWithTag("glass-sample").captureToImage().toPixelMap()
        readability = 1f
        rule.waitForIdle()
        val after = rule.onNodeWithTag("glass-sample").captureToImage().toPixelMap()
        val d = diff(before, after, 0.25f, 0.25f, 0.75f, 0.75f)
        assertTrue("readability scrim must change interior pixels, diff=$d", d > 1.5f)
    }

    @Test fun highlightSliderChangesRimWithoutChangingCenter() {
        var highlight by mutableFloatStateOf(0f)
        rule.setContent { Sample(GlassSurfaceRole.DOCK_BASE, prefs(highlight = highlight)) }
        rule.waitForIdle()
        val before = rule.onNodeWithTag("glass-sample").captureToImage().toPixelMap()
        highlight = 1.2f
        rule.waitForIdle()
        val after = rule.onNodeWithTag("glass-sample").captureToImage().toPixelMap()
        val center = diff(before, after, 0.3f, 0.3f, 0.7f, 0.7f)
        val rim = diff(before, after, 0f, 0f, 1f, 0.12f)
        assertTrue("rim highlight must change edge pixels, diff=$rim", rim > 0.1f)
        assertTrue("rim diff ($rim) must exceed center diff ($center)", rim > center + 0.05f)
        assertTrue("center must stay unchanged by rim highlight, diff=$center", center < 0.5f)
    }
}
