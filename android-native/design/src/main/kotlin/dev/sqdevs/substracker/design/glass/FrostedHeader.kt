package dev.sqdevs.substracker.design.glass

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.util.lerp
import dev.sqdevs.substracker.design.components.AppSheet
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.theme.AppTheme
import kotlin.math.roundToInt

fun smoothstep(edge0: Float, edge1: Float, x: Float): Float {
    if (edge1 <= edge0) return if (x >= edge1) 1f else 0f
    val t = ((x - edge0) / (edge1 - edge0)).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

/** Structured top-bar action so narrow/large-font layouts can move secondary actions into More. */
data class TopBarAction(
    val icon: androidx.compose.ui.graphics.vector.ImageVector,
    val label: String,
    val onClick: () -> Unit,
    val enabled: Boolean = true,
    val accent: Boolean = false,
    val badge: String? = null,
    val secondary: Boolean = false,
)

fun rememberCollapseFraction(scrollPx: Int, collapsePx: Float): Float =
    if (collapsePx <= 0f) 1f else (scrollPx / collapsePx).coerceIn(0f, 1f)

/**
 * Top chrome overlay sharing the content backdrop. Blur ramps 0→14dp with t∈[0.35,1];
 * the lower 20–28dp is feather-masked via BlendMode.DstIn so blur and tint end together.
 * No border line, no second status bar, no self-sampling.
 */
@Composable
fun FrostedHeader(
    title: String,
    subtitle: String?,
    collapse: Float,
    modifier: Modifier = Modifier,
    navigationIcon: (@Composable () -> Unit)? = null,
    actions: List<TopBarAction> = emptyList(),
    trailingActionsOverride: (@Composable () -> Unit)? = null,
    foregroundDarkOverride: Boolean? = null,
    onAppearanceChanged: ((darkForeground: Boolean) -> Unit)? = null,
    largeTitle: Boolean = true,
) {
    val env = LocalGlassEnvironment.current
    val source = LocalBackdropSource.current
    val dark = AppTheme.isDark
    val colors = AppTheme.colors
    val density = LocalDensity.current
    val t = collapse.coerceIn(0f, 1f)
    val visibleT = smoothstep(0.35f, 1f, t)
    val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val fontScale = density.fontScale.coerceIn(1f, 2f)
    val compactHeight = 56.dp * fontScale.coerceIn(1f, 1.6f)
    val largeExtra: Dp = if (largeTitle) 72.dp * fontScale else 0.dp
    val height = statusTop + compactHeight + largeExtra * (1f - t)
    val headerHeightPx = with(density) { height.toPx() }
    val featherPx = with(density) { 24.dp.toPx() }
    val glassAllowed = source != null && env.tier.allowsBackdrop
    UseGlassBackdrop(source, active = glassAllowed)
    val blurDp = 14f * visibleT
    val samplingEpoch = source?.samplingEpoch ?: 0
    val blurEffect = remember(env.tier, blurDp, density.density, samplingEpoch) {
        if (glassAllowed) buildBlurEffectFor(blurDp, density, env.tier) else null
    }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val foregroundDark = foregroundDarkOverride ?: !dark
    LaunchedEffect(foregroundDark) { onAppearanceChanged?.invoke(foregroundDark) }
    var overflowOpen by remember { mutableStateOf(false) }

    Box(
        modifier.fillMaxWidth().height(height).clipToBounds()
            .onGloballyPositioned { origin = it.positionInWindow() }
    ) {
        if (blurEffect != null && source != null) {
            Box(
                Modifier.matchParentSize()
                    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                    .drawWithContent {
                        drawContent()
                    }
            ) {
                // Blurred copy of pure content, offset so the recorded layer aligns with this header.
                Box(
                    Modifier.matchParentSize()
                        .graphicsLayer {
                            renderEffect = blurEffect
                            clip = false
                        }
                        .drawBehind {
                            val epoch = source.samplingEpoch
                            val dx = (origin.x - source.contentOrigin.x).roundToInt().toFloat()
                            val dy = (origin.y - source.contentOrigin.y).roundToInt().toFloat()
                            translate(-dx, -dy) { drawLayer(source.layer) }
                        }
                )
                // Feather mask: opaque above the last 24dp, transparent at the lower edge.
                Box(
                    Modifier.matchParentSize().drawBehind {
                        val featherStart = (size.height - featherPx).coerceAtLeast(0f)
                        val mask = Brush.verticalGradient(
                            0f to Color.White, 0.001f to Color.White,
                            (featherStart / size.height).coerceIn(0.01f, 0.99f) to Color.White,
                            1f to Color.Transparent,
                        )
                        drawRect(brush = mask, blendMode = BlendMode.DstIn)
                    }
                )
            }
        }
        // Tint feather: top stronger, bottom fully transparent.
        val maxTint = if (dark) 0.68f else 0.76f
        val tintAlpha = maxTint * smoothstep(0.20f, 1f, t)
        if (tintAlpha > 0.001f) {
            Box(
                Modifier.matchParentSize().background(
                    Brush.verticalGradient(
                        0f to colors.background.copy(alpha = tintAlpha),
                        0.62f to colors.background.copy(alpha = tintAlpha * 0.72f),
                        1f to Color.Transparent,
                    )
                )
            )
        }

        Column(Modifier.fillMaxWidth()) {
            Spacer(Modifier.height(statusTop))
            BoxWithConstraints(Modifier.fillMaxWidth().height(compactHeight)) {
                val compactActions = maxWidth < 380.dp || fontScale >= 1.5f
                val primary = actions.filter { !it.secondary }
                val visible = if (!compactActions) actions else primary.take(1).ifEmpty { actions.take(1) }
                // If a page already exposes its own single "更多" menu, never append a second
                // overflow three-dot; hidden secondary actions are reachable through that menu.
                val hasExistingMore = compactActions && visible.any { it.label == "更多" || it.icon == Icons.Rounded.MoreVert }
                val overflow = if (hasExistingMore) emptyList() else actions.filterNot { it in visible }
                androidx.compose.runtime.CompositionLocalProvider(LocalHeaderForegroundDark provides foregroundDark) {
                Row(
                    Modifier.fillMaxWidth().height(compactHeight).padding(horizontal = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (navigationIcon != null) {
                        Box(Modifier.size(48.dp), contentAlignment = Alignment.Center) { navigationIcon() }
                        Spacer(Modifier.width(8.dp))
                    }
                    Text(
                        text = title,
                        color = if (dark) Color.White else Color(0xFF101318),
                        fontSize = 19.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f).alpha(if (largeTitle) smoothstep(0.45f, 0.9f, t) else 1f),
                    )
                    Spacer(Modifier.width(8.dp))
                    if (trailingActionsOverride != null) {
                        trailingActionsOverride()
                    } else {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                            visible.forEach { action ->
                                GlassAction(
                                    action.icon, action.label, action.onClick,
                                    enabled = action.enabled, accent = action.accent, badge = action.badge,
                                )
                            }
                            if (overflow.isNotEmpty()) {
                                GlassAction(Icons.Rounded.MoreVert, "更多操作", { overflowOpen = true })
                            }
                        }
                    }
                }
                }
                if (overflowOpen && overflow.isNotEmpty()) {
                    AppSheet(show = true, title = "更多操作", onDismiss = { overflowOpen = false }) {
                        overflow.forEach { action ->
                            Row(
                                Modifier.fillMaxWidth().clickable(enabled = action.enabled) {
                                    overflowOpen = false
                                    action.onClick()
                                }.padding(vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(action.icon, null, tint = if (action.accent) AppTheme.colors.accent else AppTheme.colors.onBackground, modifier = Modifier.size(22.dp))
                                Spacer(Modifier.width(12.dp))
                                Text(action.label, color = if (action.enabled) AppTheme.colors.onBackground else AppTheme.colors.tertiaryText, fontSize = 15.sp)
                            }
                        }
                    }
                }
            }
            if (largeTitle) {
                Column(
                    Modifier.fillMaxWidth().height(largeExtra * (1f - t))
                        .padding(horizontal = 16.dp)
                        .alpha((1f - smoothstep(0.25f, 0.72f, t)).coerceIn(0f, 1f)),
                ) {
                    Text(
                        text = title,
                        color = if (dark) Color.White else Color(0xFF101318),
                        fontSize = lerp(30f, 22f, t).sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    if (!subtitle.isNullOrBlank()) {
                        Text(
                            text = subtitle,
                            color = if (dark) Color(0xB3FFFFFF) else Color(0xFF525C6D),
                            fontSize = 13.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 2.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun BoxScope.StatusBarContrastScrim(darkForeground: Boolean) {
    val alpha = 0.06f
    Box(
        Modifier
            .align(Alignment.TopCenter)
            .fillMaxWidth()
            .height(WindowInsets.statusBars.asPaddingValues().calculateTopPadding())
            .background(if (darkForeground) Color.Black.copy(alpha = alpha) else Color.White.copy(alpha = alpha))
    )
}
