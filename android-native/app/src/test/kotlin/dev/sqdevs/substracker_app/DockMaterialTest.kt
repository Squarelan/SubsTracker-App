package dev.sqdevs.substracker_app

import androidx.compose.ui.graphics.Color
import dev.sqdevs.substracker.design.glass.GlassLensMath
import dev.sqdevs.substracker.design.glass.MaterialPath
import dev.sqdevs.substracker.design.glass.contrastRatio
import dev.sqdevs.substracker.design.glass.needsBackdropEffect
import dev.sqdevs.substracker.design.glass.resolveGlassActionForeground
import dev.sqdevs.substracker.design.glass.selectPath
import dev.sqdevs.substracker_app.ui.GlassLabMode
import dev.sqdevs.substracker_app.ui.GlassLabPresets
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.sqrt

class DockMaterialTest {
    @Test fun restingLensStaysTranslucent() {
        assertEquals(
            MaterialPath.TINT_ONLY,
            selectPath(solid = false, failed = false, needsEffect = false, canLens = true, wantsLens = false, hasBlur = false),
        )
        assertEquals(
            MaterialPath.DEGRADED,
            selectPath(solid = false, failed = true, needsEffect = true, canLens = true, wantsLens = true, hasBlur = true),
        )
        assertEquals(
            MaterialPath.FULL,
            selectPath(solid = false, failed = false, needsEffect = true, canLens = true, wantsLens = true, hasBlur = true),
        )
        assertEquals(
            MaterialPath.BLUR,
            selectPath(solid = false, failed = false, needsEffect = true, canLens = false, wantsLens = true, hasBlur = true),
        )
        assertEquals(
            MaterialPath.SOLID,
            selectPath(solid = true, failed = true, needsEffect = true, canLens = true, wantsLens = true, hasBlur = true),
        )
        assertFalse(needsBackdropEffect(0f, 0f, 0f))
        assertTrue(needsBackdropEffect(2f, 0f, 0f))
        assertTrue(needsBackdropEffect(0f, 10f, 5f))
    }

    @Test fun accentButtonAndTopActionContrastMeetsWcag3To1() {
        // Reproduce P6 failure: blue icon (20,94,212) over blue-ish fill (68,126,220) was ~1.47:1.
        val p6Icon = Color(20, 94, 212)
        val p6Fill = Color(68, 126, 220)
        assertTrue("sanity check P6 failure ratio", contrastRatio(p6Icon, p6Fill) < 1.6f)

        // New solver must achieve >= 3.0:1 in both light and dark themes across accents.
        for (accent in listOf(p6Fill, Color(0xFF007AFF), Color(0xFFF59E0B), Color(0xFF10B981), Color(0xFF111827))) {
            for (isDark in listOf(false, true)) {
                val pageBg = if (isDark) Color(0xFF090A0D) else Color(0xFFF5F6F8)
                val resolved = resolveGlassActionForeground(
                    accent = true,
                    accentColor = accent,
                    tintAlpha = 0.84f,
                    isDark = isDark,
                    headerForegroundDark = !isDark,
                    pageBg = pageBg,
                    opticalActive = true,
                )
                assertTrue(
                    "accent=$accent dark=$isDark ratio=${resolved.contrastRatio}",
                    resolved.contrastRatio >= 3.0f,
                )
            }
        }

        // Non-accent top button on light page uses header polarity (dark ink), NOT white-on-white.
        val lightHeaderBtn = resolveGlassActionForeground(
            accent = false,
            accentColor = Color(0xFF2563EB),
            tintAlpha = 0.50f,
            isDark = false,
            headerForegroundDark = true,
            pageBg = Color(0xFFF5F6F8),
            opticalActive = false,
        )
        assertTrue("light header ratio=${lightHeaderBtn.contrastRatio}", lightHeaderBtn.contrastRatio >= 4.5f)
    }

    @Test fun glassLabModesGenuinelyToggleRefractionLayers() {
        assertTrue(GlassLabPresets.baseRefractionEnabled(GlassLabMode.REAL))
        assertTrue(GlassLabPresets.indicatorRefractionEnabled(GlassLabMode.REAL))

        assertFalse(GlassLabPresets.baseRefractionEnabled(GlassLabMode.ZERO))
        assertFalse(GlassLabPresets.indicatorRefractionEnabled(GlassLabMode.ZERO))

        // True single-layer refraction: base refracts, active indicator does NOT.
        assertTrue(GlassLabPresets.baseRefractionEnabled(GlassLabMode.LENS))
        assertFalse(GlassLabPresets.indicatorRefractionEnabled(GlassLabMode.LENS))

        assertFalse(GlassLabPresets.baseRefractionEnabled(GlassLabMode.SOLID))
        assertFalse(GlassLabPresets.indicatorRefractionEnabled(GlassLabMode.SOLID))
    }

    @Test fun sdfLensDeflectsInwardOnAllSidesAndStaysZeroInCenter() {
        val hw = 172f
        val hh = 32f
        val r = 32f
        val band = 12f
        val amount = 6f
        // Center displacement strictly zero.
        assertEquals(0f, GlassLensMath.displacementPx(hh, band, amount), 0.0001f)
        // Edge points on top, bottom, left, right deflect inward.
        val (_, topDy) = GlassLensMath.inwardDirection(0f, -(hh - 2f), hw, hh, r)
        val (_, botDy) = GlassLensMath.inwardDirection(0f, hh - 2f, hw, hh, r)
        val (leftDx, _) = GlassLensMath.inwardDirection(-(hw - 2f), 0f, hw, hh, r)
        val (rightDx, _) = GlassLensMath.inwardDirection(hw - 2f, 0f, hw, hh, r)
        assertTrue("top inward dy should be > 0, got $topDy", topDy > 0.5f)
        assertTrue("bottom inward dy should be < 0, got $botDy", botDy < -0.5f)
        assertTrue("left inward dx should be > 0, got $leftDx", leftDx > 0.5f)
        assertTrue("right inward dx should be < 0, got $rightDx", rightDx < -0.5f)
        // Corner points produce finite unit inward vectors.
        for (sx in listOf(-1f, 1f)) for (sy in listOf(-1f, 1f)) {
            val (gx, gy) = GlassLensMath.inwardDirection(sx * (hw - 8f), sy * (hh - 8f), hw, hh, r)
            val len = sqrt(gx * gx + gy * gy)
            assertEquals(1f, len, 0.01f)
        }
    }
}
