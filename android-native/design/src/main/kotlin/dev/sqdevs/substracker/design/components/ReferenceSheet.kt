package dev.sqdevs.substracker.design.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens

/**
 * Adaptive modal container matching iPadOS centered sheet (620dp regular / 680dp accessibility
 * on windows >= 540dp) and iPhone bottom sheet with single IME + navBars inset deduction.
 */
@Composable
fun ReferenceSheet(
    show: Boolean,
    title: String,
    onDismiss: () -> Unit,
    onDone: (() -> Unit)? = null,
    doneEnabled: Boolean = true,
    cancelLabel: String = "取消",
    doneLabel: String = "完成",
    footer: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    if (!show) return
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    val large = LocalDensity.current.fontScale >= 1.5f
    val bottomInset = WindowInsets.ime.union(WindowInsets.navigationBars).asPaddingValues().calculateBottomPadding()
    BoxWithConstraints(
        Modifier.fillMaxSize()
            .background(Color.Black.copy(alpha = if (AppTheme.isDark) 0.56f else 0.34f))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            ),
    ) {
        val isWide = maxWidth >= 540.dp
        val maxSheetW = if (large) IosReferenceTokens.ModalMaxWidthAccessibility else IosReferenceTokens.ModalMaxWidthRegular
        val maxSheetH = maxHeight * 0.90f
        Column(
            Modifier
                .align(if (isWide) Alignment.Center else Alignment.BottomCenter)
                .padding(bottom = if (isWide) bottomInset else bottomInset)
                .padding(horizontal = if (isWide) 24.dp else 0.dp)
                .then(if (isWide) Modifier.widthIn(max = maxSheetW) else Modifier)
                .fillMaxWidth()
                .heightIn(max = maxSheetH)
                .clip(if (isWide) RoundedCornerShape(24.dp) else RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp))
                .background(palette.groupedBackground)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = {},
                ),
        ) {
            ReferenceModalToolbar(
                title = title,
                onCancel = onDismiss,
                onDone = onDone,
                doneEnabled = doneEnabled,
                cancelLabel = cancelLabel,
                doneLabel = doneLabel,
            )
            Column(
                Modifier.weight(1f, fill = false)
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = IosReferenceTokens.OuterMargin, vertical = 8.dp),
                content = content,
            )
            if (footer != null) {
                Box(Modifier.fillMaxWidth().padding(horizontal = IosReferenceTokens.OuterMargin, vertical = 10.dp)) {
                    footer()
                }
            }
        }
    }
}
