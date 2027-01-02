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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material.icons.rounded.Notifications
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.EmptyState
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.components.ReferenceActionPillGroup
import dev.sqdevs.substracker.design.components.ReferenceHairline
import dev.sqdevs.substracker.design.components.ReferenceSection
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.smoothstep
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.IosReferenceTokens
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import kotlinx.coroutines.delay
import dev.sqdevs.substracker.domain.logic.ExpiryAction
import dev.sqdevs.substracker.domain.logic.SubscriptionMode
import dev.sqdevs.substracker.domain.logic.formatAmount
import dev.sqdevs.substracker.domain.logic.formatExpiryCountdown
import dev.sqdevs.substracker.domain.logic.resolveCalendarDay
import dev.sqdevs.substracker.domain.model.PaymentRecord
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import java.time.Instant
import java.util.Locale

@Composable
fun SubscriptionDetailScreen(
    subscriptionId: String,
    sub: Subscription?,
    serverName: String,
    timezone: String,
    chrome: ShellChrome,
    actions: SubscriptionActions,
    onBack: () -> Unit,
    onEdit: (Subscription) -> Unit,
    onRefresh: () -> Unit,
    onDeleted: () -> Unit,
    showBack: Boolean = true,
    showDockInDetail: Boolean = false,
) {
    val colors = AppTheme.colors
    val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
    val iosPalette = IosReferenceTokens.palette(AppTheme.isDark)
    val scroll = rememberScrollState()
    val density = LocalDensity.current
    val collapsePx = with(density) { 56.dp.toPx() }
    val collapse = remember(scroll.value) { smoothstep(0f, 1f, if (collapsePx > 0) (scroll.value / collapsePx).coerceIn(0f, 1f) else 1f) }
    // Cross-midnight ticker (P7-31) so countdown updates without requiring manual navigation.
    var minuteBucket by remember { mutableLongStateOf(System.currentTimeMillis() / 60_000L) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(15_000)
            minuteBucket = System.currentTimeMillis() / 60_000L
        }
    }
    var showActions by remember { mutableStateOf(false) }
    var showRenew by remember { mutableStateOf(false) }
    var showIcon by remember { mutableStateOf(false) }
    var showReminders by remember { mutableStateOf(false) }
    var showDelete by remember { mutableStateOf(false) }
    var showTest by remember { mutableStateOf(false) }
    var paymentId by remember { mutableStateOf<String?>(null) }
    var conflictLocal by remember { mutableStateOf<SubscriptionIconPreference?>(null) }

    if (sub == null) {
        ScreenScaffold(
            title = "订阅详情", subtitle = null, collapse = collapse, largeTitle = false,
            glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
            showDock = false, navPrefs = chrome.prefs,
            onBack = onBack,
        ) { padding ->
            Column(Modifier.fillMaxWidth().padding(padding)) {
                EmptyState("记录不存在或已被删除", "返回列表刷新后重试；同名订阅不会被自动替代。", "返回列表", onBack)
                AppButton("刷新", onRefresh, Modifier.fillMaxWidth().padding(horizontal = 24.dp), secondary = true)
            }
        }
        return
    }

    val now = Instant.ofEpochMilli(minuteBucket * 60_000L)
    val days = sub.daysRemaining(timezone, now)
    val payments = sub.paymentHistory.sortedByDescending { it.date }
    val selectedPayment = payments.firstOrNull { it.id == paymentId }
    val serverConflict = actions.iconConflicts[sub.id]
    val expectedRevision = sub.iconState?.revision ?: sub.revision
    val modeLabel = when (sub.mode) {
        SubscriptionMode.CYCLE -> "循环"
        SubscriptionMode.RESET -> "到期重置"
        SubscriptionMode.ONCE -> "一次性"
        SubscriptionMode.LIFETIME -> "永久"
        SubscriptionMode.UNKNOWN -> "暂不支持"
    }

    ScreenScaffold(
        title = sub.name.ifBlank { "订阅详情" },
        subtitle = null, collapse = collapse, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
        showDock = isIosParity && showDockInDetail,
        dockItems = chrome.dockItems,
        selectedDockIndex = chrome.selectedDockIndex,
        onDockSelect = chrome.onDockSelect,
        onDockReselect = chrome.onDockReselect,
        navPrefs = chrome.prefs,
        onBack = if (showBack) onBack else null,
        actions = if (isIosParity) emptyList() else listOf(
            TopBarAction(Icons.Rounded.Edit, "编辑订阅", { onEdit(sub) }, secondary = true),
            TopBarAction(Icons.Rounded.MoreVert, "更多", { showActions = true }),
        ),
        trailingActionsOverride = if (isIosParity) {
            {
                ReferenceActionPillGroup(
                    firstIcon = Icons.Rounded.Edit,
                    firstLabel = "编辑订阅",
                    onFirstClick = { onEdit(sub) },
                    secondIcon = Icons.Rounded.MoreHoriz,
                    secondLabel = "更多",
                    onSecondClick = { showActions = true },
                )
            }
        } else null,
        modals = {
            SubscriptionActionsSheet(
                sub = if (showActions) sub else null,
                onDismiss = { showActions = false },
                onEdit = { showActions = false; onEdit(sub) },
                onClone = { showActions = false; actions.onClone(sub) },
                onToggle = { showActions = false; actions.onToggle(sub, !sub.isActive) { _, _ -> } },
                onRenew = { showActions = false; showRenew = true },
                onIcon = { showActions = false; showIcon = true },
                onTestNotify = { showActions = false; showTest = true },
                onDelete = { showActions = false; showDelete = true },
            )
            RenewSheet(showRenewSub(sub, showRenew), timezone = timezone, onDismiss = { showRenew = false }, onSubmit = { req ->
                // P7-15: only close renew sheet on confirmed success; keep open on failure/unknown write.
                actions.onRenew(sub, req) { ok, _ -> if (ok) showRenew = false }
            })
            IconPickerSheet(if (showIcon) sub else null, onDismiss = { showIcon = false }, onApply = { pref ->
                conflictLocal = pref
                actions.onChangeIcon(sub, pref, expectedRevision) { ok, _ -> if (ok) showIcon = false }
            })
            if (showReminders || sub.reminderRules.isNotEmpty() && false) {
                ReminderRulesEditorSheet(sub = sub, onDismiss = { showReminders = false }, onSave = { rules ->
                    actions.onReplaceReminders(sub, rules) { ok, _, _ -> if (ok) showReminders = false }
                }, onApplyPreset = { actions.onApplyPreset(sub) { ok, _ -> if (ok) showReminders = false } })
            }
            selectedPayment?.let { payment ->
                PaymentEditorDialog(
                    sub = sub, payment = payment, timezone = timezone, onDismiss = { paymentId = null },
                    onSave = { payload ->
                        actions.onUpdatePayment(sub, payment.id, payload) { ok, _ -> if (ok) paymentId = null }
                    },
                    onDelete = {
                        actions.onDeletePayment(sub, payment.id) { ok, _ -> if (ok) paymentId = null }
                    },
                )
            }
            if (showDelete) {
                AppDialog(
                    show = true, title = "确定删除此订阅？", destructive = true, confirmText = "删除",
                    summary = "实例：$serverName\n订阅：${sub.name}（短 ID ${sub.id.take(12)}）\n到期：${sub.expiryLabel}\n将同时影响 ${sub.paymentHistory.size} 条付款记录与 ${sub.reminderRules.size} 条提醒规则。",
                    onConfirm = { actions.onDelete(sub) { ok, _ -> showDelete = false; if (ok) onDeleted() } },
                    onDismiss = { showDelete = false },
                )
            }
            if (showTest) {
                AppDialog(
                    show = true, title = "发送测试通知？", confirmText = "发送",
                    summary = "将向 $serverName 当前启用的真实通知渠道发送关于「${sub.name}」的测试通知，可能真实送达。",
                    onConfirm = { actions.onTestNotify(sub) { _, _ -> }; showTest = false },
                    onDismiss = { showTest = false },
                )
            }
            if (conflictLocal != null && serverConflict != null) {
                IconConflictDialog(
                    sub = sub, localIcon = conflictLocal!!, serverState = serverConflict,
                    onAdoptRemote = { actions.onResolveIcon(sub, true, conflictLocal!!, serverConflict) { _, _ -> conflictLocal = null } },
                    onOverwrite = { actions.onResolveIcon(sub, false, conflictLocal!!, serverConflict) { _, _ -> conflictLocal = null } },
                    onDismiss = { conflictLocal = null },
                )
            }
        },
    ) { padding ->
        Column(
            Modifier.fillMaxWidth().verticalScroll(scroll).padding(horizontal = 16.dp)
                .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding()),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            SectionCard {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    SubscriptionIconBadge(sub, 64.dp, pending = actions.pendingIcons.containsKey(sub.id) || actions.iconConflicts.containsKey(sub.id))
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f)) {
                        Text(sub.name, color = colors.onBackground, fontSize = 21.sp, fontWeight = FontWeight.Bold)
                        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Pill("$modeLabel", colors.accent)
                            Pill(if (sub.isActive) "启用中" else "已停用", if (sub.isActive) colors.online else colors.tertiaryText)
                            if (sub.lifecycleState != "normal") Pill(sub.lifecycleState, colors.amber)
                            if (actions.pendingIcons.containsKey(sub.id)) Pill("图标待同步", colors.amber)
                        }
                    }
                }
                Spacer(Modifier.height(16.dp))
                Row(verticalAlignment = Alignment.Bottom) {
                    Column(Modifier.weight(1f)) {
                        Text(if (sub.amount == null) "未定价" else formatAmount(sub.amount, sub.currency), color = colors.onBackground, fontSize = 28.sp, fontWeight = FontWeight.Bold)
                        Text(sub.periodLabel, color = colors.secondaryText, fontSize = 13.sp)
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        Text(sub.expiryLabel, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                        Text(
                            when {
                                sub.isLifetime -> "永久有效"
                                days != null -> formatExpiryCountdown(days)
                                else -> "日期待确认"
                            },
                            color = if (days != null && days < 0) colors.danger else if (days != null && days <= 7) colors.amber else colors.secondaryText,
                            fontSize = 13.sp,
                        )
                    }
                }
                Spacer(Modifier.height(14.dp))
                if (sub.canRenew) {
                    if (isIosParity) {
                        val largeFont = density.fontScale >= 1.5f
                        if (largeFont) {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp), horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.fillMaxWidth()) {
                                AppButton("立即续订", { showRenew = true }, Modifier.widthIn(max = IosReferenceTokens.DetailPrimaryMaxWidth).fillMaxWidth().heightIn(min = 48.dp))
                                Row(horizontalArrangement = Arrangement.spacedBy(IosReferenceTokens.DetailActionGap)) {
                                    DetailCircleAction(Icons.Rounded.Notifications, "管理提醒规则", iosPalette.accent) { showReminders = true }
                                    DetailCircleAction(Icons.Rounded.ContentCopy, "克隆订阅", iosPalette.accent) { actions.onClone(sub) }
                                }
                            }
                        } else {
                            Row(
                                Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(IosReferenceTokens.DetailActionGap),
                            ) {
                                AppButton(
                                    "立即续订",
                                    { showRenew = true },
                                    Modifier.weight(1f).widthIn(max = IosReferenceTokens.DetailPrimaryMaxWidth).heightIn(min = 48.dp),
                                )
                                DetailCircleAction(Icons.Rounded.Notifications, "管理提醒规则", iosPalette.accent) { showReminders = true }
                                DetailCircleAction(Icons.Rounded.ContentCopy, "克隆订阅", iosPalette.accent) { actions.onClone(sub) }
                            }
                        }
                    } else {
                        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            AppButton(
                                "立即续订",
                                { showRenew = true },
                                Modifier.widthIn(max = 280.dp).fillMaxWidth().heightIn(min = 48.dp),
                            )
                        }
                    }
                } else if (sub.isOnce) {
                    AppButton("修改到期日与处理方式", { onEdit(sub) }, Modifier.fillMaxWidth())
                } else if (sub.isLifetime) {
                    InfoBanner("永久订阅不设截止日、周期、到期提醒或续订；买断金额仍会计入实付。")
                } else if (sub.isUnknownMode) {
                    InfoBanner("该订阅使用了当前客户端暂不支持的模式，已只读展示。", warning = true)
                }
            }

            if (isIosParity) {
                ReferenceSection(header = "基本信息") {
                    val infoRows = buildList {
                        add("分类" to sub.category.ifBlank { "未设置" })
                        add("类型" to sub.customType.ifBlank { "未设置" })
                        add("订阅模式" to modeLabel)
                        if (sub.isRecurring) add("自动续订" to if (sub.autoRenew) "已开启" else "已关闭")
                        add("状态" to if (sub.isActive) "活跃" else "已停用")
                        add("计费周期" to sub.periodLabel)
                        add("开始日期" to (sub.startDate?.let { resolveCalendarDay(it, timezone)?.formatted ?: it.take(10) } ?: "未设置"))
                        if (sub.isRecurring) {
                            add("按农历" to if (sub.useLunar) "是" else "否")
                            add("月底对齐" to if (sub.endOfMonth) "是" else "否")
                        }
                        if (sub.isOnce) {
                            add("到期处理" to (ExpiryAction.parse(sub.expiryAction)?.label ?: "保留记录"))
                            add("保留期限" to "${sub.retentionDays ?: 7} 天")
                        }
                        if (!sub.processedAt.isNullOrBlank()) add("处理时间" to sub.processedAt!!)
                        if (!sub.purgeAt.isNullOrBlank()) add("预计清理" to sub.purgeAt!!)
                    }
                    infoRows.forEachIndexed { idx, (label, value) ->
                        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(label, color = iosPalette.secondaryLabel, fontSize = 15.sp, modifier = Modifier.weight(1f))
                            Text(value, color = iosPalette.label, fontSize = 15.sp, fontWeight = FontWeight.Medium, style = IosReferenceTokens.TabularDate)
                        }
                        if (idx < infoRows.lastIndex || sub.notes.isNotBlank()) ReferenceHairline(startInset = 16.dp)
                    }
                    if (sub.notes.isNotBlank()) {
                        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
                            Text("备注", color = iosPalette.secondaryLabel, fontSize = 12.sp)
                            Spacer(Modifier.height(4.dp))
                            Text(sub.notes, color = iosPalette.label, fontSize = 15.sp)
                        }
                    }
                }

                ReferenceSection(header = "提醒规则") {
                    if (sub.isLifetime) {
                        Text("永久订阅不创建到期提醒。", color = iosPalette.secondaryLabel, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
                    } else if (sub.reminderRules.isEmpty()) {
                        Text(sub.reminderRulesSummary ?: "暂无自定义提醒规则", color = iosPalette.secondaryLabel, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
                    } else {
                        sub.reminderRules.forEachIndexed { idx, rule ->
                            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text(reminderLabel(rule), color = iosPalette.label, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                                    if (!rule.acknowledgedAt.isNullOrBlank()) Text("已确认 ${rule.acknowledgedAt}", color = iosPalette.positive, fontSize = 12.sp)
                                    else if (rule.type == "after_expiry") Text("逾期后触发，确认可停止", color = iosPalette.warning, fontSize = 12.sp)
                                }
                                if (rule.id.isNotBlank() && rule.acknowledgedAt.isNullOrBlank() && rule.type == "after_expiry") {
                                    AppButton("确认", { actions.onAcknowledge(sub, rule.id) { _, _ -> } }, secondary = true)
                                }
                            }
                            if (idx < sub.reminderRules.lastIndex) ReferenceHairline(startInset = 16.dp)
                        }
                    }
                    if (!sub.isLifetime) {
                        ReferenceHairline(startInset = 16.dp)
                        Box(Modifier.fillMaxWidth().clickable { showReminders = true }.padding(horizontal = 16.dp, vertical = 12.dp)) {
                            Text("管理规则", color = iosPalette.accent, fontSize = 15.sp, fontWeight = FontWeight.Medium)
                        }
                    }
                }

                ReferenceSection(header = "付款记录（${payments.size}）") {
                    if (payments.isEmpty()) {
                        Text("暂无付款记录", color = iosPalette.secondaryLabel, fontSize = 14.sp, modifier = Modifier.padding(16.dp))
                    } else {
                        payments.forEachIndexed { idx, payment ->
                            Row(
                                Modifier.fillMaxWidth().clickable { paymentId = payment.id }.padding(horizontal = 16.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text((resolveCalendarDay(payment.date, timezone)?.formatted ?: payment.date.take(10)).ifBlank { "日期待确认" }, color = iosPalette.label, fontSize = 15.sp, fontWeight = FontWeight.Medium, style = IosReferenceTokens.TabularDate)
                                    val subNote = listOf(payment.note, payment.id.take(10)).filter { it.isNotBlank() }.joinToString(" · ")
                                    if (subNote.isNotBlank()) Text(subNote, color = iosPalette.secondaryLabel, fontSize = 12.sp)
                                }
                                Text(formatAmount(payment.amount, payment.currency), color = iosPalette.label, fontSize = 15.sp, style = IosReferenceTokens.TabularAmount)
                            }
                            if (idx < payments.lastIndex) ReferenceHairline(startInset = 16.dp)
                        }
                    }
                }
            } else {
                if (sub.notes.isNotBlank()) SectionCard(title = "备注") {
                    Text(sub.notes, color = colors.onBackground, fontSize = 14.sp)
                }

                SectionCard(title = "基本信息") {
                    InfoLine("类型 / 分类", listOf(sub.customType, sub.category).filter { it.isNotBlank() }.joinToString(" · ").ifBlank { "未设置" })
                    InfoLine("订阅模式", modeLabel)
                    InfoLine("计费周期", sub.periodLabel)
                    InfoLine("开始日期", sub.startDate?.let { resolveCalendarDay(it, timezone)?.formatted ?: it.take(10) } ?: "未设置")
                    InfoLine("到期日期", sub.expiryLabel)
                    if (sub.isRecurring) {
                        InfoLine("自动续订", if (sub.autoRenew) "开启" else "关闭")
                        InfoLine("按农历", if (sub.useLunar) "是" else "否")
                        InfoLine("月底对齐", if (sub.endOfMonth) "是" else "否")
                    }
                    if (sub.isOnce) {
                        InfoLine("到期处理", ExpiryAction.parse(sub.expiryAction)?.label ?: "保留记录")
                        InfoLine("保留期限", "${sub.retentionDays ?: 7} 天")
                    }
                    InfoLine("版本 revision", sub.revision.toString())
                    if (!sub.processedAt.isNullOrBlank()) InfoLine("处理时间", sub.processedAt!!)
                    if (!sub.purgeAt.isNullOrBlank()) InfoLine("预计清理", sub.purgeAt!!)
                    InfoLine("订阅 ID", sub.id)
                }

                SectionCard(title = "提醒规则") {
                    if (sub.isLifetime) {
                        Text("永久订阅不创建到期提醒。", color = colors.secondaryText, fontSize = 13.sp)
                    } else if (sub.reminderRules.isEmpty()) {
                        Text(sub.reminderRulesSummary ?: "未单独设置规则，将使用服务端/旧版摘要或默认安排。", color = colors.secondaryText, fontSize = 13.sp)
                    } else {
                        sub.reminderRules.forEach { rule ->
                            Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text(reminderLabel(rule), color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                    if (!rule.acknowledgedAt.isNullOrBlank()) Text("已确认 ${rule.acknowledgedAt}", color = colors.online, fontSize = 11.sp)
                                    else if (rule.type == "after_expiry") Text("逾期后触发，确认可停止（按 repeatUntil）", color = colors.amber, fontSize = 11.sp)
                                }
                                if (rule.id.isNotBlank() && rule.acknowledgedAt.isNullOrBlank() && rule.type == "after_expiry") {
                                    AppButton("确认", { actions.onAcknowledge(sub, rule.id) { _, _ -> } }, secondary = true)
                                }
                            }
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    if (!sub.isLifetime) AppButton("编辑提醒规则", { showReminders = true }, Modifier.fillMaxWidth(), secondary = true)
                }

                SectionCard(title = "付款历史（${payments.size}）") {
                    if (payments.isEmpty()) {
                        Text("暂无付款记录。", color = colors.secondaryText, fontSize = 13.sp)
                    } else {
                        payments.forEach { payment ->
                            Row(
                                Modifier.fillMaxWidth().clickable { paymentId = payment.id }.padding(vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text((resolveCalendarDay(payment.date, timezone)?.formatted ?: payment.date.take(10)).ifBlank { "日期待确认" }, color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                                    Text(listOf(payment.note, payment.id.take(10)).filter { it.isNotBlank() }.joinToString(" · "), color = colors.secondaryText, fontSize = 11.sp)
                                }
                                Text(formatAmount(payment.amount, payment.currency), color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                        Spacer(Modifier.height(6.dp))
                        val total = payments.filter { it.currency.equals(sub.currency, true) }.sumOf { it.amount }
                        InfoLine("同币种历史合计", formatAmount(total, sub.currency))
                    }
                }
            }

            SectionCard(title = "图标") {
                val resolved = dev.sqdevs.substracker.domain.logic.resolveSubscriptionIcon(listOf(sub.name, sub.customType, sub.category), sub.iconState?.icon)
                InfoLine("当前来源", sub.iconState?.icon?.let { when (it.mode) { "symbol" -> "手动图标"; "character" -> "自定义字符"; else -> if (it.color != null) "仅改颜色" else "自动匹配" } } ?: "自动匹配")
                InfoLine("颜色", resolved.color)
                if (!serverConflict?.let { "已与远端冲突，需选择采用远端或重新提交" }.isNullOrBlank()) {
                    InfoBanner(serverConflict?.let { "图标与远端冲突（远端 revision ${it.revision}），请在弹窗中处理" } ?: "", warning = true)
                }
                Spacer(Modifier.height(8.dp))
                AppButton("更换图标", { showIcon = true }, Modifier.fillMaxWidth(), secondary = true)
            }
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun showRenewSub(sub: Subscription, show: Boolean): Subscription? = if (show) sub else null

@Composable
private fun DetailCircleAction(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    tint: Color,
    onClick: () -> Unit,
) {
    val palette = IosReferenceTokens.palette(AppTheme.isDark)
    Box(
        Modifier.size(48.dp).clip(CircleShape)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Box(
            Modifier.size(IosReferenceTokens.DetailActionSize)
                .clip(CircleShape)
                .background(palette.fillTertiary),
            contentAlignment = Alignment.Center,
        ) {
            Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(20.dp))
        }
    }
}

@Composable
private fun InfoLine(label: String, value: String) {
    val colors = AppTheme.colors
    Row(Modifier.fillMaxWidth().padding(vertical = 5.dp)) {
        Text(label, color = colors.secondaryText, fontSize = 13.sp, modifier = Modifier.width(110.dp))
        Text(value, color = colors.onBackground, fontSize = 13.sp, modifier = Modifier.weight(1f))
    }
}
