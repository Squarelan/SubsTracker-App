package dev.sqdevs.substracker.design.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens

/**
 * iOS InsetGrouped list container: one continuous rounded background block with
 * inset hairline dividers starting from the primary text x-offset and no trailing divider.
 */
@Composable
fun ReferenceSection(
    modifier: Modifier = Modifier,
    header: String? = null,
    headerTrailing: String? = null,
    footer: String? = null,
    cornerRadius: Dp = IosReferenceTokens.GroupedCardRadius,
    content: @Composable ColumnScope.() -> Unit,
) {
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    Column(modifier.fillMaxWidth()) {
        if (!header.isNullOrBlank() || !headerTrailing.isNullOrBlank()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                if (!header.isNullOrBlank()) {
                    Text(
                        text = header,
                        color = palette.secondaryLabel,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                } else {
                    Spacer(Modifier.weight(1f))
                }
                if (!headerTrailing.isNullOrBlank()) {
                    Text(
                        text = headerTrailing,
                        color = palette.tertiaryLabel,
                        fontSize = 12.sp,
                    )
                }
            }
        }
        Column(
            Modifier.fillMaxWidth()
                .clip(RoundedCornerShape(cornerRadius))
                .background(palette.groupedSurface),
            content = content,
        )
        if (!footer.isNullOrBlank()) {
            Text(
                text = footer,
                color = palette.secondaryLabel,
                fontSize = 12.sp,
                lineHeight = 17.sp,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
            )
        }
    }
}

/** Inset hairline matching iOS grouped separator thickness (0.5dp) and text-aligned start inset. */
@Composable
fun ReferenceHairline(
    startInset: Dp = 16.dp,
    endInset: Dp = 0.dp,
    color: Color? = null,
) {
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    Box(
        Modifier.fillMaxWidth()
            .padding(start = startInset, end = endInset)
            .height(IosReferenceTokens.SeparatorThickness)
            .background(color ?: palette.separator),
    )
}
