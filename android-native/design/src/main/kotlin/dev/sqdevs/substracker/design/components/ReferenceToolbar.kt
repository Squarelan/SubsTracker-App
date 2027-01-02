package dev.sqdevs.substracker.design.components

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens

/**
 * Compact trailing pill grouping two detail toolbar actions (e.g. Edit + More)
 * matching iOS M43/M48 single compact pill chrome.
 */
@Composable
fun ReferenceActionPillGroup(
    firstIcon: ImageVector,
    firstLabel: String,
    onFirstClick: () -> Unit,
    secondIcon: ImageVector,
    secondLabel: String,
    onSecondClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    val bg = if (AppTheme.isDark) Color(0xCC2C2C2E) else Color(0xE6FFFFFF)
    Row(
        modifier.height(40.dp).clip(CircleShape).background(bg).padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(40.dp).clip(CircleShape)
                .clickable(role = Role.Button, onClick = onFirstClick)
                .semantics { contentDescription = firstLabel },
            contentAlignment = Alignment.Center,
        ) {
            Icon(firstIcon, firstLabel, tint = palette.label, modifier = Modifier.size(20.dp))
        }
        Box(Modifier.width(0.5.dp).height(18.dp).background(palette.separator))
        Box(
            Modifier.size(40.dp).clip(CircleShape)
                .clickable(role = Role.Button, onClick = onSecondClick)
                .semantics { contentDescription = secondLabel },
            contentAlignment = Alignment.Center,
        ) {
            Icon(secondIcon, secondLabel, tint = palette.label, modifier = Modifier.size(20.dp))
        }
    }
}

/** Modal header matching iOS cancel (left) / centered title / done (right) bar. */
@Composable
fun ReferenceModalToolbar(
    title: String,
    onCancel: () -> Unit,
    onDone: (() -> Unit)? = null,
    doneEnabled: Boolean = true,
    cancelLabel: String = "取消",
    doneLabel: String = "完成",
    modifier: Modifier = Modifier,
) {
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    Row(
        modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 12.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Box(
            Modifier.size(44.dp).clip(CircleShape)
                .background(palette.fillTertiary)
                .clickable(role = Role.Button, onClick = onCancel)
                .semantics { contentDescription = cancelLabel },
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Rounded.Close, cancelLabel, tint = palette.label, modifier = Modifier.size(20.dp))
        }
        Spacer(Modifier.width(8.dp))
        Text(
            text = title,
            color = palette.label,
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
        )
        Spacer(Modifier.width(8.dp))
        if (onDone != null) {
            Box(
                Modifier.size(44.dp).clip(CircleShape)
                    .background(if (doneEnabled) palette.accent else palette.fillTertiary)
                    .clickable(enabled = doneEnabled, role = Role.Button, onClick = onDone)
                    .semantics { contentDescription = doneLabel },
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    Icons.Rounded.Check, doneLabel,
                    tint = if (doneEnabled) Color.White else palette.tertiaryLabel,
                    modifier = Modifier.size(20.dp),
                )
            }
        } else {
            Spacer(Modifier.size(44.dp))
        }
    }
}

/** Colored 28×28 rounded-square settings icon badge matching iOS Settings home rows. */
@Composable
fun ReferenceSettingsIcon(
    icon: ImageVector,
    backgroundColor: Color,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier.size(IosReferenceTokens.SettingsIconSize)
            .clip(RoundedCornerShape(IosReferenceTokens.SettingsIconRadius))
            .background(backgroundColor),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
    }
}
