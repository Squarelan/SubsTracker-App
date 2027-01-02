package dev.sqdevs.substracker.design.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.glass.GlassQualityTier
import dev.sqdevs.substracker.design.glass.GlassSurface
import dev.sqdevs.substracker.design.glass.LocalBackdropSource
import dev.sqdevs.substracker.design.glass.LocalNavigationPreferences
import dev.sqdevs.substracker.design.glass.LocalGlassEnvironment
import dev.sqdevs.substracker.design.glass.UseGlassBackdrop
import dev.sqdevs.substracker.design.theme.AppTheme
import top.yukonga.miuix.kmp.basic.Button
import top.yukonga.miuix.kmp.basic.ButtonDefaults
import top.yukonga.miuix.kmp.basic.Switch
import top.yukonga.miuix.kmp.basic.TextField
import top.yukonga.miuix.kmp.overlay.OverlayBottomSheet
import top.yukonga.miuix.kmp.overlay.OverlayDialog
import androidx.compose.foundation.text.KeyboardActions

@Composable
fun GlassAction(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    tint: Color? = null,
    size: Dp = 44.dp,
    badge: String? = null,
    accent: Boolean = false,
) {
    val env = LocalGlassEnvironment.current
    val source = LocalBackdropSource.current
    val colors = AppTheme.colors
    val dark = AppTheme.isDark
    val glassAllowed = source != null && env.tier.allowsBackdrop && !env.reduceMotion
    UseGlassBackdrop(source, active = glassAllowed)
    val headerForegroundDark = dev.sqdevs.substracker.design.glass.LocalHeaderForegroundDark.current ?: !dark
    val navPrefs = LocalNavigationPreferences.current
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val spec = dev.sqdevs.substracker.domain.logic.GlassSpecResolver.resolve(
        if (accent) dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.SAVE_BUTTON
        else dev.sqdevs.substracker.domain.logic.GlassSurfaceRole.ICON_BUTTON,
        dark, navPrefs,
        glassAllowed, env.reduceMotion, isPressed = pressed && enabled,
    )
    val density = LocalDensity.current
    val visualSize = size.coerceIn(40.dp, 44.dp)
    val touchSize = if (visualSize < 48.dp) 48.dp else visualSize
    val sizePx = with(density) { visualSize.toPx() }
    val optical = glassAllowed && source?.controller?.active == true
    val resolvedFg = dev.sqdevs.substracker.design.glass.resolveGlassActionForeground(
        accent = accent,
        accentColor = colors.accent,
        tintAlpha = spec.tintAlpha,
        isDark = dark,
        headerForegroundDark = headerForegroundDark,
        pageBg = colors.background,
        opticalActive = optical,
    )
    val tintColor = tint ?: resolvedFg.iconColor
    val scale by animateFloatAsState(if (pressed && enabled) 0.94f else 1f, label = "glassActionScale")
    Box(modifier.size(touchSize)) {
        Box(
            Modifier.matchParentSize().clickable(
                interactionSource = interaction, indication = null,
                enabled = enabled, role = Role.Button, onClick = onClick,
            ),
            contentAlignment = Alignment.Center,
        ) {
            GlassSurface(
                source = source,
                tier = env.tier,
                shape = CircleShape,
                widthPx = sizePx,
                heightPx = sizePx,
                radiusPx = sizePx / 2f,
                spec = spec,
                tintColor = if (accent) colors.accent else null,
                modifier = Modifier.size(visualSize).graphicsLayer {
                    scaleX = scale; scaleY = scale
                },
            ) {
                Box(
                    Modifier.fillMaxSize()
                        .then(
                            if (resolvedFg.scrimColor != null && tint == null) {
                                Modifier.clip(CircleShape).background(resolvedFg.scrimColor)
                            } else Modifier
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(icon, contentDescription, tint = if (enabled) tintColor else tintColor.copy(alpha = 0.38f), modifier = Modifier.size(23.dp))
                    if (badge != null) {
                        Text(
                            badge, color = Color.White, fontSize = 9.sp, fontWeight = FontWeight.Bold,
                            modifier = Modifier.align(Alignment.TopEnd).padding(top = 1.dp, end = 1.dp)
                                .background(colors.danger, CircleShape).padding(horizontal = 4.dp, vertical = 1.dp),
                        )
                    }
                }
            }
        }
    }
}

/** Lightweight row-level button: no backdrop capture, never triggers a per-row snapshot. */
@Composable
fun LightAction(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    tint: Color? = null,
    enabled: Boolean = true,
) {
    val colors = AppTheme.colors
    Box(
        Modifier.size(48.dp).clip(CircleShape).clickable(enabled = enabled, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription, tint = tint ?: colors.secondaryText, modifier = Modifier.size(21.dp))
    }
}

@Composable
fun AppButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    destructive: Boolean = false,
    secondary: Boolean = false,
) {
    val colors = AppTheme.colors
    val bg = when {
        destructive -> colors.danger
        secondary -> colors.fill2
        else -> colors.accent
    }
    val fg = when {
        destructive -> Color.White
        secondary -> colors.onBackground
        else -> Color.White
    }
    Button(
        onClick = onClick,
        modifier = modifier.heightIn(min = 48.dp),
        enabled = enabled,
        cornerRadius = 14.dp,
        colors = ButtonDefaults.buttonColors(color = bg, disabledColor = colors.fill2, contentColor = fg, disabledContentColor = colors.tertiaryText),
        insideMargin = androidx.compose.foundation.layout.PaddingValues(horizontal = 16.dp, vertical = 10.dp),
    ) { Text(text, color = fg, fontWeight = FontWeight.SemiBold, fontSize = 15.sp) }
}

@Composable
fun AppTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    error: String? = null,
    singleLine: Boolean = true,
    enabled: Boolean = true,
    password: Boolean = false,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    keyboardActions: KeyboardActions = KeyboardActions.Default,
    minLines: Int = 1,
    maxLines: Int = if (singleLine) 1 else Int.MAX_VALUE,
    trailing: (@Composable () -> Unit)? = null,
) {
    val colors = AppTheme.colors
    Column(modifier) {
        TextField(
            value = value,
            onValueChange = onValueChange,
            modifier = Modifier.fillMaxWidth(),
            label = label,
            useLabelAsPlaceholder = true,
            enabled = enabled,
            singleLine = singleLine,
            minLines = minLines,
            maxLines = maxLines,
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            visualTransformation = if (password) PasswordVisualTransformation() else VisualTransformation.None,
            cornerRadius = 14.dp,
            trailingIcon = trailing,
        )
        if (!error.isNullOrBlank()) {
            Text(error, color = colors.danger, fontSize = 12.sp, modifier = Modifier.padding(start = 12.dp, top = 4.dp))
        }
    }
}

@Composable
fun SectionCard(
    modifier: Modifier = Modifier,
    title: String? = null,
    contentPadding: Dp = 16.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = AppTheme.colors
    Column(modifier.fillMaxWidth()) {
        if (title != null) {
            Text(
                title, color = colors.secondaryText, fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier.padding(start = 4.dp, bottom = 8.dp),
            )
        }
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(colors.cardSurface)
                .padding(contentPadding),
            content = content,
        )
    }
}

@Composable
fun PreferenceRow(
    title: String,
    summary: String? = null,
    icon: ImageVector? = null,
    iconTint: Color? = null,
    valueText: String? = null,
    onClick: (() -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp)
            .then(if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier)
            .padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Box(
                Modifier.size(34.dp).clip(RoundedCornerShape(9.dp)).background((iconTint ?: colors.accent).copy(alpha = 0.16f)),
                contentAlignment = Alignment.Center,
            ) { Icon(icon, null, tint = iconTint ?: colors.accent, modifier = Modifier.size(19.dp)) }
            Spacer(Modifier.width(12.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(title, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (!summary.isNullOrBlank()) {
                Text(summary, color = colors.secondaryText, fontSize = 12.sp, maxLines = 3, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp))
            }
        }
        if (valueText != null) {
            Text(valueText, color = colors.secondaryText, fontSize = 13.sp, maxLines = 1, modifier = Modifier.padding(start = 8.dp))
        }
        if (trailing != null) {
            Spacer(Modifier.width(8.dp)); trailing()
        } else if (onClick != null) {
            Icon(Icons.Rounded.ChevronRight, null, tint = colors.tertiaryText, modifier = Modifier.size(20.dp))
        }
    }
}

@Composable
fun SwitchRow(
    title: String,
    summary: String? = null,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    enabled: Boolean = true,
    icon: ImageVector? = null,
) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Box(
                Modifier.size(34.dp).clip(RoundedCornerShape(9.dp)).background(colors.accent.copy(alpha = 0.16f)),
                contentAlignment = Alignment.Center,
            ) { Icon(icon, null, tint = colors.accent, modifier = Modifier.size(19.dp)) }
            Spacer(Modifier.width(12.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(title, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.Medium)
            if (summary != null) Text(summary, color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.padding(top = 2.dp))
        }
        Switch(checked = checked, onCheckedChange = onCheckedChange, enabled = enabled)
    }
}

@Composable
fun AppDialog(
    show: Boolean,
    title: String,
    summary: String? = null,
    confirmText: String = "确定",
    dismissText: String = "取消",
    destructive: Boolean = false,
    onConfirm: () -> Unit,
    onDismiss: () -> Unit,
    content: (@Composable ColumnScope.() -> Unit)? = null,
) {
    val colors = AppTheme.colors
    OverlayDialog(
        show = show,
        title = title,
        summary = summary,
        onDismissRequest = onDismiss,
        backgroundColor = colors.cardSurface,
        content = {
            if (content != null) {
                Column(Modifier.fillMaxWidth().padding(top = 8.dp), content = content)
            }
            Row(Modifier.fillMaxWidth().padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                AppButton(dismissText, onDismiss, Modifier.weight(1f), secondary = true)
                AppButton(confirmText, onConfirm, Modifier.weight(1f), destructive = destructive)
            }
        },
    )
}

@Composable
fun AppSheet(
    show: Boolean,
    title: String,
    onDismiss: () -> Unit,
    endAction: (@Composable () -> Unit)? = null,
    actions: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    val colors = AppTheme.colors
    OverlayBottomSheet(
        show = show,
        title = title,
        onDismissRequest = onDismiss,
        backgroundColor = colors.cardSurface,
        endAction = endAction,
        content = {
            Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp)) {
                if (actions == null) {
                    Column(
                        Modifier.fillMaxWidth().testTag("app-sheet-body").verticalScroll(rememberScrollState()),
                        content = content,
                    )
                } else {
                    // Keep the primary action pinned below the scrollable body: validation
                    // errors, long forms and the IME can shrink the body, but the footer stays
                    // visible and reachable on short screens and at large font scales.
                    Column(
                        Modifier.fillMaxWidth().weight(1f, fill = false).testTag("app-sheet-body").verticalScroll(rememberScrollState()),
                        content = content,
                    )
                    Spacer(Modifier.height(8.dp))
                    Box(Modifier.fillMaxWidth()) { actions() }
                }
            }
        },
    )
}

@Composable
fun EmptyState(title: String, subtitle: String? = null, actionLabel: String? = null, onAction: (() -> Unit)? = null) {
    val colors = AppTheme.colors
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(title, color = colors.onBackground, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
        if (subtitle != null) Text(subtitle, color = colors.secondaryText, fontSize = 13.sp, modifier = Modifier.padding(top = 6.dp))
        if (actionLabel != null && onAction != null) {
            Spacer(Modifier.height(16.dp)); AppButton(actionLabel, onAction)
        }
    }
}

@Composable
fun ErrorBanner(message: String, onRetry: (() -> Unit)? = null) {
    val colors = AppTheme.colors
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.dangerSoft).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(message, color = colors.danger, fontSize = 13.sp, modifier = Modifier.weight(1f))
        if (onRetry != null) {
            Text("重试", color = colors.danger, fontSize = 13.sp, fontWeight = FontWeight.Bold,
                modifier = Modifier.clickable(onClick = onRetry).padding(8.dp))
        }
    }
}

@Composable
fun InfoBanner(message: String, warning: Boolean = false) {
    val colors = AppTheme.colors
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp))
        .background(if (warning) colors.amberSoft else colors.fill1).padding(12.dp)) {
        Text(message, color = if (warning) colors.amber else colors.secondaryText, fontSize = 13.sp)
    }
}

@Composable
fun SnackbarBanner(message: String?, modifier: Modifier = Modifier) {
    val colors = AppTheme.colors
    AnimatedVisibility(message != null, enter = fadeIn(), exit = fadeOut(), modifier = modifier) {
        Box(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(colors.onBackground.copy(alpha = 0.92f))
                .padding(horizontal = 16.dp, vertical = 12.dp)
        ) {
            Text(message ?: "", color = colors.background, fontSize = 14.sp)
        }
    }
}

@Composable
fun Pill(text: String, color: Color, modifier: Modifier = Modifier) {
    Text(
        text, color = color, fontSize = 11.sp, fontWeight = FontWeight.SemiBold,
        modifier = modifier.clip(RoundedCornerShape(50)).background(color.copy(alpha = 0.14f)).padding(horizontal = 8.dp, vertical = 3.dp),
    )
}

@Composable
fun SettingIconGroup(title: String, content: @Composable ColumnScope.() -> Unit) {
    SectionCard(title = title) { content() }
}
