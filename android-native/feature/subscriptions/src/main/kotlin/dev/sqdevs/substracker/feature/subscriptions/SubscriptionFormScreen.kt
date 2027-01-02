package dev.sqdevs.substracker.feature.subscriptions

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Calculate
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.components.SwitchRow
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.glass.smoothstep
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.ExprParser
import dev.sqdevs.substracker.domain.logic.ExprResult
import dev.sqdevs.substracker.domain.logic.DeleteConfirmReason
import dev.sqdevs.substracker.domain.logic.LunarCalendar
import dev.sqdevs.substracker.domain.logic.evaluateOnceDeleteConfirmation
import dev.sqdevs.substracker.domain.logic.SubscriptionMode
import dev.sqdevs.substracker.domain.logic.currencySymbol
import dev.sqdevs.substracker.domain.logic.formatAmount
import dev.sqdevs.substracker.domain.logic.resolveCalendarDay
import dev.sqdevs.substracker.domain.logic.resolveSubscriptionIcon
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.UUID

private data class ModeDraft(
    val expiryDate: String,
    val periodValue: String,
    val periodUnit: String,
    val endOfMonth: Boolean,
    val autoRenew: Boolean,
    val useLunar: Boolean,
    val expiryAction: String,
    val retentionDays: Int,
)

private val CURRENCIES = listOf("CNY", "USD", "HKD", "TWD", "JPY", "EUR", "GBP", "KRW", "TRY")

@Composable
fun SubscriptionFormScreen(
    editingId: String?,
    existing: Subscription?,
    cloneSource: Subscription?,
    categories: List<String>,
    timezone: String,
    capability: SubscriptionModesCapability?,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onSaved: (Subscription, String?) -> Unit,
    onCreate: (JsonObject, SubscriptionIconPreference?, (Boolean, Subscription?, String?) -> Unit) -> Unit,
    onUpdate: (String, JsonObject?, SubscriptionIconPreference?, Boolean, (Boolean, Subscription?, String?) -> Unit) -> Unit,
    onCreateCategory: (String, (Boolean, String?) -> Unit) -> Unit,
    serverId: String = "",
) {
    val colors = AppTheme.colors
    val focusManager = LocalFocusManager.current
    val initial = cloneSource ?: existing
    val isEditing = editingId != null && cloneSource == null
    val isClone = cloneSource != null
    if (isEditing && existing == null) {
        ScreenScaffold("编辑订阅", null, 0f, largeTitle = false, glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
            onBack = onBack) { padding ->
            Column(Modifier.padding(padding)) { InfoBanner("订阅不存在或仍在加载，请返回列表重试。", warning = true) }
        }
        return
    }

    val supportsOnce = capability?.supportsOnce ?: false
    val supportsLifetime = capability?.supportsLifetime ?: false
    val allowedModes = buildList {
        add("cycle"); add("reset"); if (supportsOnce) add("once"); if (supportsLifetime) add("lifetime")
        if (initial != null && initial.subscriptionMode !in this) add(initial.subscriptionMode)
    }
    var name by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.name ?: "") }
    var iconChoice by remember(serverId, initial?.id) { mutableStateOf(initial?.iconState?.icon) }
    var iconDirty by rememberSaveable(initial?.id) { mutableStateOf(false) }
    var businessDirty by rememberSaveable(initial?.id) { mutableStateOf(false) }
    var mode by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.subscriptionMode ?: "cycle") }
    var customType by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.customType ?: "") }
    var category by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.category ?: "") }
    var startDate by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.startDate?.let { resolveCalendarDay(it, timezone)?.formatted ?: it.take(10) } ?: "") }
    var expiryDate by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.expiryDay?.takeIf { it.isNotBlank() } ?: initial?.expiryDate?.let { resolveCalendarDay(it, timezone)?.formatted ?: it.take(10) } ?: "") }
    var periodValueText by rememberSaveable(serverId, initial?.id) { mutableStateOf((initial?.periodValue ?: 1).toString()) }
    var periodUnit by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.periodUnit ?: "month") }
    var endOfMonth by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.endOfMonth ?: false) }
    var autoRenew by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.autoRenew ?: true) }
    var useLunar by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.useLunar ?: false) }
    var expiryAction by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.expiryAction ?: "keep") }
    var retentionDays by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.retentionDays ?: 7) }
    var amountText by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.amount?.let { if (it % 1.0 == 0.0) it.toLong().toString() else "%.2f".format(it) } ?: "") }
    var currency by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.currency?.uppercase() ?: "CNY") }
    var isActive by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.isActive ?: true) }
    var notes by rememberSaveable(serverId, initial?.id) { mutableStateOf(initial?.notes ?: "") }
    var rulesDirty by rememberSaveable(serverId, initial?.id) { mutableStateOf(false) }
    var rules by remember(serverId, initial?.id) {
        mutableStateOf(initial?.reminderRules?.map { if (isClone) it.copy(id = "", acknowledgedAt = null, createdAt = null) else it } ?: emptyList())
    }
    var modeDrafts by remember(initial?.id) { mutableStateOf(emptyMap<String, ModeDraft>()) }
    var showIconPicker by remember { mutableStateOf(false) }
    var showReminders by remember { mutableStateOf(false) }
    var showCalc by remember { mutableStateOf(false) }
    var showStartPicker by remember { mutableStateOf(false) }
    var showExpiryPicker by remember { mutableStateOf(false) }
    var showCategoryAdd by remember { mutableStateOf(false) }
    var showDiscard by remember { mutableStateOf(false) }
    var showDeleteConfirm by remember { mutableStateOf(false) }
    var deleteConfirmReason by remember { mutableStateOf<DeleteConfirmReason?>(null) }
    var deleteConfirmed by rememberSaveable(serverId, initial?.id) { mutableStateOf(false) }
    var submitError by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }

    fun captureDraft() = ModeDraft(expiryDate, periodValueText, periodUnit, endOfMonth, autoRenew, useLunar, expiryAction, retentionDays)
    fun restoreDraft(target: String) {
        val draft = modeDrafts[target]
        if (draft != null) {
            expiryDate = draft.expiryDate; periodValueText = draft.periodValue; periodUnit = draft.periodUnit
            endOfMonth = draft.endOfMonth; autoRenew = draft.autoRenew; useLunar = draft.useLunar
            expiryAction = draft.expiryAction; retentionDays = draft.retentionDays
        } else {
            expiryDate = ""
            periodValueText = "1"; periodUnit = "month"; endOfMonth = false; autoRenew = target != "once" && target != "lifetime"; useLunar = false
            expiryAction = "keep"; retentionDays = 7
        }
    }
    fun selectMode(target: String) {
        if (target == mode || target !in allowedModes) return
        modeDrafts = modeDrafts + (mode to captureDraft())
        mode = target
        restoreDraft(target)
        deleteConfirmed = false
        deleteConfirmReason = null
        businessDirty = true
        submitError = null
    }

    val dirty = businessDirty || iconDirty
    val scroll = rememberScrollState()
    val density = LocalDensity.current
    val collapsePx = with(density) { 56.dp.toPx() }
    val collapse = remember(scroll.value) { smoothstep(0f, 1f, if (collapsePx > 0) (scroll.value / collapsePx).coerceIn(0f, 1f) else 1f) }

    fun validate(): String? {
        if (name.isBlank()) return "请填写订阅名称"
        if (mode !in allowedModes) return "当前服务端不支持该订阅模式"
        if (mode == "lifetime" && !supportsLifetime) return "服务端未声明支持永久模式，请升级后端或切换模式"
        if (mode == "once" && !supportsOnce) return "服务端未声明支持一次性模式，请升级后端或切换模式"
        if (mode != "lifetime") {
            if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(expiryDate.trim())) return "到期日期格式应为 YYYY-MM-DD"
            if (runCatching { LocalDate.parse(expiryDate.trim()) }.isFailure) return "到期日期无效"
        }
        if (startDate.isNotBlank()) {
            val start = runCatching { LocalDate.parse(startDate.trim()) }.getOrNull() ?: return "开始日期无效"
            if (mode != "lifetime" && start.isAfter(LocalDate.parse(expiryDate.trim()))) return "开始日期不能晚于截止日期"
        }
        if (mode == "cycle" || mode == "reset") {
            val pv = periodValueText.toIntOrNull() ?: return "周期数值需为整数"
            if (pv !in 1..1000) return "周期数值需在 1–1000 之间"
        }
        if (amountText.isNotBlank()) {
            when (val ex = ExprParser.evaluate(amountText)) {
                is ExprResult.Success -> if (ex.value < 0) return "金额不能为负数"
                is ExprResult.Failure -> return ex.error
            }
        }
        if (mode == "once" && (expiryAction == "delete" || expiryAction == "archive") && capability?.automationReady != true) {
            return "服务端未开启自动清理能力，只能选择保留记录"
        }
        return null
    }

    fun buildPayload(deleteConfirmedNow: Boolean = false): JsonObject {
        val nonRecurring = mode == "once" || mode == "lifetime" || mode == "unknown"
        val amount = if (amountText.isBlank()) null else (ExprParser.evaluate(amountText) as? ExprResult.Success)?.value
        val pv = periodValueText.toIntOrNull() ?: 1
        return buildJsonObject {
            put("name", name.trim())
            put("subscriptionMode", mode)
            put("customType", customType.trim())
            put("category", category.trim())
            if (startDate.isBlank()) put("startDate", JsonNull) else put("startDate", startDate.trim())
            if (mode == "lifetime") put("expiryDate", JsonNull) else put("expiryDate", expiryDate.trim())
            if (mode == "once") put("expiryDay", expiryDate.trim())
            if (nonRecurring) { put("periodValue", JsonNull); put("periodUnit", JsonNull) } else { put("periodValue", pv); put("periodUnit", periodUnit) }
            put("endOfMonth", if (nonRecurring) false else endOfMonth)
            put("notes", notes.trim())
            if (amount == null) put("amount", JsonNull) else put("amount", amount)
            put("currency", currency)
            put("isActive", isActive)
            put("autoRenew", if (nonRecurring) false else autoRenew)
            put("useLunar", if (nonRecurring) false else useLunar)
            if (mode == "once") put("expiryAction", expiryAction) else put("expiryAction", JsonNull)
            if (mode == "once" && expiryAction == "delete") put("retentionDays", 7) else put("retentionDays", JsonNull)
            // deleteConfirmed is only sent true after the user accepts the current risk dialog.
            if (mode == "once" && expiryAction == "delete" && deleteConfirmedNow) put("deleteConfirmed", true)
            // Only send reminderRules on create/clone or when user explicitly edited rules; ordinary edits never wipe them.
            if (!isEditing || rulesDirty || mode == "lifetime") {
                put("reminderRules", buildJsonArray {
                    if (mode != "lifetime") rules.forEach { rule ->
                        add(buildJsonObject {
                            if (rule.id.isNotBlank()) put("id", rule.id)
                            put("type", rule.type); put("value", rule.value); put("unit", rule.unit)
                            if (rule.matchMode != null) put("matchMode", rule.matchMode)
                            if (rule.repeatInWindow != null) put("repeatInWindow", rule.repeatInWindow)
                            if (rule.repeatInterval != null) put("repeatInterval", rule.repeatInterval)
                            if (!rule.createdAt.isNullOrBlank()) put("createdAt", rule.createdAt)
                            if (!rule.acknowledgedAt.isNullOrBlank()) put("acknowledgedAt", rule.acknowledgedAt)
                            put("repeatUntil", rule.repeatUntil); put("isEnabled", rule.isEnabled)
                        })
                    }
                })
            }
            if (isEditing && existing != null) {
                put("expectedRevision", existing.revision)
                put("mutationId", UUID.randomUUID().toString())
            } else {
                put("mutationId", UUID.randomUUID().toString())
            }
        }
    }

    fun performSubmit(confirmed: Boolean) {
        if (saving) return
        saving = true
        submitError = null
        val payload = buildPayload(confirmed)
        if (isEditing && editingId != null) {
            if (!businessDirty && !iconDirty) { saving = false; onBack(); return }
            val body: JsonObject? = if (businessDirty) payload else null
            onUpdate(editingId, body, if (iconDirty) iconChoice else null, iconDirty) { ok, sub, warning ->
                saving = false
                if (ok && sub != null) onSaved(sub, warning) else submitError = warning ?: "保存失败，请检查网络后重试"
            }
        } else {
            onCreate(payload, iconChoice, if (isClone) { _, s, w -> if (s != null) onSaved(s, w) else { saving = false; submitError = w ?: "创建失败" } } else { _, s, w -> onSaved2(s, w, onSaved) { saving = false; submitError = w ?: "创建失败" } })
        }
    }

    fun submit() {
        // Dismiss the IME before validation/risk dialogs so the dialog is centered and never
        // panned off-screen on short screens.
        focusManager.clearFocus()
        val err = validate()
        if (err != null) { submitError = err; return }
        if (saving) return
        val confirmation = evaluateOnceDeleteConfirmation(
            isEdit = isEditing,
            existing = existing,
            subscriptionMode = mode,
            expiryAction = if (mode == "once") expiryAction else null,
            expiryDate = expiryDate,
            isActive = isActive,
            timezone = timezone,
        )
        if (confirmation.required && !deleteConfirmed) {
            deleteConfirmReason = confirmation.reason
            showDeleteConfirm = true
            return
        }
        performSubmit(deleteConfirmed)
    }

    fun backRequested() { if (dirty) showDiscard = true else onBack() }

    ScreenScaffold(
        title = if (isEditing) "编辑订阅" else if (isClone) "复制订阅" else "新建订阅",
        subtitle = null, collapse = collapse, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
        showDock = false, navPrefs = chrome.prefs,
        onBack = { backRequested() },
        actions = listOf(TopBarAction(Icons.Rounded.Check, "保存订阅", { submit() }, enabled = !saving, accent = true)),
        modals = {
            if (showIconPicker) {
                val preview = (initial ?: Subscription(name = name, customType = customType, category = category)).copy(
                    name = name, customType = customType, category = category,
                    iconState = iconChoice?.let { SubscriptionIconState(0, it) } ?: initial?.iconState,
                )
                IconPickerSheet(preview, onDismiss = { showIconPicker = false }, onApply = { pref ->
                    iconChoice = pref; iconDirty = true; showIconPicker = false
                })
            }
            if (showReminders) {
                val pillSub = (initial ?: Subscription(name = name)).copy(reminderRules = rules)
                ReminderRulesEditorSheet(pillSub, onDismiss = { showReminders = false }, onSave = { newRules ->
                    rules = newRules; rulesDirty = true; businessDirty = true; showReminders = false
                }, onApplyPreset = {
                    // System preset matches Web/iOS: 7d / 3d / 1d exact + on_expiry 0d exact.
                    rules = listOf(
                        ReminderRule(id = "", type = "before_expiry", value = 7, unit = "days", matchMode = "exact", repeatUntil = "renewed"),
                        ReminderRule(id = "", type = "before_expiry", value = 3, unit = "days", matchMode = "exact", repeatUntil = "renewed"),
                        ReminderRule(id = "", type = "before_expiry", value = 1, unit = "days", matchMode = "exact", repeatUntil = "renewed"),
                        ReminderRule(id = "", type = "on_expiry", value = 0, unit = "days", matchMode = "exact", repeatInWindow = "once", repeatUntil = "renewed"),
                    )
                    rulesDirty = true; businessDirty = true; showReminders = false
                })
            }
            if (showCalc) {
                AmountCalculatorDialog(initial = amountText, onDismiss = { showCalc = false }, onUse = { value ->
                    amountText = value; businessDirty = true; showCalc = false
                })
            }
            if (showStartPicker) DatePickerDialog("开始日期（可空）", startDate, timezone, { showStartPicker = false }, { picked ->
                startDate = picked?.toString() ?: ""; businessDirty = true; showStartPicker = false
            }, allowEmpty = true)
            if (showExpiryPicker) DatePickerDialog("到期日期", expiryDate, timezone, { showExpiryPicker = false }, { picked ->
                if (picked != null) { expiryDate = picked.toString(); businessDirty = true; deleteConfirmed = false; deleteConfirmReason = null }
                showExpiryPicker = false
            })
            if (showCategoryAdd) {
                var draft by remember { mutableStateOf("") }
                var catError by remember { mutableStateOf<String?>(null) }
                AppDialog(show = true, title = "新增分类", confirmText = "添加", onConfirm = {
                    val c = draft.trim()
                    if (c.isEmpty()) { catError = "分类名不能为空"; return@AppDialog }
                    onCreateCategory(c) { ok, msg -> if (ok) { category = c; businessDirty = true; showCategoryAdd = false } else catError = msg ?: "添加失败" }
                }, onDismiss = { showCategoryAdd = false }) {
                    AppTextField(draft, { draft = it; catError = null }, "分类名称", Modifier.fillMaxWidth())
                    if (catError != null) { Spacer(Modifier.height(6.dp)); Text(catError!!, color = colors.danger, fontSize = 12.sp) }
                }
            }
            if (showDeleteConfirm) {
                val alreadyExpired = expiryDate.trim().isNotBlank() &&
                    runCatching { LocalDate.parse(expiryDate.trim()).isBefore(LocalDate.now(ZoneId.of(timezone))) }.getOrDefault(false)
                AppDialog(
                    show = true, title = "到期后移入回收站？",
                    summary = (deleteConfirmReason?.label?.let { "原因：$it。\n" } ?: "") +
                        "到期次日将按实例时区（$timezone）移入回收站，保留 $retentionDays 天；历史实付保留，期间可恢复。" +
                        if (alreadyExpired) "当前到期日已过期，确认后服务端将按自动删除策略处理。" else "",
                    confirmText = "确认自动删除", dismissText = "取消", destructive = true,
                    onConfirm = {
                        showDeleteConfirm = false
                        deleteConfirmed = true
                        performSubmit(true)
                    },
                    onDismiss = { showDeleteConfirm = false; deleteConfirmReason = null },
                )
            }
            if (showDiscard) {
                AppDialog(
                    show = true, title = "还有未保存的更改", summary = "离开后当前表单内容将丢失。",
                    confirmText = "放弃更改", dismissText = "继续编辑", destructive = true,
                    onConfirm = { showDiscard = false; onBack() }, onDismiss = { showDiscard = false },
                )
            }
        },
    ) { padding ->
        Column(
            Modifier.fillMaxWidth().verticalScroll(scroll).padding(horizontal = 16.dp)
                .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            if (isClone) InfoBanner("复制会清除订阅 ID、付款历史、确认记录与排程；图标仅复制所选偏好，保存后建立新的订阅。")
            if (!submitError.isNullOrBlank()) InfoBanner(submitError!!, warning = true)

            SectionCard(title = "名称与图标") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    val preview = (initial ?: Subscription(name = name, customType = customType, category = category)).copy(
                        name = name, customType = customType, category = category,
                        iconState = iconChoice?.let { SubscriptionIconState(0, it) } ?: initial?.iconState,
                    )
                    Box(Modifier.clip(RoundedCornerShape(16.dp)).clickable { showIconPicker = true }) {
                        SubscriptionIconBadge(preview, 56.dp, pending = iconDirty)
                    }
                    Spacer(Modifier.width(12.dp))
                    AppTextField(name, { name = it; businessDirty = true; submitError = null }, "订阅名称", Modifier.weight(1f))
                }
                Spacer(Modifier.height(8.dp))
                Text("点击左侧图标可更换；仅修改图标时不会提交业务字段。", color = colors.tertiaryText, fontSize = 12.sp)
            }

            SectionCard(title = "订阅模式") {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SubscriptionMode.entries.filter { it != SubscriptionMode.UNKNOWN }.forEach { m ->
                        val allowed = m.wireValue in allowedModes
                        val selected = mode == m.wireValue
                        Text(
                            m.label, color = if (!allowed) colors.tertiaryText else if (selected) Color.White else colors.onBackground,
                            fontSize = 13.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                            modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2)
                                .clickable(enabled = allowed) { selectMode(m.wireValue) }.padding(horizontal = 13.dp, vertical = 8.dp),
                        )
                    }
                }
                Spacer(Modifier.height(8.dp))
                when (mode) {
                    "once" -> InfoBanner("一次性订阅必须有公历截止日，无续订与周期折算。到期当日有效；次日按实例时区由服务端处理，客户端不会自行删除。")
                    "lifetime" -> InfoBanner("永久订阅无截止日、周期、到期提醒与续订；买断金额计入实付，但不计入周期折算与临期。")
                    "reset" -> InfoBanner("到期重置保留旧版重置基准，截止日与预览按服务端约定计算。")
                    else -> InfoBanner("循环订阅按周期接续，可配置自动续订、月底对齐与农历。")
                }
                if (capability == null) {
                    Spacer(Modifier.height(8.dp))
                    Text("服务端未声明 subscriptionModes 能力：仅可创建 cycle / reset，一次性与永久入口已禁用。", color = colors.amber, fontSize = 12.sp)
                }
            }

            SectionCard(title = "日期与周期") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    AppTextField(startDate, { startDate = it; businessDirty = true }, "开始日期（可选）", Modifier.weight(1f))
                    Spacer(Modifier.width(8.dp))
                    GlassAction(Icons.Rounded.CalendarMonth, "选择开始日期", { showStartPicker = true }, size = 44.dp, tint = colors.accent)
                }
                if (mode != "lifetime") {
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        AppTextField(expiryDate, { expiryDate = it; businessDirty = true; deleteConfirmed = false; deleteConfirmReason = null }, "到期日期（YYYY-MM-DD）", Modifier.weight(1f))
                        Spacer(Modifier.width(8.dp))
                        GlassAction(Icons.Rounded.CalendarMonth, "选择到期日期", { showExpiryPicker = true }, size = 44.dp, tint = colors.accent)
                    }
                }
                if (mode == "cycle" || mode == "reset") {
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        AppTextField(periodValueText, { periodValueText = it.filter { c -> c.isDigit() }.take(4); businessDirty = true }, "周期数值（1–1000）", Modifier.weight(1f))
                        Spacer(Modifier.width(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf("day" to "天", "month" to "月", "year" to "年").forEach { (u, label) ->
                                FormChip(label, periodUnit == u) { periodUnit = u; businessDirty = true }
                            }
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    SwitchRow("月底对齐", "到期日落在月末时按当月最后一天对齐", endOfMonth && !useLunar, {
                        endOfMonth = it; if (it) useLunar = false; businessDirty = true
                    }, enabled = !useLunar)
                    SwitchRow("按农历", "使用农历周期计算；与月底对齐互斥", useLunar, {
                        useLunar = it; if (it) endOfMonth = false; businessDirty = true
                    })
                    SwitchRow("自动续订", "到期后按周期自动推进", autoRenew, { autoRenew = it; businessDirty = true })
                }
                if (mode == "once") {
                    Spacer(Modifier.height(10.dp))
                    Text("到期处理后动作", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        val automation = capability?.automationReady == true
                        listOf("keep" to "保留记录", "archive" to "自动归档", "delete" to "自动删除（7 天回收站）").forEach { (action, label) ->
                            FormChip(label, expiryAction == action, enabled = action == "keep" || automation) {
                                expiryAction = action; businessDirty = true; deleteConfirmed = false; deleteConfirmReason = null
                            }
                        }
                    }
                    if (expiryAction == "delete" || expiryAction == "archive") {
                        Spacer(Modifier.height(8.dp))
                        val zone = runCatching { ZoneId.of(timezone) }.getOrDefault(ZoneId.of("Asia/Shanghai"))
                        InfoBanner("处理时区：$timezone · 到期次日 00:00 后处理；自动删除会进入回收站，保留 $retentionDays 天（以服务端 purgeAt 为准）；期间可恢复，不会补发或重扣。", warning = true)
                    }
                    if (capability?.automationReady != true) {
                        Spacer(Modifier.height(6.dp))
                        Text("服务端 automationReady=false：自动归档/删除不可用，只能保留记录。", color = colors.amber, fontSize = 12.sp)
                    }
                }
            }

            SectionCard(title = "金额与分类") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    AppTextField(amountText, { amountText = it; businessDirty = true; submitError = null }, "金额（空=未定价；支持算式）", Modifier.weight(1f),
                        trailing = {
                            Icon(Icons.Rounded.Calculate, "打开计算器", tint = colors.accent,
                                modifier = Modifier.clickable { showCalc = true }.padding(8.dp).size(21.dp))
                        })
                }
                Spacer(Modifier.height(8.dp))
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    CURRENCIES.forEach { c ->
                        FormChip("${currencySymbol(c)} $c", currency == c) { currency = c; businessDirty = true }
                    }
                }
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("当前金额预览：", color = colors.secondaryText, fontSize = 12.sp)
                    val text = if (amountText.isBlank()) "未定价" else when (val ex = ExprParser.evaluate(amountText)) {
                        is ExprResult.Success -> formatAmount(ex.value, currency)
                        is ExprResult.Failure -> "算式无效"
                    }
                    Text(text, color = colors.onBackground, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    Spacer(Modifier.weight(1f))
                    if (amountText.isNotBlank()) Text("设为未定价", color = colors.accent, fontSize = 12.sp,
                        modifier = Modifier.clickable { amountText = ""; businessDirty = true }.padding(6.dp))
                }
                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    AppTextField(category, { category = it; businessDirty = true }, "分类", Modifier.weight(1f))
                    Spacer(Modifier.width(8.dp))
                    AppButton("新增分类", { showCategoryAdd = true }, secondary = true)
                }
                val allCategories = (categories + listOf("")).filter { it.isNotBlank() }.distinct()
                if (allCategories.isNotEmpty()) {
                    Spacer(Modifier.height(6.dp))
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        allCategories.forEach { c -> FormChip(c, category == c) { category = c; businessDirty = true } }
                    }
                }
                Spacer(Modifier.height(10.dp))
                AppTextField(customType, { customType = it; businessDirty = true }, "类型（自定义标签，可选）", Modifier.fillMaxWidth())
            }

            if (mode != "lifetime") {
                SectionCard(title = "提醒规则") {
                    Text(if (rules.isEmpty()) "未设置单独规则（将使用服务端摘要或默认安排）。" else "已设置 ${rules.size} 条规则。", color = colors.secondaryText, fontSize = 13.sp)
                    Spacer(Modifier.height(8.dp))
                    AppButton("编辑提醒规则", { showReminders = true }, Modifier.fillMaxWidth(), secondary = true)
                }
            }

            SectionCard(title = "状态与备注") {
                SwitchRow("启用订阅", "停用后不计入活跃、临期与本地提醒", isActive, { isActive = it; businessDirty = true; deleteConfirmed = false; deleteConfirmReason = null })
                Spacer(Modifier.height(6.dp))
                AppTextField(notes, { notes = it; businessDirty = true }, "备注（可选）", Modifier.fillMaxWidth(), singleLine = false, minLines = 2, maxLines = 5)
            }

            androidx.compose.foundation.layout.Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                AppButton(
                    if (saving) "正在保存…" else if (isEditing) "保存修改" else if (isClone) "创建副本" else "创建订阅",
                    { submit() },
                    Modifier.widthIn(max = 280.dp).fillMaxWidth(),
                    enabled = !saving,
                )
            }
            Text("ID 由服务端生成；新建后单独保存显式图标。请勿重复点击保存。", color = colors.tertiaryText, fontSize = 11.sp)
            Spacer(Modifier.height(20.dp))
        }
    }
}

private fun onSaved2(sub: Subscription?, warning: String?, onSaved: (Subscription, String?) -> Unit, onFailure: () -> Unit) {
    if (sub != null) onSaved(sub, warning) else onFailure()
}

@Composable
private fun FormChip(label: String, selected: Boolean, enabled: Boolean = true, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(
        label, color = if (!enabled) colors.tertiaryText else if (selected) Color.White else colors.onBackground,
        fontSize = 12.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2)
            .clickable(enabled = enabled, onClick = onClick).padding(horizontal = 10.dp, vertical = 7.dp),
    )
}

@Composable
private fun AmountCalculatorDialog(initial: String, onDismiss: () -> Unit, onUse: (String) -> Unit) {
    val colors = AppTheme.colors
    var expr by remember { mutableStateOf(initial) }
    val result = if (expr.isBlank()) null else ExprParser.evaluate(expr)
    AppDialog(
        show = true, title = "金额计算器", summary = "支持 + - × ÷、括号、小数与全角符号；精确十进制，不使用 eval。",
        confirmText = "使用结果", dismissText = "取消",
        onConfirm = {
            val r = result
            if (r is ExprResult.Success) onUse(r.formatted)
        },
        onDismiss = onDismiss,
    ) {
        Column(Modifier.fillMaxWidth().heightIn(max = 360.dp).verticalScroll(rememberScrollState())) {
            Text(expr.ifBlank { "0" }, color = colors.onBackground, fontSize = 24.sp, fontWeight = FontWeight.Bold,
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp))
            when (result) {
                is ExprResult.Success -> Text("= ${result.formatted}", color = colors.accent, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
                is ExprResult.Failure -> Text(result.error, color = colors.danger, fontSize = 13.sp)
                null -> Text("请输入金额或算式", color = colors.secondaryText, fontSize = 13.sp)
            }
            Spacer(Modifier.height(8.dp))
            val rows = listOf(
                listOf("(", ")", "⌫", "C"),
                listOf("7", "8", "9", "÷"),
                listOf("4", "5", "6", "×"),
                listOf("1", "2", "3", "−"),
                listOf("0", ".", "+", ""),
            )
            rows.forEach { row ->
                Row(Modifier.fillMaxWidth().padding(vertical = 3.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    row.forEach { key ->
                        if (key.isEmpty()) {
                            Spacer(Modifier.weight(1f))
                        } else {
                            Box(
                                Modifier.weight(1f).heightIn(min = 48.dp).clip(RoundedCornerShape(12.dp))
                                    .background(if (key in listOf("⌫", "C")) colors.fill2 else colors.cardSurface)
                                    .clickable {
                                        expr = when (key) {
                                            "C" -> ""
                                            "⌫" -> expr.dropLast(1)
                                            else -> expr + key
                                        }
                                    },
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    key, color = if (key in listOf("⌫", "C")) colors.danger else colors.onBackground,
                                    fontSize = 18.sp, fontWeight = FontWeight.SemiBold,
                                )
                            }
                        }
                    }
                }
            }
            Spacer(Modifier.height(6.dp))
            Text("取消保留父表单原金额；只有点击「使用结果」才会把计算结果写回。", color = colors.tertiaryText, fontSize = 11.sp)
        }
    }
}

@Composable
fun DatePickerDialog(
    title: String,
    initial: String,
    timezone: String,
    onDismiss: () -> Unit,
    onPick: (LocalDate?) -> Unit,
    allowEmpty: Boolean = false,
) {
    val colors = AppTheme.colors
    val parsed = remember(initial) { runCatching { LocalDate.parse(initial.trim()) }.getOrNull() }
    val today = remember(timezone) { runCatching { LocalDate.now(ZoneId.of(timezone)) }.getOrDefault(LocalDate.now()) }
    var lunarMode by rememberSaveable { mutableStateOf(false) }
    var year by rememberSaveable { mutableStateOf((parsed?.year ?: today.year).toString()) }
    var month by rememberSaveable { mutableStateOf((parsed?.monthValue ?: today.monthValue).toString()) }
    var day by rememberSaveable { mutableStateOf((parsed?.dayOfMonth ?: today.dayOfMonth).toString()) }
    var viewYear by rememberSaveable { mutableIntStateOf(parsed?.year ?: today.year) }
    var viewMonth by rememberSaveable { mutableIntStateOf(parsed?.monthValue ?: today.monthValue) }
    var lunarYear by rememberSaveable { mutableStateOf((parsed?.year ?: today.year).toString()) }
    var lunarMonth by rememberSaveable { mutableStateOf("1") }
    var lunarDay by rememberSaveable { mutableStateOf("1") }
    var lunarLeap by rememberSaveable { mutableStateOf(false) }
    val solarCandidate = if (!lunarMode) runCatching { LocalDate.of(year.toInt(), month.toInt(), day.toInt()) }.getOrNull() else runCatching {
        val ly = lunarYear.toInt(); val lm = lunarMonth.toInt(); val ld = lunarDay.toInt()
        LunarCalendar.lunarToSolar(ly, lm, ld, lunarLeap)?.let { LocalDate.of(it.year, it.month, it.day) }
    }.getOrNull()
    val lunarText = solarCandidate?.let { d -> LunarCalendar.solarToLunar(d.year, d.monthValue, d.dayOfMonth)?.fullText }
    fun syncLunarFromSolar(d: LocalDate) {
        val l = LunarCalendar.solarToLunar(d.year, d.monthValue, d.dayOfMonth) ?: return
        lunarYear = l.year.toString(); lunarMonth = l.month.toString(); lunarDay = l.day.toString(); lunarLeap = l.isLeap
    }
    AppDialog(
        show = true, title = title, summary = "实例时区：$timezone；公历与农历可视化选择并联动，越界日期会被拒绝，不自动漂移。",
        confirmText = "确定", dismissText = "取消",
        onConfirm = { val c = solarCandidate; if (c != null) onPick(c) else if (allowEmpty) onPick(null) },
        onDismiss = onDismiss,
    ) {
        Column(Modifier.fillMaxWidth().heightIn(max = 320.dp).verticalScroll(rememberScrollState())) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FormChip("公历", !lunarMode) { lunarMode = false }
                FormChip("农历", lunarMode) {
                    if (!lunarMode) { solarCandidate?.let { syncLunarFromSolar(it) } ?: syncLunarFromSolar(today) }
                    lunarMode = true
                }
                if (allowEmpty) FormChip("清空", false) { onPick(null) }
                FormChip("今天", false) {
                    year = today.year.toString(); month = today.monthValue.toString(); day = today.dayOfMonth.toString()
                    viewYear = today.year; viewMonth = today.monthValue; syncLunarFromSolar(today)
                }
            }
            Spacer(Modifier.height(10.dp))
            if (!lunarMode) {
                // Visual solar month grid (tap a day) plus precise text inputs below.
                val ym = runCatching { YearMonth.of(viewYear, viewMonth) }.getOrNull() ?: YearMonth.from(today)
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).clickable {
                        val prev = ym.minusMonths(1); viewYear = prev.year; viewMonth = prev.monthValue
                    }.semantics { contentDescription = "上个月" }, contentAlignment = Alignment.Center) {
                        Text("‹", color = colors.accent, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                    }
                    Text("${ym.year} 年 ${ym.monthValue} 月", color = colors.onBackground, fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f), textAlign = TextAlign.Center)
                    Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).clickable {
                        val next = ym.plusMonths(1); viewYear = next.year; viewMonth = next.monthValue
                    }.semantics { contentDescription = "下个月" }, contentAlignment = Alignment.Center) {
                        Text("›", color = colors.accent, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                    }
                }
                Row(Modifier.fillMaxWidth()) {
                    listOf("一", "二", "三", "四", "五", "六", "日").forEach { w ->
                        Text(w, color = colors.tertiaryText, fontSize = 11.sp, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
                    }
                }
                Spacer(Modifier.height(4.dp))
                val leading = LocalDate.of(ym.year, ym.monthValue, 1).dayOfWeek.value - 1
                val cells: List<Int?> = List(leading) { null } + (1..ym.lengthOfMonth()).toList()
                cells.chunked(7).forEach { week ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                        week.forEach { c ->
                            if (c == null) Spacer(Modifier.weight(1f).height(38.dp))
                            else {
                                val d = runCatching { LocalDate.of(ym.year, ym.monthValue, c) }.getOrNull()
                                val selected = d != null && d == solarCandidate && year == ym.year.toString() && month == ym.monthValue.toString() && day == c.toString()
                                Box(
                                    Modifier.weight(1f).height(38.dp).clip(RoundedCornerShape(10.dp))
                                        .background(if (selected) colors.accent else Color.Transparent)
                                        .clickable(enabled = d != null) {
                                            year = ym.year.toString(); month = ym.monthValue.toString(); day = c.toString()
                                        }
                                        .semantics { contentDescription = "公历 ${ym.year}-%02d-%02d".format(ym.monthValue, c) },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(c.toString(), color = if (selected) Color.White else colors.onBackground, fontSize = 13.sp,
                                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal)
                                }
                            }
                        }
                        repeat(7 - week.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AppTextField(year, { year = it.filter { ch -> ch.isDigit() }.take(4); it.toIntOrNull()?.let { y -> viewYear = y } }, "年", Modifier.weight(1.1f))
                    AppTextField(month, { month = it.filter { ch -> ch.isDigit() }.take(2); it.toIntOrNull()?.takeIf { m -> m in 1..12 }?.let { m -> viewMonth = m } }, "月", Modifier.weight(0.8f))
                    AppTextField(day, { day = it.filter { ch -> ch.isDigit() }.take(2) }, "日", Modifier.weight(0.8f))
                }
            } else {
                // Visual lunar year/month/day grid; selecting any cell resolves through LunarCalendar.
                val ly = lunarYear.toIntOrNull() ?: today.year
                val lm = lunarMonth.toIntOrNull() ?: 1
                val monthNames = listOf("正月","二月","三月","四月","五月","六月","七月","八月","九月","十月","冬月","腊月")
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).clickable {
                        lunarYear = (ly - 1).coerceIn(1900, 2100).toString()
                    }.semantics { contentDescription = "上一年" }, contentAlignment = Alignment.Center) {
                        Text("‹", color = colors.accent, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                    }
                    Text("${ly} 年（农历）", color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.weight(1f), textAlign = TextAlign.Center)
                    Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).clickable {
                        lunarYear = (ly + 1).coerceIn(1900, 2100).toString()
                    }.semantics { contentDescription = "下一年" }, contentAlignment = Alignment.Center) {
                        Text("›", color = colors.accent, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                    }
                }
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    (1..12).forEach { m ->
                        val label = (if (lunarLeap && LunarCalendar.leapMonth(ly) == m) "闰" else "") + monthNames[m - 1]
                        FormChip(label, lm == m && lunarLeap == (lunarLeap && LunarCalendar.leapMonth(ly) == m)) {
                            lunarMonth = m.toString()
                            if (m != LunarCalendar.leapMonth(ly)) lunarLeap = false
                            val max = if (lunarLeap) LunarCalendar.leapDays(ly) else LunarCalendar.monthDays(ly, m)
                            lunarDay = (lunarDay.toIntOrNull() ?: 1).coerceIn(1, max.coerceAtLeast(1)).toString()
                        }
                    }
                    if (LunarCalendar.leapMonth(ly) in 1..12) {
                        val leapM = LunarCalendar.leapMonth(ly)
                        FormChip("闰${monthNames[leapM - 1]}", lunarLeap && lm == leapM) {
                            lunarMonth = leapM.toString(); lunarLeap = true
                            lunarDay = (lunarDay.toIntOrNull() ?: 1).coerceIn(1, LunarCalendar.leapDays(ly).coerceAtLeast(1)).toString()
                        }
                    }
                }
                Spacer(Modifier.height(6.dp))
                val maxDay = if (lunarLeap) LunarCalendar.leapDays(ly) else LunarCalendar.monthDays(ly, lm)
                val dayNames = listOf("初一","初二","初三","初四","初五","初六","初七","初八","初九","初十","十一","十二","十三","十四","十五","十六","十七","十八","十九","二十","廿一","廿二","廿三","廿四","廿五","廿六","廿七","廿八","廿九","三十")
                (1..maxDay.coerceAtLeast(1)).toList().chunked(7).forEach { week ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                        week.forEach { d ->
                            val selected = lunarDay == d.toString()
                            Box(
                                Modifier.weight(1f).height(36.dp).clip(RoundedCornerShape(10.dp))
                                    .background(if (selected) colors.accent else Color.Transparent)
                                    .clickable { lunarDay = d.toString() }
                                    .semantics { contentDescription = "农历 ${lm}月${dayNames[d - 1]}" },
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(dayNames[d - 1], color = if (selected) Color.White else colors.onBackground, fontSize = 12.sp,
                                    fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal)
                            }
                        }
                        repeat(7 - week.size) { Spacer(Modifier.weight(1f)) }
                    }
                }
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AppTextField(lunarYear, { lunarYear = it.filter { ch -> ch.isDigit() }.take(4) }, "农历年", Modifier.weight(1.1f))
                    AppTextField(lunarMonth, { lunarMonth = it.filter { ch -> ch.isDigit() }.take(2) }, "月", Modifier.weight(0.8f))
                    AppTextField(lunarDay, { lunarDay = it.filter { ch -> ch.isDigit() }.take(2) }, "日", Modifier.weight(0.8f))
                }
                Spacer(Modifier.height(6.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    FormChip("闰月", lunarLeap) { lunarLeap = !lunarLeap }
                    val y = lunarYear.toIntOrNull(); val m = lunarMonth.toIntOrNull()
                    if (y != null && m != null && LunarCalendar.leapMonth(y) == m) {
                        Spacer(Modifier.width(8.dp)); Text("该年 ${m} 月有闰月", color = colors.online, fontSize = 12.sp)
                    } else if (lunarLeap) {
                        Spacer(Modifier.width(8.dp)); Text("所选月份当年无闰月", color = colors.danger, fontSize = 12.sp)
                    }
                }
            }
            Spacer(Modifier.height(8.dp))
            if (solarCandidate != null) {
                Text("公历：${solarCandidate} · 农历：${lunarText ?: "超出 1900–2100 支持范围"}", color = colors.onBackground, fontSize = 13.sp)
            } else {
                Text(if (lunarMode) "农历日期无效或超出 1900–2100 支持范围" else "请输入有效公历日期", color = colors.danger, fontSize = 13.sp)
            }
        }
    }
}
