package dev.sqdevs.substracker.design.glass

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.theme.AppTheme

/** Adaptive navigation policy shared by ScreenScaffold and dual-pane shell. */
object AdaptiveLayout {
    const val SIDE_RAIL_MIN_WIDTH_DP = 720f
    const val SIDE_RAIL_MIN_HEIGHT_DP = 600f
    const val RAIL_EXPANDED_MIN_WIDTH_DP = 1080f
    const val DUAL_PANE_MIN_AVAILABLE_DP = 880f

    fun shouldUseSideRail(widthDp: Float, heightDp: Float): Boolean =
        widthDp >= SIDE_RAIL_MIN_WIDTH_DP && heightDp >= SIDE_RAIL_MIN_HEIGHT_DP

    fun expandedRail(widthDp: Float): Boolean = widthDp >= RAIL_EXPANDED_MIN_WIDTH_DP

    fun sideRailWidthDp(widthDp: Float): Int = if (expandedRail(widthDp)) 196 else 80

    fun sideRailWidthForDualPaneDp(widthDp: Float): Int {
        if (!shouldUseSideRail(widthDp, SIDE_RAIL_MIN_HEIGHT_DP)) return 0
        // Expand the rail only if the remaining content can still hold a dual pane.
        return if (expandedRail(widthDp) && widthDp - 196f - 40f >= DUAL_PANE_MIN_AVAILABLE_DP) 196 else 80
    }

    fun availableDualPaneWidthDp(widthDp: Float): Float {
        val rail = sideRailWidthForDualPaneDp(widthDp)
        val chrome = if (rail > 0) 40f else 0f
        return widthDp - rail - chrome
    }

    fun shouldUseDualPane(widthDp: Float, heightDp: Float, subscriptionsTab: Boolean): Boolean =
        subscriptionsTab && shouldUseSideRail(widthDp, heightDp) &&
            availableDualPaneWidthDp(widthDp) >= DUAL_PANE_MIN_AVAILABLE_DP
}

/** Tablet side navigation rail; collapsed (80dp) shows icon+short label, expanded (196dp) row layout. */
@Composable
fun SideRail(
    items: List<DockItem>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    onReselect: (Int) -> Unit,
    expanded: Boolean,
    modifier: Modifier = Modifier,
) {
    if (items.isEmpty()) return
    val colors = AppTheme.colors
    val width = if (expanded) 188.dp else 72.dp
    Column(
        modifier = modifier.width(width).clip(RoundedCornerShape(28.dp))
            .background(colors.cardSurface.copy(alpha = 0.96f))
            .padding(horizontal = if (expanded) 10.dp else 6.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        items.forEachIndexed { index, item ->
            val selected = index == selectedIndex
            val contentColor = if (selected) colors.accent else colors.secondaryText
            if (expanded) {
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp))
                        .background(if (selected) colors.accent.copy(alpha = 0.13f) else androidx.compose.ui.graphics.Color.Transparent)
                        .selectable(selected = selected, role = Role.Tab, onClick = {
                            if (selected) onReselect(index) else onSelect(index)
                        })
                        .clearAndSetSemantics {
                            contentDescription = item.label
                            role = Role.Tab
                            this.selected = selected
                            onClick(label = item.label) {
                                if (selected) onReselect(index) else onSelect(index)
                                true
                            }
                        }
                        .padding(horizontal = 12.dp, vertical = 13.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(item.icon, contentDescription = null, tint = contentColor, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.width(12.dp))
                    Text(
                        item.label, color = if (selected) colors.onBackground else colors.secondaryText,
                        fontSize = 14.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1, overflow = TextOverflow.Ellipsis,
                    )
                }
            } else {
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp))
                        .background(if (selected) colors.accent.copy(alpha = 0.13f) else androidx.compose.ui.graphics.Color.Transparent)
                        .selectable(selected = selected, role = Role.Tab, onClick = {
                            if (selected) onReselect(index) else onSelect(index)
                        })
                        .clearAndSetSemantics {
                            contentDescription = item.label
                            role = Role.Tab
                            this.selected = selected
                            onClick(label = item.label) {
                                if (selected) onReselect(index) else onSelect(index)
                                true
                            }
                        }
                        .padding(vertical = 10.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Icon(item.icon, contentDescription = item.label, tint = contentColor, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.height(4.dp))
                    Text(
                        item.label.take(4), color = if (selected) colors.onBackground else colors.secondaryText,
                        fontSize = 10.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 1, overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}
