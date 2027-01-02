package dev.sqdevs.substracker.feature.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material3.Icon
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.components.SwitchRow
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.ChannelDescriptor
import dev.sqdevs.substracker.domain.logic.ChannelField
import dev.sqdevs.substracker.domain.logic.ChannelFieldKind
import dev.sqdevs.substracker.domain.logic.buildChannelSavePayload
import dev.sqdevs.substracker.domain.logic.buildChannelTestOverrides
import dev.sqdevs.substracker.domain.logic.channelById
import dev.sqdevs.substracker.domain.logic.channelCatalog
import dev.sqdevs.substracker.domain.model.SafeConfig
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

private fun JsonObject.stringValue(key: String): String =
    (this[key] as? JsonPrimitive)?.contentOrNull ?: ""

private fun JsonObject.boolValue(key: String, default: Boolean): Boolean =
    (this[key] as? JsonPrimitive)?.booleanOrNull ?: default

private fun channelConfigured(config: SafeConfig, d: ChannelDescriptor): Boolean {
    val secretConfigured = d.fields.any { f -> f.kind == ChannelFieldKind.SECRET && config.isSecretConfigured(f.key) }
    val rawConfigured = d.fields.any { f ->
        if (f.kind == ChannelFieldKind.SECRET) false
        else {
            val v = config.raw.stringValue(f.key)
            v.isNotBlank() && v != f.defaultValue
        }
    }
    val anyConfiguredFlag = d.fields.any { f -> config.isSecretConfigured(f.key) }
    return secretConfigured || rawConfigured || anyConfiguredFlag
}

@Composable
fun ChannelsScreen(
    config: SafeConfig,
    serverName: String,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onOpenChannel: (String) -> Unit,
    onSaveConfig: (JsonObject, (Boolean, String?) -> Unit) -> Unit,
) {
    val colors = AppTheme.colors
    var enabledList by remember(config.raw) { mutableStateOf(config.enabledNotifiers) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var savingId by remember { mutableStateOf<String?>(null) }
    val knownIds = channelCatalog.map { it.id }.toSet()
    val enabledKnown = enabledList.filter { it in knownIds }

    fun toggle(d: ChannelDescriptor, on: Boolean) {
        val previous = enabledList
        val next = if (on) {
            if (enabledList.contains(d.id)) enabledList else enabledList + d.id
        } else enabledList.filterNot { it == d.id }
        enabledList = next; error = null; message = null; savingId = d.id
        val payload = buildJsonObject { put("ENABLED_NOTIFIERS", buildJsonArray { next.forEach { add(JsonPrimitive(it)) } }) }
        onSaveConfig(payload) { ok, msg ->
            savingId = null
            if (ok) message = "${d.name} 已${if (on) "启用" else "停用"}" else { enabledList = previous; error = msg ?: "更新渠道启用状态失败" }
        }
    }

    ScreenScaffold(
        title = "通知渠道", subtitle = "$serverName · 已启用 ${enabledKnown.size} / ${channelCatalog.size}", collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            if (!error.isNullOrBlank()) { InfoBanner(error!!, warning = true); Spacer(Modifier.height(10.dp)) }
            if (!message.isNullOrBlank()) { InfoBanner(message!!); Spacer(Modifier.height(10.dp)) }
            InfoBanner("密钥字段只显示配置状态，不回显明文；行内开关只改目标渠道，不覆盖其他渠道与未知渠道配置。")
            Spacer(Modifier.height(12.dp))
            channelCatalog.forEach { d ->
                val enabled = enabledList.contains(d.id)
                val configured = channelConfigured(config, d)
                Column(
                    Modifier.fillMaxWidth().padding(vertical = 5.dp).clip(RoundedCornerShape(18.dp)).background(colors.cardSurface)
                        .clickable { onOpenChannel(d.id) }.padding(horizontal = 14.dp, vertical = 10.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(d.name, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                                Spacer(Modifier.width(6.dp))
                                Pill(if (configured) "已配置" else "未配置", if (configured) colors.online else colors.tertiaryText)
                                if (!enabled) { Spacer(Modifier.width(6.dp)); Pill("未启用", colors.tertiaryText) }
                            }
                            Text(d.summary, color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.padding(top = 2.dp))
                            Text("${d.fields.size} 个字段", color = colors.tertiaryText, fontSize = 11.sp)
                        }
                        top.yukonga.miuix.kmp.basic.Switch(
                            checked = enabled,
                            onCheckedChange = { toggle(d, it) },
                            enabled = savingId == null,
                        )
                        Icon(Icons.Rounded.ChevronRight, null, tint = colors.tertiaryText, modifier = Modifier.padding(start = 4.dp))
                    }
                }
            }
            val unknown = enabledList.filter { it !in knownIds }
            if (unknown.isNotEmpty()) { Spacer(Modifier.height(10.dp)); InfoBanner("保留了未知渠道：${unknown.joinToString(", ")}；升级客户端前不会覆盖整份配置。") }
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
fun ChannelDetailScreen(
    channelId: String,
    config: SafeConfig,
    serverName: String,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onSaveConfig: (JsonObject, (Boolean, String?) -> Unit) -> Unit,
    onTest: (type: String, overrides: Map<String, Any?>, (Boolean, String?) -> Unit) -> Unit,
    onDirtyChange: (Boolean) -> Unit = {},
) {
    val colors = AppTheme.colors
    val descriptor = channelById(channelId)
    if (descriptor == null) {
        ScreenScaffold("未知渠道", null, 1f, largeTitle = false, glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
            onBack = onBack) { p -> Column(Modifier.padding(p).padding(16.dp)) { InfoBanner("未知渠道 $channelId；已保留原配置，请升级客户端。", warning = true) } }
        return
    }
    val raw = config.raw
    val textValues = remember(channelId, raw) {
        mutableStateOf<Map<String, String>>(descriptor.fields.associate { f ->
            f.key to when (f.kind) {
                ChannelFieldKind.SECRET -> ""
                ChannelFieldKind.BOOL, ChannelFieldKind.SELECT -> ""
                else -> raw.stringValue(f.key).ifEmpty { f.defaultValue }
            }
        })
    }
    val boolValues = remember(channelId, raw) {
        mutableStateOf<Map<String, Boolean>>(descriptor.fields.filter { it.kind == ChannelFieldKind.BOOL }.associate { f -> f.key to raw.boolValue(f.key, f.boolDefault) })
    }
    val selectValues = remember(channelId, raw) {
        mutableStateOf<Map<String, String>>(descriptor.fields.filter { it.kind == ChannelFieldKind.SELECT }.associate { f ->
            val current = raw.stringValue(f.key)
            f.key to (if (current.isBlank()) f.defaultValue else current)
        })
    }
    var clearedSecrets by remember(channelId) { mutableStateOf(setOf<String>()) }
    var dirty by remember(channelId) { mutableStateOf(false) }
    androidx.compose.runtime.LaunchedEffect(dirty, channelId) { onDirtyChange(dirty) }
    androidx.compose.runtime.DisposableEffect(channelId) { onDispose { onDirtyChange(false) } }
    var busy by remember { mutableStateOf(false) }
    var testing by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var showDiscard by remember { mutableStateOf(false) }
    var confirmTest by remember { mutableStateOf(false) }

    val payload = buildChannelSavePayload(descriptor, textValues.value, boolValues.value, selectValues.value, clearedSecrets)
    val overrides = buildChannelTestOverrides(descriptor, textValues.value, boolValues.value, selectValues.value)

    fun requestBack() { if (dirty) showDiscard = true else onBack() }

    ScreenScaffold(
        title = descriptor.name, subtitle = serverName, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = { requestBack() },
        modals = {
            if (showDiscard) {
                AppDialog(show = true, title = "有未保存的更改", summary = "离开后当前草稿将丢失，服务端配置不会被修改。", confirmText = "放弃更改", dismissText = "继续编辑", destructive = true,
                    onConfirm = { showDiscard = false; onBack() }, onDismiss = { showDiscard = false })
            }
            if (confirmTest) {
                AppDialog(show = true, title = "试发通知？", confirmText = if (testing) "发送中…" else "确认试发",
                    summary = "将使用当前表单草稿与服务端安全保留的密钥，向真实渠道发送一条测试通知。不会自动保存草稿；清除密钥列表不会随试发提交。",
                    onConfirm = {
                        if (testing) return@AppDialog
                        confirmTest = false; testing = true; message = null; error = null
                        onTest(channelId, overrides) { ok, msg -> testing = false; if (ok) message = msg ?: "测试通知发送成功" else error = msg ?: "测试发送失败" }
                    }, onDismiss = { confirmTest = false })
            }
        },
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            if (!message.isNullOrBlank()) { InfoBanner(message!!); Spacer(Modifier.height(10.dp)) }
            if (!error.isNullOrBlank()) { InfoBanner(error!!, warning = true); Spacer(Modifier.height(10.dp)) }
            SectionCard(title = "渠道字段") {
                descriptor.fields.forEach { f ->
                    when (f.kind) {
                        ChannelFieldKind.BOOL -> SwitchRow(f.title, null, boolValues.value[f.key] ?: f.boolDefault, {
                            boolValues.value = boolValues.value + (f.key to it); dirty = true; message = null; error = null
                        })
                        ChannelFieldKind.SELECT -> Column(Modifier.padding(vertical = 6.dp)) {
                            Text(f.title, color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            Spacer(Modifier.height(6.dp))
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                f.options.forEach { option ->
                                    val selected = (selectValues.value[f.key] ?: f.defaultValue) == option
                                    Text(option, color = if (selected) Color.White else colors.onBackground, fontSize = 13.sp,
                                        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2)
                                            .clickable { selectValues.value = selectValues.value + (f.key to option); dirty = true }.padding(horizontal = 12.dp, vertical = 7.dp))
                                }
                            }
                        }
                        ChannelFieldKind.SECRET -> {
                            val configured = config.isSecretConfigured(f.key)
                            val willClear = clearedSecrets.contains(f.key)
                            Column(Modifier.padding(vertical = 6.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(f.title, color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                                    if (configured) Pill(if (willClear) "保存后清除" else "已配置", if (willClear) colors.danger else colors.online)
                                    else Pill("未配置", colors.tertiaryText)
                                }
                                Spacer(Modifier.height(6.dp))
                                AppTextField(
                                    value = textValues.value[f.key].orEmpty(),
                                    onValueChange = { textValues.value = textValues.value + (f.key to it); dirty = true; message = null; error = null },
                                    label = when {
                                        willClear -> f.title + "（将清除）"
                                        configured -> f.title + "（留空保持原值）"
                                        else -> f.title
                                    },
                                    modifier = Modifier.fillMaxWidth(),
                                    enabled = !willClear && !busy,
                                    password = true,
                                )
                                if (configured) {
                                    Spacer(Modifier.height(4.dp))
                                    Text(if (willClear) "取消清除" else "清除已配置密钥", color = if (willClear) colors.accent else colors.danger, fontSize = 12.sp, fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier.clickable {
                                            clearedSecrets = if (willClear) clearedSecrets - f.key else clearedSecrets + f.key
                                            if (!willClear) textValues.value = textValues.value + (f.key to "")
                                            dirty = true; message = null; error = null
                                        }.padding(vertical = 4.dp))
                                }
                            }
                        }
                        ChannelFieldKind.TEXT, ChannelFieldKind.MULTILINE -> {
                            AppTextField(
                                value = textValues.value[f.key].orEmpty(),
                                onValueChange = { textValues.value = textValues.value + (f.key to it); dirty = true; message = null; error = null },
                                label = f.title,
                                modifier = Modifier.fillMaxWidth().padding(vertical = 5.dp),
                                enabled = !busy, singleLine = f.kind == ChannelFieldKind.TEXT,
                                minLines = if (f.kind == ChannelFieldKind.MULTILINE) 3 else 1,
                                maxLines = if (f.kind == ChannelFieldKind.MULTILINE) 8 else 1,
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "保存与试发") {
                Text("字段差量保存：${payload.keys.joinToString(", ").ifBlank { "无变化" }}", color = colors.secondaryText, fontSize = 12.sp)
                if (clearedSecrets.isNotEmpty()) Text("保存时清除密钥：${clearedSecrets.joinToString(", ")}", color = colors.danger, fontSize = 12.sp)
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    AppButton(if (busy) "保存中…" else "保存", {
                        if (busy) return@AppButton
                        busy = true; message = null; error = null
                        onSaveConfig(buildJsonObject {
                            payload.forEach { (k, v) ->
                                when (v) {
                                    null -> put(k, JsonNull)
                                    is Boolean -> put(k, v)
                                    is Number -> put(k, v.toDouble())
                                    is String -> put(k, v)
                                    is List<*> -> put(k, buildJsonArray { v.forEach { e -> add(JsonPrimitive(e.toString())) } })
                                    else -> put(k, v.toString())
                                }
                            }
                        }) { ok, msg ->
                            busy = false
                            if (ok) {
                                dirty = false; clearedSecrets = emptySet()
                                textValues.value = textValues.value.mapValues { (k, _) ->
                                    val f = descriptor.fields.firstOrNull { it.key == k }
                                    if (f?.kind == ChannelFieldKind.SECRET) "" else textValues.value[k].orEmpty()
                                }
                                message = msg ?: "渠道配置已保存"
                            } else error = msg ?: "保存配置失败"
                        }
                    }, Modifier.weight(1f), enabled = !busy)
                    AppButton(if (testing) "试发中…" else "试发", { confirmTest = true }, Modifier.weight(1f), secondary = true, enabled = !testing && !busy)
                }
            }
            Spacer(Modifier.height(14.dp))
            InfoBanner("能力说明：Webhook 的请求方法、Headers 与模板只随配置保存，不会出现在日志中；密钥输入不会回显。试发请求仅提交 type 与草稿覆盖，不包含 CLEAR_SECRET_FIELDS。")
            Spacer(Modifier.height(20.dp))
        }
    }
}
