package dev.sqdevs.substracker.feature.subscriptions

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.offset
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.IntOffset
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
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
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
import kotlin.math.abs
import kotlin.math.roundToInt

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
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val resolved = resolveSubscriptionIcon(
        listOf(subscription.name, subscription.customType, subscription.category),
        subscription.iconState?.icon,
    )
    val rawFg = iconColor(resolved.color, dark)
    val isVeryDark = (0.299f * rawFg.red + 0.587f * rawFg.green + 0.114f * rawFg.blue) < 0.22f
    val badgeBg = if (isIosParity) {
        if (dark && isVeryDark) Color(0xFF3A3A3C) else iconColor(resolved.color, false)
    } else {
        rawFg.copy(alpha = 0.16f)
    }
    val glyphTint = when {
        isIosParity -> Color.White
        dark && isVeryDark -> Color(0xFFE5E7EB)
        else -> rawFg
    }
    val corner = if (isIosParity) (size * 0.26f) else (size * 0.30f)
    Box(
        modifier.size(size).clip(RoundedCornerShape(corner)).background(badgeBg),
        contentAlignment = Alignment.Center,
    ) {
        if (resolved.mode == "character") {
            Text(resolved.value, color = glyphTint, fontSize = (size.value * 0.44f).sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        } else {
            Icon(subscriptionIconVector(resolved.value), null, tint = glyphTint, modifier = Modifier.size(size * 0.55f))
        }
        if (pending) {
            Box(Modifier.align(Alignment.TopEnd).padding(3.dp).size(7.dp).clip(CircleShape).background(AppTheme.colors.amber))
        }
    }
}

/** Swipe reveal actions: LTR reveals renew only for renewable items; RTL reveals edit/toggle/delete. Whole swipe never executes an action. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SwipeableSubscriptionRow(
    sub: Subscription,
    timezone: String,
    onClick: () -> Unit,
    onMore: () -> Unit,
    onRenew: () -> Unit,
    onEdit: () -> Unit,
    onToggle: () -> Unit,
    onDelete: () -> Unit,
    pendingIcon: Boolean = false,
    highlight: Boolean = false,
    now: Instant = Instant.now(),
    allowTwoLineTitle: Boolean = false,
    grouped: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val colors = AppTheme.colors
    val density = LocalDensity.current
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    val leftReveal = if (sub.canRenew) 88.dp else 0.dp
    val rightReveal = 192.dp
    val leftPx = with(density) { leftReveal.toPx() }
    val rightPx = with(density) { rightReveal.toPx() }
    var offsetX by remember(sub.id) { mutableFloatStateOf(0f) }
    val shape = if (grouped) RoundedCornerShape(0.dp) else RoundedCornerShape(18.dp)
    Box(modifier.fillMaxWidth().clip(shape)) {
        // Only compose the reveal actions while the row is actually displaced; an idle row never
        // draws action backgrounds (prevents any corner bleeding at the rounded clip).
        if (offsetX != 0f) Row(Modifier.matchParentSize(), verticalAlignment = Alignment.CenterVertically) {
            if (sub.canRenew) {
                SwipeAction("续订", if (isIosParity) iosPalette.accent else colors.accent, modifier = Modifier.width(leftReveal).fillMaxHeight()) { offsetX = 0f; onRenew() }
            }
            Spacer(Modifier.weight(1f))
            SwipeAction("编辑", colors.fill2, colors.onBackground, Modifier.width(64.dp).fillMaxHeight()) { offsetX = 0f; onEdit() }
            SwipeAction(if (sub.isActive) "停用" else "启用", colors.amberSoft, colors.amber, Modifier.width(64.dp).fillMaxHeight()) { offsetX = 0f; onToggle() }
            SwipeAction("删除", colors.danger, Color.White, Modifier.width(64.dp).fillMaxHeight()) { offsetX = 0f; onDelete() }
        }
        Box(
            Modifier.fillMaxWidth()
                .offset { IntOffset(offsetX.roundToInt(), 0) }
                .clip(shape)
                .background(if (grouped && highlight) iosPalette.rowSelected else colors.cardSurface)
                .pointerInput(sub.id, leftPx, rightPx) {
                    detectHorizontalDragGestures(
                        onHorizontalDrag = { change, amount ->
                            change.consume()
                            val next = (offsetX + amount).coerceIn(-rightPx, leftPx)
                            offsetX = next
                        },
                        onDragEnd = {
                            offsetX = when {
                                offsetX > leftPx * 0.45f && leftPx > 0f -> leftPx
                                offsetX < -rightPx * 0.45f -> -rightPx
                                else -> 0f
                            }
                        },
                        onDragCancel = { offsetX = 0f },
                    )
                },
        ) {
            SubscriptionRow(
                sub = sub, timezone = timezone, onClick = onClick, onMore = onMore,
                pendingIcon = pendingIcon, highlight = highlight, onLongClick = onMore,
                now = now, allowTwoLineTitle = allowTwoLineTitle, grouped = grouped,
            )
        }
    }
}

@Composable
private fun SwipeAction(
    label: String,
    background: Color,
    foreground: Color = Color.White,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Box(modifier.background(background).clickable(role = Role.Button, onClick = onClick), contentAlignment = Alignment.Center) {
        Text(label, color = foreground, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SubscriptionRow(
    sub: Subscription,
    timezone: String,
    onClick: () -> Unit,
    onMore: () -> Unit,
    pendingIcon: Boolean = false,
    highlight: Boolean = false,
    now: Instant = Instant.now(),
    allowTwoLineTitle: Boolean = false,
    grouped: Boolean = false,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
) {
    val colors = AppTheme.colors
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    val days = sub.daysRemaining(timezone, now)
    val amountText = if (sub.amount == null) "未定价" else formatAmount(sub.amount, sub.currency)
    val metaParts = buildList {
        if (sub.category.isNotBlank()) add(sub.category)
        if (!isIosParity && sub.customType.isNotBlank()) add(sub.customType)
        add(sub.periodLabel)
        if (isIosParity && sub.useLunar) add("农历")
    }
    val statusColor = when {
        days != null && days < 0 -> if (isIosParity) iosPalette.destructive else colors.danger
        days != null && days <= 7 -> if (isIosParity) iosPalette.warning else colors.amber
        days != null -> if (isIosParity) iosPalette.positive else colors.online
        else -> colors.tertiaryText
    }
    if (isIosParity) {
        val dateText = when {
            sub.isLifetime -> sub.startDate?.let { resolveCalendarDay(it, timezone)?.formatted ?: it.take(10) }?.let { "购于 $it" } ?: "永久有效"
            else -> sub.expiryLabel
        }
        val rightStatus = when {
            !sub.isActive -> "已停用"
            sub.isLifetime -> "永久"
            days != null -> formatExpiryCountdown(days)
            else -> "待确认"
        }
        Row(
            modifier.fillMaxWidth().heightIn(min = 66.dp)
                .background(if (highlight) iosPalette.rowSelected else Color.Transparent)
                .combinedClickable(role = Role.Button, onClick = onClick, onLongClick = onLongClick)
                .padding(horizontal = IosReferenceTokens.RowHorizontalPadding, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SubscriptionIconBadge(sub, size = IosReferenceTokens.ListIconSize, pending = pendingIcon)
            Spacer(Modifier.width(IosReferenceTokens.ListIconTextGap))
            Column(Modifier.weight(1f)) {
                Text(
                    sub.name.ifBlank { "未命名订阅" },
                    color = iosPalette.label,
                    fontSize = 16.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = if (allowTwoLineTitle) 2 else 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    metaParts.joinToString(" "),
                    color = iosPalette.secondaryLabel,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp),
                )
                Text(
                    dateText,
                    style = IosReferenceTokens.TabularDate,
                    color = iosPalette.tertiaryLabel,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 1.dp),
                )
            }
            Spacer(Modifier.width(8.dp))
            Column(horizontalAlignment = Alignment.End) {
                Text(
                    amountText,
                    style = IosReferenceTokens.TabularAmount,
                    color = if (sub.amount == null) iosPalette.tertiaryLabel else iosPalette.label,
                    maxLines = 1,
                )
                Text(
                    rightStatus,
                    color = if (!sub.isActive) iosPalette.tertiaryLabel else if (sub.isLifetime) iosPalette.positive else statusColor,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
        }
        return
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
            .combinedClickable(role = Role.Button, onClick = onClick, onLongClick = onLongClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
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
