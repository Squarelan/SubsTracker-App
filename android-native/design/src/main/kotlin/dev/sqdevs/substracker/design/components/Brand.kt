package dev.sqdevs.substracker.design.components

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.annotation.DrawableRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.draw.clip
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.sqdevs.substracker.design.R
import dev.sqdevs.substracker.design.theme.AppTheme

/** Explicit light/dark brand assets; never relies on system night qualifier when app theme differs. */
object BrandAssets {
    const val CLIP_FRACTION = 0.235f

    @DrawableRes
    fun markRes(dark: Boolean): Int = if (dark) R.drawable.brand_mark_dark else R.drawable.brand_mark_light
}

/** R2 S-calendar brand resource, never tinted by theme and never nested in as adaptive icon. */
@Composable
fun BrandMark(size: Dp = 64.dp, modifier: Modifier = Modifier, contentDescription: String? = "SubsTracker") {
    val dark = AppTheme.isDark
    Image(
        painter = painterResource(BrandAssets.markRes(dark)),
        contentDescription = contentDescription,
        modifier = modifier.size(size).clip(RoundedCornerShape(size * BrandAssets.CLIP_FRACTION)),
    )
}
