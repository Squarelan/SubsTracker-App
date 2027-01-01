package dev.sqdevs.substracker.design.components

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.sqdevs.substracker.design.R

/** R2 S-calendar brand resource, never tinted by theme and never nested in as adaptive icon. */
@Composable
fun BrandMark(size: Dp = 64.dp, modifier: Modifier = Modifier) {
    Image(
        painter = painterResource(R.drawable.brand_mark),
        contentDescription = "SubsTracker",
        modifier = modifier.size(size),
    )
}
