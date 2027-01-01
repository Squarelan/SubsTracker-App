package dev.sqdevs.substracker.design.glass

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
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
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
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
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import kotlin.math.abs
import kotlin.math.roundToInt

data class DockItem(val id: DockId, val label: String, val icon: ImageVector)

/** Pure continuous drag math shared with unit tests (fractional slots, over-drag resistance, one commit). */
object DockDragMath {
    fun continuousPosition(startSlot: Float, deltaSlots: Float, count: Int): Float {
        if (count <= 0) return 0f
        val max = (count - 1).toFloat()
        val raw = startSlot + deltaSlots
        return when {
            raw < 0f -> -(kotlin.math.sqrt(-raw) * 0.35f).coerceAtMost(0.5f)
            raw > max -> max + kotlin.math.sqrt(raw - max) * 0.35f
            else -> raw
        }
    }
    fun previewIndex(position: Float, count: Int): Int =
        if (count <= 0) 0 else position.roundToInt().coerceIn(0, count - 1)
    fun shouldCommit(previewIndex: Int, selectedIndex: Int): Boolean = previewIndex != selectedIndex
    fun slotCount(count: Int): Int = count.coerceAtLeast(1)
}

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
    val foregroundDark = LocalGlassForegroundDark.current
    val colors = AppTheme.colors
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    val layoutDirection = LocalLayoutDirection.current
    val glassAllowed = source != null && env.tier.allowsBackdrop && !env.reduceMotion
    UseGlassBackdrop(source, active = glassAllowed)
    val opticalReady = glassAllowed && source?.controller?.active == true

    LaunchedEffect(prefs.preset, prefs.material, prefs.height, prefs.widthPercent, prefs.sideMargin, prefs.floating) {
        source?.invalidate()
    }
    val specBase = GlassSpecResolver.resolve(GlassSurfaceRole.DOCK_BASE, dark, prefs, glassAllowed, env.reduceMotion)
    val interactions = remember(items) { items.map { MutableInteractionSource() } }
    val pressedStates = interactions.map { it.collectIsPressedAsState().value }
    val anyPressed = pressedStates.any { it }

    var dragging by remember { mutableStateOf(false) }
    var dragPos by remember { mutableFloatStateOf(selectedIndex.coerceAtLeast(0).toFloat()) }
    var dragStartPos by remember { mutableFloatStateOf(selectedIndex.coerceAtLeast(0).toFloat()) }
    var dragAccum by remember { mutableFloatStateOf(0f) }
    var previewIndex by remember { mutableIntStateOf(selectedIndex.coerceAtLeast(0)) }
    var dragVelocity by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(dragging) { source?.invalidate() }
    LaunchedEffect(selectedIndex) { if (!dragging) { dragPos = selectedIndex.toFloat(); previewIndex = selectedIndex } }

    val pressProgress by animateFloatAsState(
        targetValue = if (dragging || anyPressed) 1f else 0f,
        animationSpec = if (env.reduceMotion || prefs.motion == DockMotion.STATIC) tween(0) else tween(90),
        label = "dockPress",
    )
    val motionSpec: androidx.compose.animation.core.FiniteAnimationSpec<Float> = when {
        env.reduceMotion || prefs.motion == DockMotion.STATIC -> tween(0)
        prefs.motion == DockMotion.BOUNCY -> spring(dampingRatio = 0.55f, stiffness = 420f)
        else -> spring(dampingRatio = 0.78f, stiffness = 500f)
    }
    val animatedPos by animateFloatAsState(
        targetValue = if (dragging) dragPos else selectedIndex.coerceAtLeast(0).toFloat(),
        animationSpec = if (dragging) tween(0) else motionSpec,
        label = "dockIndicator",
    )
    val indicatorPos = if (dragging) dragPos else animatedPos
    val hasSelection = selectedIndex in items.indices
    val interactionProgress = maxOf(pressProgress, if (dragging) 1f else 0f)
    val specIndicator = GlassSpecResolver.resolve(
        GlassSurfaceRole.DOCK_INDICATOR, dark, prefs, glassAllowed, env.reduceMotion,
        dragProgress = interactionProgress,
    )
    val specInd = specIndicator.copy(
        refractionAmountDp = if (interactionProgress > 0.005f) specIndicator.refractionAmountDp else 0f,
        refractionHeightDp = if (interactionProgress > 0.005f) specIndicator.refractionHeightDp else 0f,
        chromaticAberration = if (interactionProgress > 0.005f) specIndicator.chromaticAberration else 0f,
    )

    BoxWithConstraints(modifier) {
        val heightDp: Dp = prefs.height.dp
        val floating = prefs.floating
        val sideMargin = if (floating) prefs.sideMargin.dp else 0.dp
        val widthDp: Dp = if (floating && prefs.widthPercent != null) {
            (maxWidth - sideMargin * 2) * (prefs.widthPercent!! / 100f)
        } else {
            maxWidth - sideMargin * 2
        }
        val count = items.size
        val shellHPad = 8.dp
        // Single source of truth for measured track width: Row inner width divided by slots.
        val slotWidth: Dp = ((widthDp - shellHPad * 2) / count).coerceAtLeast(1.dp)
        val slotPx = with(density) { slotWidth.toPx() }.coerceAtLeast(1f)
        val indicatorWidth = (slotWidth - 6.dp).coerceAtLeast(1.dp)
        val indicatorHeight = (heightDp - 10.dp).coerceAtLeast(1.dp)
        val widthPx = with(density) { widthDp.toPx() }
        val heightPx = with(density) { heightDp.toPx() }
        val shellShape = RoundedCornerShape(heightDp / 2)
        val indicatorShape = RoundedCornerShape(indicatorHeight / 2)
        val effectivePos: Float = if (layoutDirection == LayoutDirection.Rtl && !dragging) {
            (count - 1 - selectedIndex.coerceIn(0, count - 1)).toFloat()
        } else indicatorPos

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
                val stretch = if (dragging) (abs(dragVelocity) * 0.35f).coerceIn(0f, 0.12f) else 0f
                Box(
                    Modifier
                        .offset {
                            IntOffset((shellHPad.toPx() + slotPx * effectivePos + 3.dp.toPx()).roundToInt(), 5.dp.roundToPx())
                        }
                        .width(indicatorWidth)
                        .height(indicatorHeight)
                        .testTag("dock-indicator")
                        .graphicsLayer {
                            transformOrigin = TransformOrigin.Center
                            scaleX = 1f + 0.06f * interactionProgress + stretch
                            scaleY = 1f - 0.04f * interactionProgress - stretch * 0.4f
                        }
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
                    .pointerInput(count, prefs.drag, prefs.haptics, slotPx, selectedIndex) {
                        if (!prefs.drag || count <= 1) return@pointerInput
                        detectHorizontalDragGestures(
                            onDragStart = {
                                dragging = true
                                dragStartPos = selectedIndex.coerceIn(0, count - 1).toFloat()
                                dragPos = dragStartPos
                                dragAccum = 0f
                                previewIndex = selectedIndex.coerceIn(0, count - 1)
                                dragVelocity = 0f
                            },
                            onHorizontalDrag = { change, amount ->
                                change.consume()
                                val dir = if (layoutDirection == LayoutDirection.Rtl) -1f else 1f
                                val deltaSlots = (amount * dir) / slotPx
                                dragAccum += deltaSlots
                                dragPos = DockDragMath.continuousPosition(dragStartPos, dragAccum, count)
                                dragVelocity = deltaSlots
                                val idx = DockDragMath.previewIndex(dragPos, count)
                                if (idx != previewIndex) {
                                    previewIndex = idx
                                    if (prefs.haptics && !env.reduceMotion && prefs.motion != DockMotion.STATIC) {
                                        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    }
                                }
                            },
                            onDragEnd = {
                                dragging = false
                                dragVelocity = 0f
                                dragAccum = 0f
                                if (DockDragMath.shouldCommit(previewIndex, selectedIndex)) {
                                    onSelect(previewIndex) // exactly one commit per gesture
                                } else {
                                    dragPos = selectedIndex.toFloat()
                                }
                            },
                            onDragCancel = {
                                dragging = false
                                dragVelocity = 0f
                                dragAccum = 0f
                                previewIndex = selectedIndex
                                dragPos = selectedIndex.toFloat()
                            },
                        )
                    },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                items.forEachIndexed { index, item ->
                    val isSelected = index == selectedIndex
                    val previewSelected = if (dragging) index == previewIndex else isSelected
                    val showLabel = prefs.labels != DockLabels.ICONS
                    val showIcon = prefs.labels != DockLabels.TEXT
                    val contentColor = when {
                        previewSelected -> colors.accent
                        opticalReady -> if (foregroundDark) Color(0xFF101318).copy(alpha = 0.86f) else Color.White.copy(alpha = 0.86f)
                        else -> colors.secondaryText
                    }
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .selectable(
                                selected = isSelected, role = Role.Tab,
                                interactionSource = interactions[index], indication = null,
                                onClick = { if (isSelected) onReselect(index) else onSelect(index) },
                            )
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
                            Icon(
                                item.icon, null, tint = contentColor,
                                modifier = Modifier.size(if (showLabel) 23.dp else 26.dp)
                                    .graphicsLayer {
                                        val pressScale = if (previewSelected) 1.06f else 1f
                                        val itemPress = if (pressedStates.getOrElse(index) { false }) 0.94f else 1f
                                        scaleX = pressScale * itemPress
                                        scaleY = pressScale * itemPress
                                    },
                            )
                        }
                        if (showLabel) {
                            Spacer(Modifier.height(2.dp))
                            Text(
                                item.label, color = contentColor, fontSize = 10.sp,
                                fontWeight = if (previewSelected) FontWeight.Bold else FontWeight.Normal,
                                maxLines = 1, overflow = TextOverflow.Clip,
                            )
                        }
                    }
                }
            }
        }
    }
}
