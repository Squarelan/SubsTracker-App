package dev.sqdevs.substracker.feature.subscriptions

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.LightAction
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.iconColor
import dev.sqdevs.substracker.design.theme.subscriptionIconVector
import dev.sqdevs.substracker.domain.logic.LifecycleState
import dev.sqdevs.substracker.domain.logic.LunarCalendar
import dev.sqdevs.substracker.domain.logic.SubscriptionMode
import dev.sqdevs.substracker.domain.logic.calendarDayFromInstant
import dev.sqdevs.substracker.domain.logic.formatAmount
import dev.sqdevs.substracker.domain.logic.formatExpiryCountdown
import dev.sqdevs.substracker.domain.logic.resolveCalendarDay
import dev.sqdevs.substracker.domain.logic.resolveSubscriptionIcon
import dev.sqdevs.substracker.domain.model.PaymentRecord
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import kotlinx.serialization.json.JsonObject
import java.time.Instant

data class RenewRequest(val paymentDate: String?, val amount: Double?, val multiplier: Int, val note: String?)

data class SubscriptionActions(
    val onEdit: (Subscription) -> Unit,
    val onClone: (Subscription) -> Unit,
    val onDelete: (Subscription, (Boolean, String?) -> Unit) -> Unit,
    val onToggle: (Subscription, Boolean, (Boolean, String?) -> Unit) -> Unit,
    val onRenew: (Subscription, RenewRequest, (Boolean, String?) -> Unit) -> Unit,
    val onTestNotify: (Subscription, (Boolean, String?) -> Unit) -> Unit,
    val onChangeIcon: (Subscription, SubscriptionIconPreference, Int, (Boolean, String?) -> Unit) -> Unit,
    val onResolveIcon: (Subscription, Boolean, SubscriptionIconPreference, SubscriptionIconState, (Boolean, String?) -> Unit) -> Unit,
    val onUpdatePayment: (Subscription, String, JsonObject, (Boolean, String?) -> Unit) -> Unit,
    val onDeletePayment: (Subscription, String, (Boolean, String?) -> Unit) -> Unit,
    val onReplaceReminders: (Subscription, List<ReminderRule>, (Boolean, List<ReminderRule>?, String?) -> Unit) -> Unit,
    val onAcknowledge: (Subscription, String, (Boolean, String?) -> Unit) -> Unit,
    val onApplyPreset: (Subscription, (Boolean, String?) -> Unit) -> Unit,
    val pendingIcons: Map<String, SubscriptionIconPreference> = emptyMap(),
    val iconConflicts: Map<String, SubscriptionIconState> = emptyMap(),
)

fun Subscription.daysRemaining(timezone: String, now: Instant = Instant.now()): Int? {
    if (isLifetime || isUnknownMode) return null
    val raw = effectiveExpiryRaw ?: return null
    val day = resolveCalendarDay(raw, timezone) ?: return null
    return calendarDayFromInstant(now, timezone).daysUntil(day)
}

fun Subscription.isExpiringSoon(timezone: String, now: Instant = Instant.now()): Boolean {
    val d = daysRemaining(timezone, now) ?: return false
    return lifecycleState == "normal" && isActive && !isLifetime && !isUnknownMode && d in 0..7
}

fun Subscription.isOverdue(timezone: String, now: Instant = Instant.now()): Boolean {
    val d = daysRemaining(timezone, now) ?: return false
    return lifecycleState == "normal" && isActive && !isLifetime && !isUnknownMode && d < 0
}

@Composable
fun SubscriptionIconBadge(
    subscription: Subscription,
    size: Dp = 46.dp,
    pending: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val dark = AppTheme.isDark
    val resolved = resolveSubscriptionIcon(
        listOf(subscription.name, subscription.customType, subscription.category),
        subscription.iconState?.icon,
    )
    val fg = iconColor(resolved.color, dark)
    Box(
        modifier.size(size).clip(RoundedCornerShape(size * 0.30f)).background(fg.copy(alpha = 0.16f)),
        contentAlignment = Alignment.Center,
    ) {
        if (resolved.mode == "character") {
            Text(resolved.value, color = fg, fontSize = (size.value * 0.44f).sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        } else {
            Icon(subscriptionIconVector(resolved.value), null, tint = fg, modifier = Modifier.size(size * 0.55f))
        }
        if (pending) {
            Box(Modifier.align(Alignment.TopEnd).padding(3.dp).size(7.dp).clip(CircleShape).background(AppTheme.colors.amber))
        }
    }
}

@Composable
fun SubscriptionRow(
    sub: Subscription,
    timezone: String,
    onClick: () -> Unit,
    onMore: () -> Unit,
    pendingIcon: Boolean = false,
    highlight: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val colors = AppTheme.colors
    val now = Instant.now()
    val days = sub.daysRemaining(timezone, now)
    val amountText = if (sub.amount == null) "未定价" else formatAmount(sub.amount, sub.currency)
    val metaParts = buildList {
        if (sub.category.isNotBlank()) add(sub.category)
        if (sub.customType.isNotBlank()) add(sub.customType)
        add(sub.periodLabel)
    }
    val expiryText = buildString {
        append(sub.expiryLabel)
        if (days != null) append(" · ${formatExpiryCountdown(days)}")
        if (sub.useLunar) {
            val lunar = resolveCalendarDay(sub.effectiveExpiryRaw, timezone)?.localDate
                ?.let { LunarCalendar.solarToLunar(it.year, it.monthValue, it.dayOfMonth)?.fullText }
            if (lunar != null) append(" · 农历 $lunar")
        }
    }
    Row(
        modifier.fillMaxWidth().heightIn(min = 64.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(if (highlight) colors.accent.copy(alpha = 0.10f) else Color.Transparent)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 6.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        SubscriptionIconBadge(sub, pending = pendingIcon)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    sub.name.ifBlank { "未命名订阅" }, color = colors.onBackground, fontSize = 16.sp,
                    fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (!sub.isActive) { Spacer(Modifier.width(6.dp)); Pill("已停用", colors.tertiaryText) }
                if (sub.isLifetime) { Spacer(Modifier.width(6.dp)); Pill("永久", colors.online) }
                if (sub.isOnce) { Spacer(Modifier.width(6.dp)); Pill("一次性", colors.amber) }
                if (sub.isUnknownMode) { Spacer(Modifier.width(6.dp)); Pill("暂不支持", colors.tertiaryText) }
            }
            Text(
                metaParts.joinToString(" · "), color = colors.secondaryText, fontSize = 12.sp,
                maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp),
            )
            Text(
                expiryText,
                color = when {
                    days != null && days < 0 -> colors.danger
                    days != null && days <= 7 -> colors.amber
                    else -> colors.tertiaryText
                },
                fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(top = 2.dp),
            )
        }
        Spacer(Modifier.width(8.dp))
        Column(horizontalAlignment = Alignment.End) {
            Text(
                amountText, color = if (sub.amount == null) colors.tertiaryText else colors.onBackground,
                fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
            )
            if (sub.amount != null) {
                Text(sub.currency.uppercase(), color = colors.tertiaryText, fontSize = 10.sp)
            }
            if (sub.lifecycleState != "normal") {
                Text(LifecycleState.parse(sub.lifecycleState).wireValue, color = colors.tertiaryText, fontSize = 10.sp)
            }
        }
        LightAction(Icons.Rounded.MoreVert, "更多操作：${sub.name}", onMore, modifier = Modifier.padding(start = 2.dp))
    }
}
