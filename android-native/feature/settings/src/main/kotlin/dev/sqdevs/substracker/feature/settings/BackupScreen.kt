package dev.sqdevs.substracker.feature.settings

import android.content.ClipData
import android.content.ClipboardManager
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.components.SwitchRow
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.MAX_BACKUP_IMPORT_BYTES
import dev.sqdevs.substracker.domain.logic.validateBackupJson
import dev.sqdevs.substracker.domain.model.SafeConfig
import java.security.MessageDigest
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

private data class BackupPreflight(
    val serverId: String,
    val fileName: String,
    val byteLength: Int,
    val sha256: String,
    val text: String,
    val subscriptionCount: Int,
    val ruleCount: Int,
    val categoryCount: Int,
    val iconCount: Int,
    val hasConfig: Boolean,
    val hasSecrets: Boolean,
)

@Composable
fun BackupScreen(
    serverId: String,
    serverName: String,
    config: SafeConfig,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onExport: (includeSecrets: Boolean, (String?) -> Unit) -> Unit,
    onImport: (text: String, mode: String, includeSecrets: Boolean, (Boolean, String?) -> Unit) -> Unit,
) {
    val colors = AppTheme.colors
    val context = LocalContext.current
    var includeSecretsExport by remember { mutableStateOf(false) }
    var pendingExport by remember { mutableStateOf<String?>(null) }
    var pendingExportCopy by remember { mutableStateOf(false) }
    var confirmSensitiveExport by remember { mutableStateOf(false) }
    var preflight by remember { mutableStateOf<BackupPreflight?>(null) }
    var importMode by remember { mutableStateOf("merge") }
    var includeSecretsImport by remember { mutableStateOf(false) }
    var confirmReplace by remember { mutableStateOf(false) }
    var confirmSensitiveImport by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    var exporting by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }

    val createDocLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri: Uri? ->
        val content = pendingExport
        pendingExport = null
        if (uri == null || content == null) return@rememberLauncherForActivityResult
        runCatching {
            context.contentResolver.openOutputStream(uri)?.use { it.write(content.toByteArray(Charsets.UTF_8)) } ?: error("无法写入文件")
        }.onSuccess {
            message = "备份已导出" + if (includeSecretsExport) "（含密钥，请妥善保管）" else "（默认不含密钥）"
        }.onFailure { error = "导出文件写入失败：${it.message ?: "未知错误"}" }
    }

    fun copyToClipboard(text: String) {
        val manager = context.getSystemService(ClipboardManager::class.java) ?: return
        manager.setPrimaryClip(ClipData.newPlainText("SubsTracker backup", text))
    }
    fun doExport(copy: Boolean) {
        if (exporting) return
        exporting = true; message = null; error = null
        onExport(includeSecretsExport) { content ->
            exporting = false
            if (content == null) { error = "导出失败，请检查网络与会话"; return@onExport }
            if (copy) {
                copyToClipboard(content); message = "备份 JSON 已复制到剪贴板" + if (includeSecretsExport) "（包含密钥，请谨慎处理）" else "（不含密钥）"
            } else {
                pendingExport = content; createDocLauncher.launch("substracker-backup-${LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyyMMdd-HHmm"))}.json")
            }
        }
    }



    fun handleImportUri(uri: Uri?) {
        if (uri == null) return
        message = null; error = null
        runCatching {
            val fileName = queryDisplayName(context, uri) ?: "backup.json"
            val bytes = readLimitedBytes(context, uri, MAX_BACKUP_IMPORT_BYTES + 1)
            if (bytes.size > MAX_BACKUP_IMPORT_BYTES) {
                preflight = null
                error = "备份文件超过 5MB 上限（已读取 ${bytes.size} 字节并拒绝）"
                return
            }
            val text = bytes.toString(Charsets.UTF_8)
            val validated = validateBackupJson(text)
            if (!validated.ok || validated.backup == null) {
                preflight = null
                error = validated.error ?: "备份校验失败"
                return
            }
            val rawIcons = validated.backup!!["subscriptionIconsV1"] ?: validated.backup!!["icons"]
            val iconCount = when (rawIcons) {
                is kotlinx.serialization.json.JsonObject -> rawIcons.size
                is kotlinx.serialization.json.JsonArray -> rawIcons.size
                else -> 0
            }
            val cfg = validated.backup!!["config"] as? kotlinx.serialization.json.JsonObject
            val hasSecrets = (cfg?.get("secretsIncluded") as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull() == true ||
                (validated.backup!!["includeSecrets"] as? kotlinx.serialization.json.JsonPrimitive)?.content?.toBooleanStrictOrNull() == true
            val digest = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
            preflight = BackupPreflight(
                serverId, fileName, bytes.size, digest, text,
                validated.subscriptionCount, validated.ruleCount, validated.categoryCount, iconCount,
                validated.hasConfig, hasSecrets,
            )
            importMode = "merge"; includeSecretsImport = false
            message = "预检通过，请核对摘要后选择合并或替换"
        }.onFailure { error = "读取备份文件失败：${it.message ?: "未知错误"}" }
    }
    val openDocLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> handleImportUri(uri) }

    LaunchedEffect(serverId) {
        val p = preflight
        if (p != null && p.serverId != serverId) {
            preflight = null; message = null; error = "实例已切换，旧预检已失效，请重新选择备份文件"
        }
    }

    fun submitImport() {
        val p = preflight ?: return
        if (p.serverId != serverId) { error = "预检已失效，请重新选择文件"; preflight = null; return }
        val recomputed = MessageDigest.getInstance("SHA-256").digest(p.text.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
        if (recomputed != p.sha256) { error = "文件摘要变化，预检失效，请重新选择文件"; preflight = null; return }
        if (importing) return
        importing = true; message = null; error = null
        onImport(p.text, importMode, includeSecretsImport) { ok, msg ->
            importing = false
            if (ok) { preflight = null; message = msg ?: "恢复完成" } else error = msg ?: "恢复失败"
        }
    }

    ScreenScaffold(
        title = "备份与恢复", subtitle = serverName, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
        modals = {
            if (confirmSensitiveExport) {
                AppDialog(
                    show = true, title = "导出包含密钥的备份？", destructive = true, confirmText = "仍然导出",
                    summary = "敏感备份包含渠道密钥与 API 令牌等明文配置，请仅在受信任的本地存储中保管；导出后默认不发送到任何外部服务。",
                    onConfirm = { confirmSensitiveExport = false; doExport(pendingExportCopy) }, onDismiss = { confirmSensitiveExport = false },
                )
            }
            if (confirmSensitiveImport) {
                AppDialog(
                    show = true, title = "以包含密钥的模式恢复？", destructive = true, confirmText = "确认恢复",
                    summary = "将以 includeSecrets=true 恢复；备份中的密钥会写入当前实例 $serverName。请确认文件来源可信。",
                    onConfirm = { confirmSensitiveImport = false; submitImport() }, onDismiss = { confirmSensitiveImport = false },
                )
            }
            if (confirmReplace) {
                AppDialog(
                    show = true, title = "确认替换当前数据？", destructive = true, confirmText = "确认替换",
                    summary = "替换模式会以备份内容替换实例 $serverName 上的现有配置与数据；结果未知时不会自动重试，需刷新后核对。",
                    onConfirm = {
                        confirmReplace = false
                        if (includeSecretsImport) confirmSensitiveImport = true else submitImport()
                    }, onDismiss = { confirmReplace = false },
                )
            }
        },
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp)) {
            if (!message.isNullOrBlank()) { InfoBanner(message!!); Spacer(Modifier.height(10.dp)) }
            if (!error.isNullOrBlank()) { InfoBanner(error!!, warning = true); Spacer(Modifier.height(10.dp)) }
            SectionCard(title = "导出备份") {
                Text("当前实例：$serverName", color = colors.onBackground, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                Text("默认导出不含密钥；敏感导出会先二次确认。系统会在本地生成 JSON，可保存到文件或复制。", color = colors.secondaryText, fontSize = 12.sp)
                Spacer(Modifier.height(8.dp))
                SwitchRow("包含密钥（敏感）", "包含渠道密钥与 API 令牌等明文；默认关闭", includeSecretsExport, { includeSecretsExport = it })
                Spacer(Modifier.height(8.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    AppButton(if (exporting) "导出中…" else "导出到文件", {
                        if (includeSecretsExport) { pendingExportCopy = false; confirmSensitiveExport = true } else doExport(false)
                    }, Modifier.weight(1f), enabled = !exporting)
                    AppButton("复制 JSON", {
                        if (includeSecretsExport) { pendingExportCopy = true; confirmSensitiveExport = true } else doExport(true)
                    }, Modifier.weight(1f), secondary = true, enabled = !exporting)
                }
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "导入备份") {
                Text("导入上限 5 MiB（${MAX_BACKUP_IMPORT_BYTES} 字节），未知长度流也会在 5 MiB + 1 处截断拒绝；先做字节与 JSON 预检，再按实例绑定。", color = colors.secondaryText, fontSize = 12.sp)
                Spacer(Modifier.height(10.dp))
                AppButton("选择备份文件", { openDocLauncher.launch(arrayOf("application/json", "text/plain", "*/*")) }, Modifier.fillMaxWidth(), secondary = true)
            }
            val p = preflight
            if (p != null) {
                Spacer(Modifier.height(14.dp))
                SectionCard(title = "预检结果") {
                    SummaryLine("绑定实例", "$serverName（${p.serverId.take(12)}）")
                    SummaryLine("文件名", p.fileName)
                    SummaryLine("大小 / 摘要", "${p.byteLength} 字节 · ${p.sha256.take(16)}…")
                    SummaryLine("订阅 / 规则 / 分类", "${p.subscriptionCount} / ${p.ruleCount} / ${p.categoryCount}")
                    SummaryLine("图标", p.iconCount.toString())
                    SummaryLine("包含配置 / 密钥", (if (p.hasConfig) "是" else "否") + " / " + (if (p.hasSecrets) "是" else "否"))
                    Spacer(Modifier.height(8.dp))
                    Text("恢复模式", color = colors.secondaryText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    Row(Modifier.padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        ModeChip("合并", importMode == "merge") { importMode = "merge" }
                        ModeChip("替换", importMode == "replace") { importMode = "replace" }
                    }
                    if (importMode == "replace") InfoBanner("替换模式会覆盖实例现有数据，提交前需要再次确认。", warning = true)
                    Spacer(Modifier.height(6.dp))
                    SwitchRow("以包含密钥模式恢复", "仅在备份确实包含密钥时可用；会额外确认一次", includeSecretsImport, { includeSecretsImport = it }, enabled = p.hasSecrets)
                    Spacer(Modifier.height(10.dp))
                    AppButton(if (importing) "恢复中…" else "开始恢复", {
                        if (importing) return@AppButton
                        if (importMode == "replace") confirmReplace = true
                        else if (includeSecretsImport) confirmSensitiveImport = true
                        else submitImport()
                    }, Modifier.fillMaxWidth(), enabled = !importing)
                    Spacer(Modifier.height(6.dp))
                    Text("恢复结果展示服务端真实统计（订阅、规则、分类与图标 applied/skipped/conflicts/failed）；HTTP 超时不会自动重复提交。", color = colors.tertiaryText, fontSize = 11.sp)
                }
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun SummaryLine(label: String, value: String) {
    val colors = AppTheme.colors
    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
        Text(label, color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.weight(0.42f))
        Text(value, color = colors.onBackground, fontSize = 12.sp, fontFamily = FontFamily.Monospace, modifier = Modifier.weight(0.58f))
    }
}

@Composable
private fun ModeChip(label: String, selected: Boolean, onClick: () -> Unit) {
    val colors = AppTheme.colors
    Text(label, color = if (selected) Color.White else colors.onBackground, fontSize = 13.sp,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (selected) colors.accent else colors.fill2).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 8.dp))
}

private fun queryDisplayName(context: android.content.Context, uri: Uri): String? {
    return runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    }.getOrNull()
}

private fun readLimitedBytes(context: android.content.Context, uri: Uri, limit: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream()
    context.contentResolver.openInputStream(uri)?.use { input ->
        val buf = ByteArray(16 * 1024)
        while (out.size() < limit) {
            val want = minOf(buf.size, limit - out.size())
            val n = input.read(buf, 0, want)
            if (n < 0) break
            out.write(buf, 0, n)
        }
    } ?: error("无法打开文件")
    return out.toByteArray()
}
