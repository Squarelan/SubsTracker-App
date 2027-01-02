// Clean-room Apache 2.0 liquid glass bottom navigation bar built on top.yukonga.miuix.kmp:miuix-blur:0.9.4.
// Preserves all NavigationPreferences settings (order, hidden, labels, search, scroll, floating, height,
// widthPercent, sideMargin, bottomGap, drag, haptics, motion, presets, and 8 material tuning parameters).

package dev.sqdevs.substracker.design.glass

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.dropShadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.shadow.Shadow
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.util.lerp
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.DockScrollMode
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import top.yukonga.miuix.kmp.blur.LayerBackdrop
import top.yukonga.miuix.kmp.blur.blur
import top.yukonga.miuix.kmp.blur.drawBackdrop
import top.yukonga.miuix.kmp.blur.layerBackdrop
import top.yukonga.miuix.kmp.blur.rememberLayerBackdrop
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * 3-layer liquid glass bottom bar powered by `miuix-blur:0.9.4`:
 * 1) Outer glass base sampling [backdrop] (vibrancy + blur + SDF lens + gravity specular highlight + drop shadow).
 * 2) Hidden magnified active-color tab layer recorded into `tabsBackdrop`.
 * 3) Active droplet pill sampling `CombinedLayerBackdrop(backdrop, tabsBackdrop)` with depth refraction,
 *    7-tap chromatic dispersion, specular sweep, and inner thickness shadow on press/drag.
 */
@Composable
fun LiquidGlassDockSurface(
    items: List<DockItem>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    onReselect: (Int) -> Unit,
    prefs: NavigationPreferences,
    backdrop: LayerBackdrop,
    modifier: Modifier = Modifier,
    searchPlacement: DockSearch = DockSearch.TOP,
    onSearch: (() -> Unit)? = null,
) {
    if (items.isEmpty()) return
    val dark = AppTheme.isDark
    val colors = AppTheme.colors
    val iosPalette = IosReferenceTokens.palette(dark)
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val env = LocalGlassEnvironment.current
    val scrollCollapse = LocalDockCollapse.current.floatValue
    val scope = rememberCoroutineScope()

    val params = remember(prefs, dark) { resolveLiquidGlassDockParams(prefs, dark) }
    val noMotion = env.reduceMotion || prefs.motion == DockMotion.STATIC
    val gravityAngle = rememberQuantizedGravityAngle(enabled = !noMotion)

    val inlineSearch = searchPlacement == DockSearch.INLINE && onSearch != null
    val slotCount = items.size + if (inlineSearch) 1 else 0
    val safeInitial = selectedIndex.coerceIn(0, (items.size - 1).coerceAtLeast(0))

    val controller = remember { DockMotionController(safeInitial, items.size) }
    val positionAnim = remember { Animatable(safeInitial.toFloat()) }
    var settleJob by remember { mutableStateOf<Job?>(null) }

    var isPressedDown by remember { mutableStateOf(false) }
    var isDragging by remember { mutableStateOf(false) }
    var previewIndex by remember { mutableIntStateOf(safeInitial) }
    val dragPosSlotsState = remember { mutableFloatStateOf(safeInitial.toFloat()) }
    var targetStretch by remember { mutableFloatStateOf(0f) }
    var touchPoint by remember { mutableStateOf(Offset.Unspecified) }
    var rowWidthPx by remember { mutableFloatStateOf(1f) }

    val interactions = remember(items) { items.map { MutableInteractionSource() } }
    val pressedStates = interactions.map { it.collectIsPressedAsState().value }
    val anyPressed = pressedStates.any { it }

    val currentSelected by rememberUpdatedState(selectedIndex)
    val currentMotion by rememberUpdatedState(prefs.motion)
    val currentNoMotion by rememberUpdatedState(noMotion)
    val currentOnSelect by rememberUpdatedState(onSelect)

    fun launchSettle(fromSlots: Float, targetSlot: Int, velocitySlotsPerSec: Float) {
        settleJob?.cancel()
        val spec = when {
            currentNoMotion -> tween<Float>(0)
            currentMotion == DockMotion.BOUNCY -> spring(dampingRatio = 0.72f, stiffness = 480f)
            else -> spring(dampingRatio = 0.88f, stiffness = 550f)
        }
        settleJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
            positionAnim.snapTo(fromSlots)
            isDragging = false
            try {
                positionAnim.animateTo(
                    targetValue = targetSlot.toFloat(),
                    animationSpec = spec,
                    initialVelocity = velocitySlotsPerSec,
                )
            } finally {
                controller.onSettleFinished()
            }
        }
    }

    LaunchedEffect(prefs.motion, env.reduceMotion, items.size) {
        if (items.size != controller.itemCount || noMotion) {
            settleJob?.cancel()
            val safe = currentSelected.coerceIn(0, (items.size - 1).coerceAtLeast(0))
            controller.onResetForConfigChange(safe, items.size)
            isPressedDown = false
            isDragging = false
            previewIndex = safe
            dragPosSlotsState.floatValue = safe.toFloat()
            targetStretch = 0f
            positionAnim.snapTo(safe.toFloat())
        }
    }

    LaunchedEffect(selectedIndex, items.size) {
        val shouldAnimate = controller.onExternalSelection(selectedIndex, items.size)
        if (shouldAnimate) {
            val safe = selectedIndex.coerceIn(0, (items.size - 1).coerceAtLeast(0))
            previewIndex = safe
            targetStretch = 0f
            launchSettle(positionAnim.value, safe, velocitySlotsPerSec = 0f)
        } else if (!isDragging) {
            previewIndex = controller.previewIndex
        }
    }

    val pressAnim = animateFloatAsState(
        targetValue = if (isDragging || isPressedDown || anyPressed) 1f else 0f,
        animationSpec = if (noMotion) tween(0) else spring(
            dampingRatio = Spring.DampingRatioNoBouncy,
            stiffness = if (isDragging || isPressedDown || anyPressed) 900f else 420f,
        ),
        label = "liquidDockPress",
    )
    val smoothStretch = animateFloatAsState(
        targetValue = if (isDragging) targetStretch else 0f,
        animationSpec = if (noMotion) tween(0) else tween(if (isDragging) 60 else 150),
        label = "liquidDockStretch",
    )

    val hideFactor = if (prefs.effectiveScroll == DockScrollMode.HIDE) {
        smoothstep(0.35f, 0.75f, scrollCollapse)
    } else 0f
    val compactFactor = if (prefs.effectiveScroll == DockScrollMode.COMPACT) {
        0.24f * smoothstep(0.25f, 0.75f, scrollCollapse)
    } else 0f

    val outerHeightDp = (prefs.height.toFloat() * (1f - compactFactor)).coerceIn(48f, 76f).dp
    val outerShape = if (prefs.floating) CircleShape else RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp)
    val surfaceTintColor = if (dark) Color(0xFF1C1C1E) else Color(0xFFF6F6F9)
    val restingPillColor = if (dark) Color.White else Color.Black
    val showLabel = prefs.labels != DockLabels.ICONS && compactFactor < 0.14f
    val showIcon = prefs.labels != DockLabels.TEXT

    // Second backdrop capturing the hidden active-color magnified tab row.
    val tabsBackdrop = rememberLayerBackdrop {
        drawContent()
    }
    val combinedBackdrop = remember(backdrop, tabsBackdrop) {
        CombinedLayerBackdrop(backdrop, tabsBackdrop)
    }

    val horizontalPadding = if (prefs.floating) prefs.sideMargin.dp else 0.dp
    val innerPad = 4.dp

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .graphicsLayer {
                translationY = hideFactor * (outerHeightDp.toPx() + 28.dp.toPx())
                alpha = (1f - hideFactor).coerceIn(0f, 1f)
            }
            .padding(horizontal = horizontalPadding),
        contentAlignment = Alignment.Center,
    ) {
        val targetWidthModifier = if (prefs.floating && prefs.widthPercent != null) {
            Modifier.fillMaxWidth(prefs.widthPercent!!.coerceIn(74, 98) / 100f)
        } else {
            Modifier.fillMaxWidth()
        }

        val shadowModifier = if (prefs.floating) {
            Modifier.dropShadow(
                shape = outerShape,
                shadow = Shadow(
                    radius = 10.dp,
                    color = Color.Black.copy(alpha = if (dark) 0.22f else 0.10f),
                ),
            )
        } else Modifier

        Box(
            modifier = targetWidthModifier
                .height(outerHeightDp)
                .then(shadowModifier)
                .drawBackdrop(
                    backdrop = backdrop,
                    shape = { outerShape },
                    effects = {
                        // Patch #2: keep generous sampling margin covering refraction + press inflation.
                        val minPad = (params.baseRefractionDp + params.pressInflateDp + 4f).dp.toPx()
                        padding = maxOf(padding, minPad)
                        liquidVibrancy(params.vibrancySaturation)
                        if (params.blurDp > 0.2f) {
                            blur(params.blurDp.dp.toPx())
                        }
                        if (params.baseRefractionDp > 0.5f) {
                            liquidLens(
                                refractionHeightPx = params.baseRefractionDp.dp.toPx(),
                                refractionAmountPx = params.baseRefractionDp.dp.toPx(),
                            )
                        }
                    },
                    highlight = {
                        val a = params.baseHighlightAlpha
                        if (a > 0.01f) {
                            buildLiquidSpecularHighlight(
                                angleRad = gravityAngle.value - (PI.toFloat() / 4f),
                                width = 1.dp,
                                alpha = a,
                                dark = dark,
                            )
                        } else null
                    },
                    layerBlock = {
                        val p = pressAnim.value
                        val inflate = if (size.width > 0f && params.pressInflateDp > 0f) {
                            1f + (params.pressInflateDp.dp.toPx() * p) / size.width
                        } else 1f
                        scaleX = inflate
                        scaleY = inflate
                        val pos = if (isDragging) dragPosSlotsState.floatValue else positionAnim.value
                        val maxSlot = (items.size - 1).coerceAtLeast(0).toFloat()
                        translationX = rubberBandDisplacement(pos, maxSlot, params.rubberBandDp).dp.toPx()
                    },
                    onDrawSurface = {
                        drawRect(surfaceTintColor.copy(alpha = params.baseTintAlpha))
                        val p = pressAnim.value
                        if (p > 0.01f && touchPoint != Offset.Unspecified) {
                            drawFingertipGlow(touchPoint, radiusPx = 58.dp.toPx(), intensity = p)
                        }
                    },
                )
                .padding(innerPad)
                .onSizeChanged { rowWidthPx = it.width.coerceAtLeast(1).toFloat() }
                .pointerInput(prefs.drag, noMotion, items.size, slotCount, isRtl) {
                    if (!prefs.drag || noMotion || items.size <= 1) return@pointerInput
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        touchPoint = down.position
                        isPressedDown = true
                        var dragStarted = false
                        var lastUptimeMs = down.uptimeMillis
                        var initialOverSlop = 0f

                        val dragStart = awaitHorizontalTouchSlopOrCancellation(down.id) { change, over ->
                            change.consume()
                            initialOverSlop = over
                            touchPoint = change.position
                            lastUptimeMs = change.uptimeMillis
                            dragStarted = true
                        }
                        if (!dragStarted || dragStart == null) {
                            isPressedDown = false
                            return@awaitEachGesture
                        }

                        val slotPx = (rowWidthPx / slotCount.coerceAtLeast(1)).coerceAtLeast(1f)
                        settleJob?.cancel()
                        val startPos = if (isDragging) dragPosSlotsState.floatValue else positionAnim.value
                        controller.onDragStart(startPos, currentSelected, items.size, dragStart.uptimeMillis)
                        isDragging = true
                        dragPosSlotsState.floatValue = controller.dragPosSlots
                        val firstPreview = if (initialOverSlop != 0f) {
                            controller.onDragDelta(initialOverSlop, slotPx, isRtl, dragStart.uptimeMillis)
                        } else controller.previewIndex
                        previewIndex = firstPreview
                        dragPosSlotsState.floatValue = controller.dragPosSlots
                        targetStretch = controller.velocityStretch()
                        if (firstPreview != currentSelected && prefs.haptics) {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                        }

                        val finished = horizontalDrag(down.id) { change ->
                            val dx = change.positionChange().x
                            change.consume()
                            touchPoint = change.position
                            lastUptimeMs = change.uptimeMillis
                            val nextPreview = controller.onDragDelta(dx, slotPx, isRtl, change.uptimeMillis)
                            dragPosSlotsState.floatValue = controller.dragPosSlots
                            targetStretch = controller.velocityStretch()
                            if (nextPreview != previewIndex) {
                                previewIndex = nextPreview
                                if (prefs.haptics) {
                                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                }
                            }
                        }
                        isPressedDown = false
                        targetStretch = 0f
                        if (finished) {
                            val upMs = currentEvent.changes.firstOrNull { it.id == down.id }?.uptimeMillis ?: lastUptimeMs
                            val decision = controller.onDragEnd(upMs)
                            launchSettle(decision.fromSlots, decision.targetSlot, decision.velocitySlotsPerSec)
                            if (decision.shouldCommit) {
                                currentOnSelect(decision.targetSlot)
                            }
                        } else {
                            val decision = controller.onDragCancel()
                            previewIndex = decision.targetSlot
                            launchSettle(decision.fromSlots, decision.targetSlot, 0f)
                        }
                    }
                },
        ) {
            val slotWidthDp = with(density) { (rowWidthPx / slotCount.coerceAtLeast(1)).toDp() }
            val activePos = if (isDragging) dragPosSlotsState.floatValue else positionAnim.value
            val visualSlotIndex = if (isRtl) (slotCount - 1) - activePos else activePos
            val pillOffsetPx = (visualSlotIndex * (rowWidthPx / slotCount.coerceAtLeast(1))).roundToInt()

            // Layer 3 (drawn under text at rest, refracts hidden magnified layer on press/drag):
            if (selectedIndex in items.indices) {
                val p = pressAnim.value
                val stretch = smoothStretch.value
                Box(
                    Modifier
                        .offset { IntOffset(pillOffsetPx, 0) }
                        .width(slotWidthDp)
                        .fillMaxHeight()
                        .graphicsLayer {
                            val baseScale = lerp(1f, params.pressedPillScale, p)
                            scaleX = baseScale * (1f + abs(stretch) * 0.14f)
                            scaleY = baseScale * (1f - abs(stretch) * 0.08f)
                            transformOrigin = TransformOrigin.Center
                        }
                        .drawBackdrop(
                            backdrop = combinedBackdrop,
                            shape = { CircleShape },
                            effects = {
                                if (p > 0.02f && params.pillRefractionDp > 0.5f) {
                                    val amount = (params.pillRefractionDp * p).dp.toPx()
                                    padding = maxOf(padding, amount + 12.dp.toPx())
                                    liquidLens(
                                        refractionHeightPx = amount * 0.8f,
                                        refractionAmountPx = amount,
                                        depthEffect = true,
                                        dispersion = params.pillDispersion * p,
                                    )
                                }
                            },
                            highlight = {
                                val a = params.pillHighlightAlpha * p
                                if (a > 0.01f) {
                                    buildLiquidSpecularHighlight(
                                        angleRad = gravityAngle.value + (PI.toFloat() / 2f),
                                        width = 1.dp,
                                        alpha = a,
                                        dark = dark,
                                    )
                                } else null
                            },
                            onDrawSurface = {
                                val restAlpha = params.pillRestingTintAlpha * (1f - p * 0.85f)
                                if (restAlpha > 0.005f) {
                                    drawRect(restingPillColor.copy(alpha = restAlpha))
                                }
                            },
                        )
                        .liquidInnerShadow(
                            shape = CircleShape,
                            radius = (8f * p).dp,
                            alpha = 0.15f * p,
                        ),
                )
            }

            // Hidden magnified active-color tab layer sampled by the dragging droplet pill.
            Row(
                Modifier
                    .fillMaxSize()
                    .alpha(0f)
                    .layerBackdrop(tabsBackdrop),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val magnify = lerp(1f, params.activeTabMagnifyScale, pressAnim.value)
                items.forEach { item ->
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .graphicsLayer {
                                scaleX = magnify
                                scaleY = magnify
                            },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        if (showIcon) {
                            Icon(item.icon, null, tint = colors.accent, modifier = Modifier.size(if (showLabel) 23.dp else 26.dp))
                        }
                        if (showLabel) {
                            Spacer(Modifier.height(2.dp))
                            Text(item.label, color = colors.accent, fontSize = 10.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Clip)
                        }
                    }
                }
                if (inlineSearch) {
                    Column(
                        Modifier.weight(1f).fillMaxHeight(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        if (showIcon) Icon(Icons.Rounded.Search, null, tint = colors.accent, modifier = Modifier.size(if (showLabel) 23.dp else 26.dp))
                        if (showLabel) {
                            Spacer(Modifier.height(2.dp))
                            Text("搜索", color = colors.accent, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Clip)
                        }
                    }
                }
            }

            // Foreground interactive tab icons & labels (crisp above glass base).
            Row(Modifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
                items.forEachIndexed { index, item ->
                    val isSelected = index == selectedIndex
                    val previewSelected = if (isDragging) index == previewIndex else isSelected
                    val contentColor = if (previewSelected) colors.accent else iosPalette.label
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .selectable(
                                selected = isSelected,
                                role = Role.Tab,
                                interactionSource = interactions[index],
                                indication = null,
                                onClick = { if (isSelected) onReselect(index) else onSelect(index) },
                            )
                            .clearAndSetSemantics {
                                contentDescription = item.label
                                role = Role.Tab
                                selected = isSelected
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
                                modifier = Modifier
                                    .size(if (showLabel) 23.dp else 26.dp)
                                    .graphicsLayer {
                                        val pressScale = if (pressedStates.getOrElse(index) { false }) 0.94f else 1f
                                        scaleX = pressScale
                                        scaleY = pressScale
                                    },
                            )
                        }
                        if (showLabel) {
                            Spacer(Modifier.height(2.dp))
                            Text(
                                item.label,
                                color = contentColor,
                                fontSize = 10.sp,
                                fontWeight = if (previewSelected) FontWeight.Bold else FontWeight.Normal,
                                maxLines = 1,
                                overflow = TextOverflow.Clip,
                            )
                        }
                    }
                }
                if (inlineSearch) {
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clickable(role = Role.Button, onClick = { onSearch?.invoke() })
                            .clearAndSetSemantics {
                                contentDescription = "搜索订阅"
                                role = Role.Button
                                onClick(label = "搜索订阅") { onSearch?.invoke(); true }
                            },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        if (showIcon) Icon(Icons.Rounded.Search, null, tint = iosPalette.label, modifier = Modifier.size(if (showLabel) 23.dp else 26.dp))
                        if (showLabel) {
                            Spacer(Modifier.height(2.dp))
                            Text("搜索", color = iosPalette.label, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Clip)
                        }
                    }
                }
            }
        }
    }
}
