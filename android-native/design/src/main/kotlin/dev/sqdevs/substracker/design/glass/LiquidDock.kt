package dev.sqdevs.substracker.design.glass

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import kotlin.math.roundToInt

data class DockItem(val id: DockId, val label: String, val icon: ImageVector)

@Composable
fun LiquidDock(
    items: List<DockItem>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    onReselect: (Int) -> Unit,
    prefs: NavigationPreferences,
    modifier: Modifier = Modifier,
    lumaEstimate: Float? = null,
) {
    if (items.isEmpty()) return
    val env = LocalGlassEnvironment.current
    val source = LocalBackdropSource.current
    val dark = AppTheme.isDark
    val colors = AppTheme.colors
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    val glassAllowed = source != null && env.tier.allowsBackdrop && !env.reduceMotion
    UseGlassBackdrop(source, active = glassAllowed)
    val opticalReady = glassAllowed && source?.controller?.active == true

    LaunchedEffect(prefs.preset, prefs.material, prefs.height, prefs.widthPercent, prefs.sideMargin) {
        source?.invalidate()
    }
    val specBase = GlassSpecResolver.resolve(GlassSurfaceRole.DOCK_BASE, dark, prefs, glassAllowed, env.reduceMotion)
    val specIndicator = GlassSpecResolver.resolve(GlassSurfaceRole.DOCK_INDICATOR, dark, prefs, glassAllowed, env.reduceMotion, dragProgress = 0.8f)
    val readability = rememberReadabilityController(initialDark = !dark)
    val darkForeground = readability.update(lumaEstimate ?: if (dark) 0.20f else 0.82f, android.os.SystemClock.uptimeMillis())
    val contentColor = if (opticalReady) {
        if (darkForeground) Color(0xFF101318) else Color.White
    } else colors.onBackground

    BoxWithConstraints(modifier) {
        val heightDp: Dp = prefs.height.dp
        val widthDp: Dp = if (prefs.widthPercent != null) maxWidth * (prefs.widthPercent!! / 100f) else maxWidth
        val sideMargin = prefs.sideMargin.dp
        val count = items.size
        val shellHPad = 8.dp
        val itemWidth = (widthDp - shellHPad * 2) / count
        val indicatorWidth = itemWidth - 6.dp
        val indicatorHeight = heightDp - 10.dp
        val widthPx = with(density) { widthDp.toPx() }
        val heightPx = with(density) { heightDp.toPx() }
        val shellShape = RoundedCornerShape(heightDp / 2)
        val indicatorShape = RoundedCornerShape(indicatorHeight / 2)

        var dragging by remember { mutableStateOf(false) }
        LaunchedEffect(dragging) { source?.invalidate() }
        var dragAccum by remember { mutableFloatStateOf(0f) }
        var previewIndex by remember { mutableIntStateOf(selectedIndex) }
        val hasSelection = selectedIndex in items.indices
        val target = if (dragging) previewIndex.toFloat() else selectedIndex.coerceAtLeast(0).toFloat()
        val indicatorPos by animateFloatAsState(
            targetValue = target,
            animationSpec = when (prefs.motion) {
                DockMotion.STATIC -> tween(0)
                DockMotion.BOUNCY -> spring(dampingRatio = 0.55f, stiffness = 420f)
                DockMotion.STANDARD -> spring(dampingRatio = 0.78f, stiffness = 500f)
            },
            label = "dockIndicator",
        )
        val dragProgress by animateFloatAsState(if (dragging) 1f else 0f, tween(120), label = "dockDrag")
        val specInd = specIndicator.copy(
            refractionAmountDp = if (dragging && hasSelection) specIndicator.refractionAmountDp else 0f,
            refractionHeightDp = if (dragging && hasSelection) specIndicator.refractionHeightDp else 0f,
            chromaticAberration = if (dragging && hasSelection) specIndicator.chromaticAberration else 0f,
        )

        Box(
            Modifier
                .padding(horizontal = sideMargin)
                .width(widthDp)
                .height(heightDp)
        ) {
            GlassSurface(
                source = source,
                tier = env.tier,
                shape = shellShape,
                widthPx = widthPx,
                heightPx = heightPx,
                radiusPx = heightPx / 2f,
                spec = specBase,
                modifier = Modifier.matchParentSize(),
            )

            if (hasSelection) {
                Box(
                    Modifier
                        .offset { IntOffset((shellHPad.toPx() + itemWidth.toPx() * indicatorPos + 3.dp.toPx()).roundToInt(), 5.dp.roundToPx()) }
                        .width(indicatorWidth)
                        .height(indicatorHeight)
                ) {
                    GlassSurface(
                        source = source,
                        tier = env.tier,
                        shape = indicatorShape,
                        widthPx = with(density) { indicatorWidth.toPx() },
                        heightPx = with(density) { indicatorHeight.toPx() },
                        radiusPx = with(density) { indicatorHeight.toPx() } / 2f,
                        spec = specInd,
                        modifier = Modifier.matchParentSize(),
                    )
                }
            }

            Row(
                Modifier
                    .fillMaxWidth()
                    .height(heightDp)
                    .padding(horizontal = shellHPad)
                    .pointerInput(count, prefs.drag) {
                        if (!prefs.drag || count <= 1) return@pointerInput
                        val slot = itemWidth.toPx()
                        detectHorizontalDragGestures(
                            onDragStart = { dragging = true; dragAccum = 0f; previewIndex = selectedIndex.coerceIn(0, count - 1) },
                            onHorizontalDrag = { change, amount ->
                                change.consume()
                                dragAccum += amount
                                val idx = (selectedIndex + dragAccum / slot).roundToInt().coerceIn(0, count - 1)
                                if (idx != previewIndex) {
                                    previewIndex = idx
                                    if (prefs.haptics) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                }
                            },
                            onDragEnd = {
                                dragging = false
                                if (previewIndex != selectedIndex) onSelect(previewIndex)
                            },
                            onDragCancel = { dragging = false; previewIndex = selectedIndex },
                        )
                    },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                items.forEachIndexed { index, item ->
                    val isSelected = index == selectedIndex
                    val showLabel = prefs.labels != DockLabels.ICONS
                    val showIcon = prefs.labels != DockLabels.TEXT
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .selectable(selected = isSelected, role = Role.Tab, onClick = {
                                if (isSelected) onReselect(index) else onSelect(index)
                            })
                            .clearAndSetSemantics {
                                contentDescription = item.label
                                role = Role.Tab
                                this.selected = isSelected
                                onClick(label = item.label) {
                                    if (isSelected) onReselect(index) else onSelect(index)
                                    true
                                }
                            },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        if (showIcon) {
                            Icon(item.icon, null, tint = contentColor, modifier = Modifier.size(if (showLabel) 23.dp else 26.dp))
                        }
                        if (showLabel) {
                            Spacer(Modifier.height(2.dp))
                            Text(
                                item.label, color = contentColor, fontSize = 10.sp,
                                fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                                maxLines = 1, overflow = TextOverflow.Clip,
                            )
                        }
                    }
                }
            }
        }
    }
}
