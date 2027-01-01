package dev.sqdevs.substracker.design.glass

/** Physical geometry used by the AGSL lens shader (lens height and refraction band are independent). */
data class GlassLensGeometry(
    val lensWidthPx: Float,
    val lensHeightPx: Float,
    val cornerRadiusPx: Float,
    val bandPx: Float,
    val amountPx: Float,
) {
    companion object {
        fun fromDp(
            widthDp: Float,
            heightDp: Float,
            radiusDp: Float,
            bandDp: Float,
            amountDp: Float,
            density: Float,
        ): GlassLensGeometry = GlassLensGeometry(
            lensWidthPx = widthDp * density,
            lensHeightPx = heightDp * density,
            cornerRadiusPx = radiusDp * density,
            bandPx = bandDp * density,
            amountPx = amountDp * density,
        )
    }
}

/**
 * Kotlin mirror of the AGSL lens edge math so edge continuity and all-side deflection can be
 * unit-tested without a GPU. The shader must stay numerically equivalent.
 */
object GlassLensMath {
    /** Displacement scale: 1 at the outer rim, smoothly reaching exactly 0 at the inner band edge. */
    fun falloff(edgePx: Float, bandPx: Float): Float {
        if (bandPx <= 0f || edgePx <= 0f) return 0f
        if (edgePx >= bandPx) return 0f
        val t = (edgePx / bandPx).coerceIn(0f, 1f)
        val u = 1f - t
        return u * u * (3f - 2f * u) // 1 - smoothstep(0, 1, t)
    }

    fun displacementPx(edgePx: Float, bandPx: Float, amountPx: Float): Float =
        falloff(edgePx, bandPx) * amountPx

    /**
     * Unit gradient of the rounded-rect SDF pointing outward, mirroring gradRoundRect() in
     * LENS_SHADER. The shader samples in the opposite (inward) direction on every side.
     */
    fun outwardGradient(dx: Float, dy: Float, halfWidth: Float, halfHeight: Float, radius: Float): Pair<Float, Float> {
        val qx = kotlin.math.abs(dx) - halfWidth + radius
        val qy = kotlin.math.abs(dy) - halfHeight + radius
        val sx = if (dx >= 0f) 1f else -1f
        val sy = if (dy >= 0f) 1f else -1f
        if (qx > 0f || qy > 0f) {
            val gx = qx.coerceAtLeast(0f)
            val gy = qy.coerceAtLeast(0f)
            val len = kotlin.math.sqrt(gx * gx + gy * gy)
            if (len > 0.0001f) return gx / len * sx to gy / len * sy
            return 0f to 0f
        }
        val blendT = ((qx - qy) / 2f + 0.5f).coerceIn(0f, 1f)
        val blend = blendT * blendT * (3f - 2f * blendT)
        val len = kotlin.math.sqrt(blend * blend + (1f - blend) * (1f - blend))
        return blend / len * sx to (1f - blend) / len * sy
    }

    /** Inward sampling direction `-normalize(gradient)` at an interior point. */
    fun inwardDirection(dx: Float, dy: Float, halfWidth: Float, halfHeight: Float, radius: Float): Pair<Float, Float> {
        val (gx, gy) = outwardGradient(dx, dy, halfWidth, halfHeight, radius)
        val len = kotlin.math.sqrt(gx * gx + gy * gy)
        if (len < 0.0001f) return 0f to 0f
        return -gx / len to -gy / len
    }
}

/** Diagnostic summary for GlassLab (reference dock geometry at 420dpi). */
object GlassLabGeometryInfo {
    fun summary(apiLevel: Int): String {
        val g = GlassLensGeometry.fromDp(widthDp = 344f, heightDp = 64f, radiusDp = 32f, bandDp = 18f, amountDp = 14f, density = 2.625f)
        return "镜片 ${g.lensWidthPx.toInt()}×${g.lensHeightPx.toInt()}px · 带宽 ${g.bandPx}px · API $apiLevel"
    }
}
