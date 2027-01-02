package dev.sqdevs.substracker.design.glass

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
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
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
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
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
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
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.DockSearch
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

data class DockItem(val id: DockId, val label: String, val icon: ImageVector)

/** Pure continuous drag math shared with unit tests (symmetric bounds, slot-only velocity). */
object DockDragMath {
    fun continuousPosition(startSlot: Float, deltaSlots: Float, count: Int): Float =
        symmetricBoundedPosition(startSlot, deltaSlots, count)

    fun previewIndex(position: Float, count: Int): Int =
        if (count <= 0) 0 else position.roundToInt().coerceIn(0, count - 1)

    fun shouldCommit(previewIndex: Int, selectedIndex: Int): Boolean = previewIndex != selectedIndex
    fun slotCount(count: Int): Int = count.coerceAtLeast(1)

    fun releaseSlots(velocitySlotsPerSec: Float, idleMs: Long, cancelled: Boolean): Float =
        dev.sqdevs.substracker.design.glass.releaseSlots(velocitySlotsPerSec, idleMs, cancelled)

    /** Time-sampled velocity in slots/second over a short recent window; Hz-independent. */
    fun velocitySlotsPerSecond(samples: List<Pair<Long, Float>>, windowMs: Long = 32L): Float {
        if (samples.size < 2) return 0f
        val last = samples.last()
        val first = samples.firstOrNull { last.first - it.first <= windowMs } ?: samples.first()
        val dt = (last.first - first.first) / 1000f
        if (dt < 0.004f) return 0f
        return ((last.second - first.second) / dt).coerceIn(-40f, 40f)
    }
}

private fun dockSettleSpec(
    motion: DockMotion,
    reduceMotion: Boolean,
): FiniteAnimationSpec<Float> = when {
    reduceMotion || motion == DockMotion.STATIC -> tween(0)
    motion == DockMotion.BOUNCY -> spring(dampingRatio = 0.72f, stiffness = 480f)
    else -> spring(dampingRatio = 0.88f, stiffness = 550f)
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
    searchPlacement: DockSearch = DockSearch.TOP,
    onSearch: (() -> Unit)? = null,
    legacyMaterialFallback: Boolean = false,
    baseRefractionEnabled: Boolean = true,
    indicatorRefractionEnabled: Boolean = true,
    onMaterialPathsChanged: ((base: MaterialPath, indicator: MaterialPath) -> Unit)? = null,
    onTraceFrame: ((DockTraceFrame) -> Unit)? = null,
    traceSource: String = "DEVICE",
) {
    if (items.isEmpty()) return
    val env = LocalGlassEnvironment.current
    val miuixBackdrop = LocalMiuixBackdrop.current
    val useMiuixLiquidGlass = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY &&
        miuixBackdrop != null &&
        isMiuixLiquidGlassRuntimeAvailable() &&
        env.tier.allowsRefraction &&
        !env.reduceMotion &&
        prefs.preset != GlassPreset.SOLID &&
        !legacyMaterialFallback &&
        baseRefractionEnabled &&
        indicatorRefractionEnabled &&
        onTraceFrame == null
    if (useMiuixLiquidGlass) {
        LiquidGlassDockSurface(
            items = items,
            selectedIndex = selectedIndex,
            onSelect = onSelect,
            onReselect = onReselect,
            prefs = prefs,
            backdrop = miuixBackdrop!!,
            modifier = modifier,
            searchPlacement = searchPlacement,
            onSearch = onSearch,
        )
        return
    }
    val source = LocalBackdropSource.current
    val dark = AppTheme.isDark
    val foregroundDark = LocalGlassForegroundDark.current
    val colors = AppTheme.colors
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    val layoutDirection = LocalLayoutDirection.current
    val isRtl = layoutDirection == LayoutDirection.Rtl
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

    val scope = rememberCoroutineScope()
    val safeInitial = selectedIndex.coerceIn(0, (items.size - 1).coerceAtLeast(0))
    val controller = remember { DockMotionController(safeInitial, items.size) }
    val positionAnim = remember { Animatable(safeInitial.toFloat()) }
    var settleJob by remember { mutableStateOf<Job?>(null) }

    var isPressedDown by remember { mutableStateOf(false) }
    var isDragging by remember { mutableStateOf(false) }
    var previewIndex by remember { mutableIntStateOf(safeInitial) }
    val dragPosSlotsState = remember { mutableFloatStateOf(safeInitial.toFloat()) }
    var targetStretch by remember { mutableFloatStateOf(0f) }
    var hotspotFraction by remember { mutableFloatStateOf(0.5f) }
    var dragActiveTrace by remember { mutableStateOf(false) }
    var traceStartNanos by remember { mutableLongStateOf(0L) }
    var traceReleasePending by remember { mutableStateOf(false) }
    var traceReleaseAtNanos by remember { mutableLongStateOf(0L) }
    var traceLastMs by remember { mutableLongStateOf(-1L) }

    var basePath by remember { mutableStateOf(MaterialPath.SOLID) }
    var indicatorPath by remember { mutableStateOf(MaterialPath.TINT_ONLY) }
    var indicatorFinalAlpha by remember { mutableFloatStateOf(if (dark) 0.16f else 0.12f) }

    var lastSlotPx by remember { mutableFloatStateOf(1f) }
    var lastVisibleFraction by remember { mutableFloatStateOf(1f) }

    val currentSelected by rememberUpdatedState(selectedIndex)
    val currentMotion by rememberUpdatedState(prefs.motion)
    val currentReduceMotion by rememberUpdatedState(env.reduceMotion)
    val currentOnSelect by rememberUpdatedState(onSelect)
    val currentOnTrace by rememberUpdatedState(onTraceFrame)
    val currentTraceSource by rememberUpdatedState(traceSource)

    fun launchSettle(fromSlots: Float, targetSlot: Int, velocitySlotsPerSec: Float) {
        settleJob?.cancel()
        val animSpec = dockSettleSpec(currentMotion, currentReduceMotion)
        // UNDISPATCHED guarantees snapTo(fromSlots) executes synchronously before ownership flips
        // from drag to animation, eliminating any 1-frame snap-back.
        settleJob = scope.launch(start = CoroutineStart.UNDISPATCHED) {
            positionAnim.snapTo(fromSlots)
            isDragging = false
            try {
                positionAnim.animateTo(
                    targetValue = targetSlot.toFloat(),
                    animationSpec = animSpec,
                    initialVelocity = velocitySlotsPerSec,
                )
            } finally {
                controller.onSettleFinished()
            }
        }
    }

    LaunchedEffect(isDragging) { source?.invalidate() }
    LaunchedEffect(basePath, indicatorPath) { onMaterialPathsChanged?.invoke(basePath, indicatorPath) }

    // Switching to STATIC or reduceMotion mid-gesture immediately settles to a valid slot.
    LaunchedEffect(prefs.motion, env.reduceMotion, items.size) {
        val countChanged = items.size != controller.itemCount
        if (countChanged || env.reduceMotion || prefs.motion == DockMotion.STATIC) {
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

    // Reconcile external selection changes without double-springing our own echoed commit.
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

    val noMotion = env.reduceMotion || prefs.motion == DockMotion.STATIC
    val pressProgressState = animateFloatAsState(
        targetValue = if (isDragging || isPressedDown || anyPressed) 1f else 0f,
        animationSpec = if (noMotion) tween(0) else tween(if (isDragging || isPressedDown || anyPressed) 90 else 160),
        label = "dockPress",
    )
    val smoothStretchState = animateFloatAsState(
        targetValue = if (isDragging) targetStretch else 0f,
        animationSpec = if (noMotion) tween(0) else tween(if (isDragging) 60 else 150),
        label = "dockStretch",
    )

    val interactionProgress = maxOf(pressProgressState.value, if (isDragging) 1f else 0f)
    val hasSelection = selectedIndex in items.indices
    val specIndicator = GlassSpecResolver.resolve(
        GlassSurfaceRole.DOCK_INDICATOR, dark, prefs, glassAllowed, env.reduceMotion,
        dragProgress = interactionProgress,
    )

    // Smooth 200ms readability polarity transition for unselected tab labels/icons (BiliPai parity).
    val uiMode = LocalUiExperienceMode.current
    val isIosParity = uiMode == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(dark)
    val targetUnselectedColor = when {
        isIosParity -> iosPalette.label
        opticalReady -> if (foregroundDark) Color(0xFF101318).copy(alpha = 0.86f) else Color.White.copy(alpha = 0.86f)
        else -> colors.secondaryText
    }
    val unselectedContentColor by animateColorAsState(
        targetValue = targetUnselectedColor,
        animationSpec = if (noMotion) tween(0) else tween(200),
        label = "dockUnselectedColor",
    )

    fun currentPathName(): String = when (indicatorPath) {
        MaterialPath.FULL -> "FULL"
        MaterialPath.TINT_ONLY -> "TINT_ONLY"
        MaterialPath.BLUR -> "BLUR"
        MaterialPath.DEGRADED -> "DEGRADED"
        MaterialPath.SOLID -> "SOLID"
    }

    // Frame-accurate trace emission when a caller attaches [onTraceFrame].
    LaunchedEffect(dragActiveTrace, currentOnTrace != null) {
        if (!dragActiveTrace || currentOnTrace == null) return@LaunchedEffect
        traceStartNanos = withFrameNanos { it }
        traceLastMs = 0L
        while (isActive) {
            val frameNanos = withFrameNanos { it }
            val rawMs = ((frameNanos - traceStartNanos) / 1_000_000L).coerceAtLeast(1L)
            val ms = if (rawMs <= traceLastMs) traceLastMs + 1L else rawMs
            traceLastMs = ms
            val releaseFlag = if (traceReleasePending) {
                traceReleasePending = false
                traceReleaseAtNanos = frameNanos
                1
            } else 0
            val pos = if (isDragging) dragPosSlotsState.floatValue else positionAnim.value
            currentOnTrace?.invoke(
                DockTraceFrame(
                    ms = ms,
                    positionSlots = pos,
                    slotPx = lastSlotPx,
                    lensTintAlpha = indicatorFinalAlpha.coerceIn(0f, 1f),
                    visibleFraction = lastVisibleFraction.coerceIn(0f, 1f),
                    commitCount = controller.commitCountInGesture,
                    release = releaseFlag,
                    source = currentTraceSource,
                    path = currentPathName(),
                ),
            )
            val doneTail = !isDragging && traceReleaseAtNanos > 0L &&
                ((frameNanos - traceReleaseAtNanos) / 1_000_000L) >= 560L
            if (doneTail) {
                dragActiveTrace = false
                traceReleaseAtNanos = 0L
                break
            }
        }
    }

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
        val inlineSearch = searchPlacement == DockSearch.INLINE && onSearch != null
        val showLabelAll = prefs.labels != DockLabels.ICONS
        val showIconAll = prefs.labels != DockLabels.TEXT
        val totalSlots = count + if (inlineSearch) 1 else 0
        val shellHPad = 8.dp
        val slotWidth: Dp = ((widthDp - shellHPad * 2) / totalSlots.coerceAtLeast(1)).coerceAtLeast(1.dp)
        val slotPx = with(density) { slotWidth.toPx() }.coerceAtLeast(1f)
        val shellHPadPx = with(density) { shellHPad.toPx() }
        val widthPx = with(density) { widthDp.toPx() }
        val heightPx = with(density) { heightDp.toPx() }
        val indicatorWidth = (slotWidth - 6.dp).coerceAtLeast(1.dp)
        val indicatorHeight = (heightDp - 10.dp).coerceAtLeast(1.dp)
        val indicatorWidthPx = with(density) { indicatorWidth.toPx() }
        val indicatorHeightPx = with(density) { indicatorHeight.toPx() }
        val shellShape = RoundedCornerShape(heightDp / 2)
        val indicatorShape = RoundedCornerShape(indicatorHeight / 2)
        lastSlotPx = slotPx

        // iOS parity uses soft translucent gray/slate resting pill matching M37/M47;
        // Native mode retains BiliPai-style neutral resting pill.
        val indicatorTintColor: Color? = when {
            legacyMaterialFallback -> null
            isIosParity -> iosPalette.dockPillResting
            dark -> Color.White
            else -> Color(0xFF101318)
        }
        val baseTintColor: Color? = if (isIosParity) iosPalette.dockShellTint else null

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
                tintColor = baseTintColor,
                allowRefraction = baseRefractionEnabled,
                legacyFallback = legacyMaterialFallback,
                onResolvedPath = { path, _ -> basePath = path },
                modifier = Modifier.matchParentSize(),
            )

            if (hasSelection) {
                // Deferred reads in offset{} & graphicsLayer{} keep drag/settle off composition thread.
                Box(
                    Modifier
                        .offset {
                            val pos = if (isDragging) dragPosSlotsState.floatValue else positionAnim.value
                            val p = maxOf(pressProgressState.value, if (isDragging) 1f else 0f)
                            val sx = 1f + 0.06f * p + smoothStretchState.value
                            val scaledHalfW = (indicatorWidthPx * sx) / 2f
                            val rawCenterX = shellHPadPx + slotPx * (pos + 0.5f)
                            val minCenter = shellHPadPx + scaledHalfW
                            val maxCenter = (widthPx - shellHPadPx - scaledHalfW).coerceAtLeast(minCenter)
                            val clampedCenterX = rawCenterX.coerceIn(minCenter, maxCenter)
                            val rawLeft = clampedCenterX - scaledHalfW
                            val rawRight = clampedCenterX + scaledHalfW
                            val visLeft = max(rawLeft, shellHPadPx)
                            val visRight = min(rawRight, widthPx - shellHPadPx)
                            lastVisibleFraction = if (rawRight > rawLeft) {
                                ((visRight - visLeft) / (rawRight - rawLeft)).coerceIn(0f, 1f)
                            } else 1f
                            // Single RTL flip: Modifier.offset measures x from start edge (right in RTL).
                            IntOffset((clampedCenterX - indicatorWidthPx / 2f).roundToInt(), 5.dp.roundToPx())
                        }
                        .width(indicatorWidth)
                        .height(indicatorHeight)
                        .testTag("dock-indicator")
                        .graphicsLayer {
                            val p = maxOf(pressProgressState.value, if (isDragging) 1f else 0f)
                            val st = smoothStretchState.value
                            transformOrigin = TransformOrigin.Center
                            scaleX = 1f + 0.06f * p + st
                            scaleY = 1f - 0.03f * p - st * 0.35f
                        }
                ) {
                    GlassSurface(
                        source = source,
                        tier = env.tier,
                        shape = indicatorShape,
                        widthPx = indicatorWidthPx,
                        heightPx = indicatorHeightPx,
                        radiusPx = indicatorHeightPx / 2f,
                        spec = specIndicator,
                        tintColor = indicatorTintColor,
                        allowRefraction = indicatorRefractionEnabled,
                        legacyFallback = legacyMaterialFallback,
                        hotspotFraction = if (interactionProgress > 0.05f) hotspotFraction else null,
                        onResolvedPath = { path, finalAlpha ->
                            indicatorPath = path
                            indicatorFinalAlpha = finalAlpha
                        },
                        modifier = Modifier.matchParentSize(),
                    )
                }
            }

            Row(
                Modifier
                    .fillMaxWidth()
                    .height(heightDp)
                    .padding(horizontal = shellHPad)
                    .pointerInput(count, prefs.drag, prefs.haptics, slotPx, isRtl, noMotion) {
                        if (!prefs.drag || count <= 1 || noMotion) return@pointerInput
                        awaitEachGesture {
                            // Down interrupts any active settle immediately and records the resting start frame.
                            val down = awaitFirstDown(requireUnconsumed = false)
                            settleJob?.cancel()
                            val downPos = positionAnim.value
                            controller.onPressDown(downPos, currentSelected, count)
                            isPressedDown = true
                            val rowW = (slotPx * totalSlots).coerceAtLeast(1f)
                            hotspotFraction = (down.position.x / rowW).coerceIn(0f, 1f)
                            if (currentOnTrace != null) {
                                traceReleasePending = false
                                traceReleaseAtNanos = 0L
                                traceLastMs = 0L
                                currentOnTrace?.invoke(
                                    DockTraceFrame(
                                        ms = 0L,
                                        positionSlots = downPos,
                                        slotPx = lastSlotPx,
                                        lensTintAlpha = indicatorFinalAlpha.coerceIn(0f, 1f),
                                        visibleFraction = lastVisibleFraction.coerceIn(0f, 1f),
                                        commitCount = 0,
                                        release = 0,
                                        source = currentTraceSource,
                                        path = currentPathName(),
                                    ),
                                )
                            }

                            var lastPointerUptimeMs = down.uptimeMillis
                            var initialOverSlop = 0f
                            val dragStartChange = awaitHorizontalTouchSlopOrCancellation(down.id) { change, over ->
                                lastPointerUptimeMs = change.uptimeMillis
                                initialOverSlop = over
                                change.consume()
                            }
                            if (dragStartChange == null) {
                                isPressedDown = false
                                controller.onSettleFinished()
                                return@awaitEachGesture
                            }

                            // Crossed horizontal slop: start dragging using the SAME pointer uptimeMillis clock domain
                            // and apply the overSlop delta immediately (zero dead-zone jump & works for single-event drags).
                            lastPointerUptimeMs = dragStartChange.uptimeMillis
                            controller.onDragStart(positionAnim.value, currentSelected, count, dragStartChange.uptimeMillis)
                            isDragging = true
                            val initialPreview = if (initialOverSlop != 0f) {
                                controller.onDragDelta(initialOverSlop, slotPx, isRtl, dragStartChange.uptimeMillis)
                            } else controller.previewIndex
                            dragPosSlotsState.floatValue = controller.dragPosSlots
                            previewIndex = initialPreview
                            targetStretch = controller.velocityStretch()
                            hotspotFraction = (dragStartChange.position.x / rowW).coerceIn(0f, 1f)
                            if (initialPreview != currentSelected && prefs.haptics && !env.reduceMotion && prefs.motion != DockMotion.STATIC) {
                                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            }
                            if (currentOnTrace != null) {
                                dragActiveTrace = true
                            }

                            val finishedNormally = horizontalDrag(down.id) { change ->
                                val dx = change.positionChange().x
                                change.consume()
                                lastPointerUptimeMs = change.uptimeMillis
                                val nextPreview = controller.onDragDelta(dx, slotPx, isRtl, change.uptimeMillis)
                                dragPosSlotsState.floatValue = controller.dragPosSlots
                                targetStretch = controller.velocityStretch()
                                hotspotFraction = (change.position.x / rowW).coerceIn(0f, 1f)
                                if (nextPreview != previewIndex) {
                                    previewIndex = nextPreview
                                    if (prefs.haptics && !env.reduceMotion && prefs.motion != DockMotion.STATIC) {
                                        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    }
                                }
                            }
                            isPressedDown = false
                            targetStretch = 0f
                            if (finishedNormally) {
                                // Use the last pointer event's uptimeMillis (never mix SystemClock with Compose virtual clock).
                                val upEventMs = currentEvent.changes.firstOrNull { it.id == down.id }?.uptimeMillis
                                    ?: lastPointerUptimeMs
                                val decision = controller.onDragEnd(upEventMs)
                                if (currentOnTrace != null) traceReleasePending = true
                                launchSettle(decision.fromSlots, decision.targetSlot, decision.velocitySlotsPerSec)
                                if (decision.shouldCommit) {
                                    currentOnSelect(decision.targetSlot)
                                }
                            } else {
                                val decision = controller.onDragCancel()
                                previewIndex = decision.targetSlot
                                if (currentOnTrace != null) traceReleasePending = true
                                launchSettle(decision.fromSlots, decision.targetSlot, 0f)
                            }
                        }
                    },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                items.forEachIndexed { index, item ->
                    val isSelected = index == selectedIndex
                    val previewSelected = if (isDragging) index == previewIndex else isSelected
                    val showLabel = prefs.labels != DockLabels.ICONS
                    val showIcon = prefs.labels != DockLabels.TEXT
                    val contentColor = if (previewSelected) colors.accent else unselectedContentColor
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
                                        val pressScale = if (pressedStates.getOrElse(index) { false }) 0.94f else 1f
                                        scaleX = pressScale
                                        scaleY = pressScale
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
                if (inlineSearch) {
                    val searchColor = unselectedContentColor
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
                        if (showIconAll) Icon(Icons.Rounded.Search, null, tint = searchColor, modifier = Modifier.size(if (showLabelAll) 23.dp else 26.dp))
                        if (showLabelAll) {
                            Spacer(Modifier.height(2.dp))
                            Text("搜索", color = searchColor, fontSize = 10.sp, maxLines = 1, overflow = TextOverflow.Clip)
                        }
                    }
                }
            }
        }
    }
}
