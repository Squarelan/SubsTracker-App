package dev.sqdevs.substracker.design.glass

import androidx.compose.runtime.staticCompositionLocalOf

/**
 * Window fold posture in dp, derived from androidx.window FoldingFeature.
 * Values are 0 when the device has no separating hinge.
 */
data class FoldInfo(
    val halfOpened: Boolean = false,
    val verticalHinge: Boolean = false,
    val separating: Boolean = false,
    val hingeLeftDp: Float = 0f,
    val hingeTopDp: Float = 0f,
    val hingeRightDp: Float = 0f,
    val hingeBottomDp: Float = 0f,
) {
    val hasHinge: Boolean get() = hingeRightDp > hingeLeftDp && hingeBottomDp > hingeTopDp
    val hingeWidthDp: Float get() = (hingeRightDp - hingeLeftDp).coerceAtLeast(0f)
    val hingeHeightDp: Float get() = (hingeBottomDp - hingeTopDp).coerceAtLeast(0f)
}

val LocalFoldInfo = staticCompositionLocalOf { FoldInfo() }

object FoldLayoutPolicy {
    private const val MIN_FOLD_PANE_DP = 240f

    /** Convert a FoldingFeature bounds rect (px) into dp fold posture. */
    fun fromFeature(
        windowWidthPx: Int,
        windowHeightPx: Int,
        density: Float,
        hingeLeftPx: Int,
        hingeTopPx: Int,
        hingeRightPx: Int,
        hingeBottomPx: Int,
        vertical: Boolean,
        halfOpened: Boolean,
        separating: Boolean,
    ): FoldInfo {
        if (density <= 0f || !separating) return FoldInfo()
        val clippedLeft = hingeLeftPx.coerceIn(0, windowWidthPx)
        val clippedRight = hingeRightPx.coerceIn(clippedLeft, windowWidthPx)
        val clippedTop = hingeTopPx.coerceIn(0, windowHeightPx)
        val clippedBottom = hingeBottomPx.coerceIn(clippedTop, windowHeightPx)
        if (clippedRight <= clippedLeft || clippedBottom <= clippedTop) return FoldInfo()
        return FoldInfo(
            halfOpened = halfOpened,
            verticalHinge = vertical,
            separating = true,
            hingeLeftDp = clippedLeft / density,
            hingeTopDp = clippedTop / density,
            hingeRightDp = clippedRight / density,
            hingeBottomDp = clippedBottom / density,
        )
    }

    /** Widths of the two panes around a vertical separating hinge, or null when not usable. */
    fun foldDualPaneWidths(maxWidthDp: Float, fold: FoldInfo): Pair<Float, Float>? {
        if (!fold.halfOpened || !fold.verticalHinge || !fold.separating) return null
        val left = fold.hingeLeftDp
        val right = maxWidthDp - fold.hingeRightDp
        if (left < MIN_FOLD_PANE_DP || right < MIN_FOLD_PANE_DP) return null
        return left to right
    }

    /**
     * Safe content insets for a tabletop (horizontal) fold: keep content in the usable
     * region above the hinge and reserve the lower half for controls/dock.
     */
    fun tabletopSafeHeightDp(maxHeightDp: Float, fold: FoldInfo): Float? {
        if (!fold.halfOpened || fold.verticalHinge || !fold.separating || !fold.hasHinge) return null
        if (fold.hingeTopDp < MIN_FOLD_PANE_DP) return null
        return fold.hingeTopDp.coerceAtMost(maxHeightDp)
    }
}
