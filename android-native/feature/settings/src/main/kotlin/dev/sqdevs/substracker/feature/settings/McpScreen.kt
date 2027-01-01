package dev.sqdevs.substracker.feature.settings

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.os.Build
import android.os.PersistableBundle
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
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
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.buildSecureTokenHex
import dev.sqdevs.substracker.domain.model.SafeConfig
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

fun buildMcpEndpoint(baseUrl: String): String {
    val trimmed = baseUrl.trim().trimEnd('/')
    if (trimmed.isEmpty()) return "/mcp"
    return if (trimmed.endsWith("/mcp")) trimmed else "$trimmed/mcp"
}

fun buildMcpSnippet(baseUrl: String, token: String? = null): String {
    val effective = token?.takeIf { it.isNotBlank() } ?: "<YOUR_MCP_TOKEN>"
    return """
{
  "mcpServers": {
    "substracker": {
      "type": "streamable-http",
      "url": "${buildMcpEndpoint(baseUrl)}",
      "headers": { "Authorization": "Bearer $effective" }
    }
  }
}
""".trimIndent()
}

@Composable
fun McpScreen(
    config: SafeConfig,
    baseUrl: String,
    serverName: String,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onSaveConfig: (JsonObject, (Boolean, String?) -> Unit) -> Unit,
) {
    val colors = AppTheme.colors
    val context = LocalContext.current
    var mcpEnabled by remember(config.raw) { mutableStateOf(config.mcpEnabled) }
    var mcpToken by remember { mutableStateOf("") }
    var thirdPartyToken by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var confirmCopyToken by remember { mutableStateOf(false) }
    var confirmClear by remember { mutableStateOf<Pair<String, String>?>(null) }
    val mcpConfigured = config.isSecretConfigured("MCP_API_TOKEN") || config.mcpEnvTokenConfigured
    val thirdPartyConfigured = config.isSecretConfigured("THIRD_PARTY_API_TOKEN")

    fun copy(text: String, sensitive: Boolean) {
        val manager = context.getSystemService(ClipboardManager::class.java) ?: return
        val clip = ClipData.newPlainText("SubsTracker 配置", text)
        if (sensitive && Build.VERSION.SDK_INT >= 33) {
            val extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
            clip.description.extras = extras
        }
        manager.setPrimaryClip(clip)
        message = if (sensitive) "已复制含明文令牌的配置，并标记为敏感剪贴板" else "已复制占位模板"
    }

    ScreenScaffold(
        title = "MCP 与第三方 API", subtitle = serverName, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
        modals = {
            if (confirmCopyToken) {
                AppDialog(
                    show = true, title = "复制含明文令牌的配置？",
                    summary = "剪贴板将包含当前输入框中的 MCP 明文令牌，其他应用可能读取剪贴板。确认后才会复制并标记敏感内容。",
                    confirmText = "复制含令牌", destructive = true,
                    onConfirm = { confirmCopyToken = false; copy(buildMcpSnippet(baseUrl, mcpToken), sensitive = true); mcpToken = "" },
                    onDismiss = { confirmCopyToken = false },
                )
            }
            confirmClear?.let { (field, label) ->
                AppDialog(
                    show = true, title = "清除 ${label}？", destructive = true, confirmText = "清除",
                    summary = "将移除服务端配置中保存的该令牌。若服务端另有环境变量密钥，清除后台值不会撤销环境变量。",
                    onConfirm = {
                        confirmClear = null; busy = field; message = null; error = null
                        onSaveConfig(buildJsonObject { put("CLEAR_SECRET_FIELDS", buildJsonArray { add(kotlinx.serialization.json.JsonPrimitive(field)) }) }) { ok, msg ->
                            busy = null; if (ok) message = msg ?: "已清除 $label" else error = msg ?: "清除失败"
                        }
                    }, onDismiss = { confirmClear = null },
                )
            }
        },
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            if (!message.isNullOrBlank()) { InfoBanner(message!!); Spacer(Modifier.height(10.dp)) }
            if (!error.isNullOrBlank()) { InfoBanner(error!!, warning = true); Spacer(Modifier.height(10.dp)) }
            SectionCard(title = "原生 /mcp 服务") {
                SwitchRow(
                    "启用原生 /mcp 服务",
                    (if (mcpConfigured) "后台令牌已配置" else "后台令牌未配置") + " · " + (if (config.mcpEnvTokenConfigured) "Worker Secret 已配置" else "未配置环境变量"),
                    mcpEnabled, { value ->
                        val prev = mcpEnabled; mcpEnabled = value; busy = "mcp_enabled"; message = null; error = null
                        onSaveConfig(buildJsonObject { put("MCP_ENABLED", value) }) { ok, msg ->
                            busy = null
                            if (ok) message = msg ?: (if (value) "已启用 MCP 服务" else "已关闭 MCP 服务") else { mcpEnabled = prev; error = msg ?: "保存失败" }
                        }
                    }, enabled = busy == null,
                )
                if (config.mcpEnvTokenConfigured) { InfoBanner("服务端存在环境变量 MCP_API_TOKEN。清除后台令牌仅移除后台保存值，不会撤销环境变量密钥。", warning = true); Spacer(Modifier.height(8.dp)) }
                AppTextField(mcpToken, { mcpToken = it; message = null; error = null }, "MCP API Token（${if (config.isSecretConfigured("MCP_API_TOKEN")) "已保存，留空保持不变" else "未配置"}）", Modifier.fillMaxWidth(), password = true, enabled = busy == null)
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(8.dp)) {
                    AppButton("随机生成", { mcpToken = buildSecureTokenHex(); message = "已生成高熵令牌，保存或复制前不会发送到服务端" }, Modifier.weight(1f), secondary = true)
                    AppButton(if (busy == "mcp") "保存中…" else "保存令牌", {
                        val t = mcpToken.trim()
                        if (t.isEmpty()) { error = "请先输入或生成令牌"; return@AppButton }
                        busy = "mcp"; message = null; error = null
                        onSaveConfig(buildJsonObject { put("MCP_API_TOKEN", t); put("MCP_ENABLED", true) }) { ok, msg ->
                            busy = null
                            if (ok) { mcpEnabled = true; mcpToken = ""; message = msg ?: "MCP 令牌已保存" } else error = msg ?: "保存令牌失败"
                        }
                    }, Modifier.weight(1f), enabled = busy == null && mcpToken.isNotBlank())
                }
                if (config.isSecretConfigured("MCP_API_TOKEN")) {
                    Spacer(Modifier.height(8.dp))
                    AppButton("清除后台 MCP 令牌", { confirmClear = "MCP_API_TOKEN" to "MCP API Token" }, Modifier.fillMaxWidth(), secondary = true, destructive = true, enabled = busy == null)
                }
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "MCP 客户端配置示例") {
                Text("端点：${buildMcpEndpoint(baseUrl)}", color = colors.onBackground, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                Spacer(Modifier.height(8.dp))
                Text(buildMcpSnippet(baseUrl), color = colors.onBackground, fontSize = 11.sp, fontFamily = FontFamily.Monospace, lineHeight = 16.sp,
                    modifier = Modifier.fillMaxWidth().padding(0.dp))
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(8.dp)) {
                    AppButton("复制占位模板", { copy(buildMcpSnippet(baseUrl), sensitive = false) }, Modifier.weight(1f), secondary = true)
                    if (mcpToken.isNotBlank()) {
                        AppButton("复制含新令牌", { confirmCopyToken = true }, Modifier.weight(1f), secondary = true, destructive = true)
                    }
                }
                Spacer(Modifier.height(6.dp))
                Text("默认使用 <YOUR_MCP_TOKEN> 占位符；含明文令牌必须二次确认并标记敏感剪贴板。离开页面后明文输入会被清除，示例不附带任何外部 URL 的认证信息。", color = colors.tertiaryText, fontSize = 11.sp)
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "第三方 API Token") {
                Text("调用示例：POST ${baseUrl.trimEnd('/')}/api/notify/<YOUR_THIRD_PARTY_TOKEN>", color = colors.secondaryText, fontSize = 12.sp)
                Spacer(Modifier.height(8.dp))
                AppTextField(thirdPartyToken, { thirdPartyToken = it; message = null; error = null }, "THIRD_PARTY_API_TOKEN（${if (thirdPartyConfigured) "已保存，留空保持不变" else "未配置"}）", Modifier.fillMaxWidth(), password = true, enabled = busy == null)
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(8.dp)) {
                    AppButton("随机生成", { thirdPartyToken = buildSecureTokenHex() }, Modifier.weight(1f), secondary = true)
                    AppButton(if (busy == "third") "保存中…" else "保存令牌", {
                        val t = thirdPartyToken.trim()
                        if (t.isEmpty()) { error = "请先输入或生成令牌"; return@AppButton }
                        busy = "third"; message = null; error = null
                        onSaveConfig(buildJsonObject { put("THIRD_PARTY_API_TOKEN", t) }) { ok, msg ->
                            busy = null
                            if (ok) { thirdPartyToken = ""; message = msg ?: "第三方 API 令牌已保存" } else error = msg ?: "保存令牌失败"
                        }
                    }, Modifier.weight(1f), enabled = busy == null && thirdPartyToken.isNotBlank())
                }
                if (thirdPartyConfigured) {
                    Spacer(Modifier.height(8.dp))
                    AppButton("清除第三方 API 令牌", { confirmClear = "THIRD_PARTY_API_TOKEN" to "第三方 API Token" }, Modifier.fillMaxWidth(), secondary = true, destructive = true, enabled = busy == null)
                }
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}
