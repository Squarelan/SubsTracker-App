package dev.sqdevs.substracker_app.ui.p6

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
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
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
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
import androidx.compose.ui.geometry.Offset
import dev.sqdevs.substracker.design.glass.DockItem
import dev.sqdevs.substracker.design.glass.GlassBackdropSource
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.LocalGlassForegroundDark
import dev.sqdevs.substracker.design.glass.UseGlassBackdrop
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.RuntimeShader
import android.graphics.Shader as AndroidShader
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.ui.graphics.RenderEffect
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.unit.Density
import dev.sqdevs.substracker.design.glass.fallbackGlassColor
import dev.sqdevs.substracker.design.glass.glassRim
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.GlassResolvedSpec
import dev.sqdevs.substracker.domain.logic.GlassSpecResolver
import dev.sqdevs.substracker.domain.logic.GlassSurfaceRole
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Frozen Preview 6 dock implementation (from 7d346b4) isolated inside the `qa` source set ONLY
 * for real-device side-by-side comparison against MOTION and GLASS.
 *
 * Intentionally preserves P6 behaviors:
 * - Asymmetric over-drag bounds
 * - Duplicate RTL flip
 * - `releaseVelocityPx = releaseSlotsPerSec * slotPx` unit bug (causes overshoot)
 * - 0.92 / 0.86 opaque fallback when resting indicator blur/refraction == 0
 */
private object P6DragMath {
    fun continuousPosition(startSlot: Float, deltaSlots: Float, count: Int): Float {
        if (count <= 0) return 0f
        val max = (count - 1).toFloat()
        val raw = startSlot + deltaSlots
        return when {
            raw < 0f -> -(sqrt(-raw) * 0.35f).coerceAtMost(0.5f)
            raw > max -> max + sqrt(raw - max) * 0.35f
            else -> raw
        }
    }

    fun previewIndex(position: Float, count: Int): Int =
        if (count <= 0) 0 else position.roundToInt().coerceIn(0, count - 1)

    fun velocitySlotsPerSecond(samples: List<Pair<Long, Float>>, windowMs: Long = 32L): Float {
        if (samples.size < 2) return 0f
        val last = samples.last()
        val first = samples.firstOrNull { last.first - it.first <= windowMs } ?: samples.first()
        val dt = (last.first - first.first) / 1000f
        if (dt < 0.004f) return 0f
        return ((last.second - first.second) / dt).coerceIn(-40f, 40f)
    }
}

private const val P6_LENS_SHADER = """
uniform shader content;
uniform float2 lensSize;
uniform float2 lensOffset;
uniform float cornerRadius;
uniform float refractionHeight;
uniform float refractionAmount;
uniform float dispersion;

float sdRoundRect(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + float2(r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

float2 gradRoundRect(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + float2(r);
    if (q.x > 0.0 || q.y > 0.0) {
        float2 g = max(q, float2(0.0));
        if (length(g) > 0.0001) return normalize(g) * sign(p);
        return float2(0.0);
    }
    float blend = smoothstep(-1.0, 1.0, q.x - q.y);
    return normalize(float2(blend, 1.0 - blend)) * sign(p);
}

half4 main(float2 coord) {
    float2 halfSize = lensSize * 0.5;
    float2 p = coord + lensOffset - halfSize;
    float r = min(cornerRadius, min(halfSize.x, halfSize.y));
    float sd = sdRoundRect(p, halfSize, r);
    if (sd >= 0.0) return content.eval(coord);
    float band = min(refractionHeight, min(halfSize.x, halfSize.y));
    if (band <= 0.01) return content.eval(coord);
    float edge = -sd;
    if (edge >= band) return content.eval(coord);
    float t = clamp(edge / band, 0.0, 1.0);
    float profile = 1.0 - smoothstep(0.0, 1.0, t);
    float2 g = gradRoundRect(p, halfSize, r);
    if (length(g) < 0.0001) return content.eval(coord);
    float d = profile * refractionAmount;
    float2 dir = -g;
    if (dispersion > 0.01) {
        half rr = content.eval(coord + dir * (d * (1.0 + dispersion * 0.045))).r;
        half4 center = content.eval(coord + dir * d);
        half bb = content.eval(coord + dir * (d * (1.0 - dispersion * 0.045))).b;
        return half4(rr, center.g, bb, center.a);
    }
    return content.eval(coord + dir * d);
}
"""

@RequiresApi(33)
private object P6GlassEffect33 {
    fun lens(
        widthPx: Float, heightPx: Float, radiusPx: Float,
        refractionHeightPx: Float, refractionAmountPx: Float, dispersion: Float,
    ): android.graphics.RenderEffect {
        val shader = RuntimeShader(P6_LENS_SHADER)
        shader.setFloatUniform("lensSize", widthPx, heightPx)
        shader.setFloatUniform("lensOffset", 0f, 0f)
        shader.setFloatUniform("cornerRadius", radiusPx)
        shader.setFloatUniform("refractionHeight", refractionHeightPx)
        shader.setFloatUniform("refractionAmount", refractionAmountPx)
        shader.setFloatUniform("dispersion", dispersion.coerceIn(0f, 1f))
        return android.graphics.RenderEffect.createRuntimeShaderEffect(shader, "content")
    }
}

@RequiresApi(31)
private object P6GlassEffect31 {
    fun blur(sigmaPx: Float, saturation: Float): android.graphics.RenderEffect {
        val blur = android.graphics.RenderEffect.createBlurEffect(sigmaPx, sigmaPx, AndroidShader.TileMode.CLAMP)
        if (saturation == 1f) return blur
        val cm = ColorMatrix().apply { setSaturation(saturation) }
        return android.graphics.RenderEffect.createColorFilterEffect(ColorMatrixColorFilter(cm), blur)
    }

    fun combine(base: android.graphics.RenderEffect, lens: android.graphics.RenderEffect): android.graphics.RenderEffect =
        android.graphics.RenderEffect.createChainEffect(lens, base)
}

private fun buildP6GlassEffect(
    tier: GlassQualityTier,
    widthPx: Float, heightPx: Float, radiusPx: Float,
    blurRadiusDp: Float, saturation: Float,
    refractionHeightDp: Float, refractionAmountDp: Float, dispersion: Float,
    density: Density,
): RenderEffect? {
    if (Build.VERSION.SDK_INT < 31 || tier == GlassQualityTier.BASIC) return null
    return try {
        val sigma = (blurRadiusDp * density.density * 0.55f).coerceIn(0f, 40f)
        val base = if (sigma > 0.05f) P6GlassEffect31.blur(sigma, saturation) else null
        val bandPx = with(density) { refractionHeightDp.dp.toPx() }
        val amountPx = with(density) { refractionAmountDp.dp.toPx() }
        if (Build.VERSION.SDK_INT >= 33 && tier == GlassQualityTier.FULL && bandPx > 0.5f && amountPx > 0.5f) {
            val lens = P6GlassEffect33.lens(widthPx, heightPx, radiusPx, bandPx, amountPx, dispersion)
            (if (base != null) P6GlassEffect31.combine(base, lens) else lens).asComposeRenderEffect()
        } else base?.asComposeRenderEffect()
    } catch (_: Throwable) { null }
}

@Composable
private fun P6GlassSurface(
    source: GlassBackdropSource?,
    tier: GlassQualityTier,
    shape: Shape,
    widthPx: Float,
    heightPx: Float,
    radiusPx: Float,
    spec: GlassResolvedSpec,
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit = {},
) {
    val density = LocalDensity.current
    val useOptical = source != null && source.controller.active && tier.allowsBackdrop && spec.useBackdropFilter && !spec.forceSolid
    val samplingEpoch = source?.samplingEpoch ?: 0
    val effect = remember(useOptical, samplingEpoch, density.density, tier, widthPx, heightPx, radiusPx, spec.blurRadiusDp, spec.vibrancy, spec.refractionHeightDp, spec.refractionAmountDp, spec.chromaticAberration) {
        if (!useOptical) null
        else buildP6GlassEffect(
            tier, widthPx, heightPx, radiusPx,
            spec.blurRadiusDp, spec.vibrancy, spec.refractionHeightDp, spec.refractionAmountDp, spec.chromaticAberration, density,
        )
    }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val opticalActive = effect != null && source != null
    val isDark = AppTheme.isDark
    val cardSurface = AppTheme.colors.cardSurface
    Box(modifier) {
        if (opticalActive && source != null) {
            Box(
                Modifier.matchParentSize()
                    .onGloballyPositioned { origin = it.positionInWindow() }
                    .graphicsLayer {
                        renderEffect = effect
                        clip = true
                        this.shape = shape
                        compositingStrategy = CompositingStrategy.Offscreen
                    }
                    .drawBehind {
                        @Suppress("UNUSED_VARIABLE")
                        val epoch = source.samplingEpoch
                        val dx = (origin.x - source.contentOrigin.x).roundToInt().toFloat()
                        val dy = (origin.y - source.contentOrigin.y).roundToInt().toFloat()
                        translate(-dx, -dy) { drawLayer(source.layer) }
                    }
            )
        }
        Box(
            Modifier.matchParentSize().clip(shape)
                .background(
                    if (opticalActive) (if (isDark) Color.Black else Color.White).copy(alpha = spec.tintAlpha)
                    else fallbackGlassColor(isDark, spec.tintAlpha, cardSurface)
                )
                .then(Modifier.glassRim(shape, spec.highlightAlpha, innerShadowAlpha = spec.innerShadowAlpha))
        )
        Box(Modifier.matchParentSize(), content = content)
    }
}

@Composable
fun P6LiquidDock(
    items: List<DockItem>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    onReselect: (Int) -> Unit,
    prefs: NavigationPreferences,
    modifier: Modifier = Modifier,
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
    var releaseVelocityPx by remember { mutableFloatStateOf(0f) }
    var releaseFromDrag by remember { mutableStateOf(false) }
    var settleTick by remember { mutableIntStateOf(0) }
    val velocitySamples = remember { mutableListOf<Pair<Long, Float>>() }
    val settle = remember { Animatable(selectedIndex.coerceAtLeast(0).toFloat()) }
    val currentSelected by rememberUpdatedState(selectedIndex)

    val pressProgress by animateFloatAsState(
        targetValue = if (dragging || anyPressed) 1f else 0f,
        animationSpec = if (env.reduceMotion || prefs.motion == DockMotion.STATIC) tween(0) else tween(90),
        label = "p6DockPress",
    )
    LaunchedEffect(dragging, selectedIndex, settleTick) {
        if (dragging) return@LaunchedEffect
        if (releaseFromDrag) { settle.snapTo(dragPos); releaseFromDrag = false }
        val target = selectedIndex.coerceIn(0, (items.size - 1).coerceAtLeast(0)).toFloat()
        val animSpec: androidx.compose.animation.core.FiniteAnimationSpec<Float> = when {
            env.reduceMotion || prefs.motion == DockMotion.STATIC -> tween(0)
            prefs.motion == DockMotion.BOUNCY -> spring(dampingRatio = 0.55f, stiffness = 420f)
            else -> spring(dampingRatio = 0.78f, stiffness = 500f)
        }
        settle.animateTo(target, animSpec, initialVelocity = releaseVelocityPx)
        releaseVelocityPx = 0f
    }
    LaunchedEffect(selectedIndex) {
        if (!dragging && previewIndex != selectedIndex) previewIndex = selectedIndex
    }
    val logicalPos = if (dragging) dragPos else settle.value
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
        val slotWidth: Dp = ((widthDp - shellHPad * 2) / count.coerceAtLeast(1)).coerceAtLeast(1.dp)
        val slotPx = with(density) { slotWidth.toPx() }.coerceAtLeast(1f)
        val indicatorWidth = (slotWidth - 6.dp).coerceAtLeast(1.dp)
        val indicatorHeight = (heightDp - 10.dp).coerceAtLeast(1.dp)
        val shellShape = RoundedCornerShape(heightDp / 2)
        val indicatorShape = RoundedCornerShape(indicatorHeight / 2)
        // P6 original duplicate RTL inversion.
        val visualPos: Float = if (layoutDirection == LayoutDirection.Rtl) (count - 1).toFloat() - logicalPos else logicalPos

        val widthPx = with(density) { widthDp.toPx() }
        val heightPx = with(density) { heightDp.toPx() }
        val indicatorWidthPx = with(density) { indicatorWidth.toPx() }
        val indicatorHeightPx = with(density) { indicatorHeight.toPx() }
        Box(Modifier.padding(horizontal = sideMargin).width(widthDp).height(heightDp)) {
            P6GlassSurface(source, env.tier, shellShape, widthPx, heightPx, heightPx / 2f, specBase, Modifier.matchParentSize())
            if (hasSelection) {
                val stretch = if (dragging) (abs(dragVelocity) * 0.35f).coerceIn(0f, 0.12f) else 0f
                Box(
                    Modifier
                        .offset {
                            IntOffset((shellHPad.toPx() + slotPx * visualPos + 3.dp.toPx()).roundToInt(), 5.dp.roundToPx())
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
                    P6GlassSurface(source, env.tier, indicatorShape, indicatorWidthPx, indicatorHeightPx, indicatorHeightPx / 2f, specInd, Modifier.matchParentSize())
                }
            }
            Row(
                Modifier.fillMaxWidth().height(heightDp).padding(horizontal = shellHPad)
                    .pointerInput(count, prefs.drag, prefs.haptics, slotPx, layoutDirection) {
                        if (!prefs.drag || count <= 1) return@pointerInput
                        detectHorizontalDragGestures(
                            onDragStart = {
                                dragging = true
                                val start = settle.value.coerceIn(0f, (count - 1).toFloat())
                                dragStartPos = start; dragPos = start; dragAccum = 0f
                                previewIndex = currentSelected.coerceIn(0, count - 1)
                                dragVelocity = 0f; releaseVelocityPx = 0f; velocitySamples.clear()
                            },
                            onHorizontalDrag = { change, amount ->
                                change.consume()
                                val dir = if (layoutDirection == LayoutDirection.Rtl) -1f else 1f
                                dragAccum += (amount * dir) / slotPx
                                dragPos = P6DragMath.continuousPosition(dragStartPos, dragAccum, count)
                                val t = change.uptimeMillis
                                if (velocitySamples.isEmpty()) velocitySamples.add((t - 16L) to dragStartPos)
                                velocitySamples.add(t to dragPos)
                                while (velocitySamples.size > 3 && t - velocitySamples.first().first > 100L) velocitySamples.removeAt(0)
                                dragVelocity = P6DragMath.velocitySlotsPerSecond(velocitySamples)
                                val idx = P6DragMath.previewIndex(dragPos, count)
                                if (idx != previewIndex) {
                                    previewIndex = idx
                                    if (prefs.haptics && !env.reduceMotion && prefs.motion != DockMotion.STATIC) {
                                        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    }
                                }
                            },
                            onDragEnd = {
                                val releaseSlotsPerSec = P6DragMath.velocitySlotsPerSecond(velocitySamples)
                                dragging = false; dragVelocity = 0f; dragAccum = 0f
                                releaseVelocityPx = releaseSlotsPerSec * slotPx // P6 unit bug (intentional)
                                releaseFromDrag = true; settleTick++
                                if (previewIndex != currentSelected) onSelect(previewIndex)
                            },
                            onDragCancel = {
                                val releaseSlotsPerSec = P6DragMath.velocitySlotsPerSecond(velocitySamples)
                                dragging = false; dragVelocity = 0f; dragAccum = 0f
                                previewIndex = currentSelected
                                releaseVelocityPx = releaseSlotsPerSec * slotPx // P6 unit bug (intentional)
                                releaseFromDrag = true; settleTick++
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
                        Modifier.weight(1f).fillMaxHeight()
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
                            Icon(item.icon, null, tint = contentColor, modifier = Modifier.size(if (showLabel) 23.dp else 26.dp))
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
