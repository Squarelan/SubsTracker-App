package dev.sqdevs.substracker.feature.settings

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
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
import androidx.compose.material.icons.rounded.OpenInNew
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.logic.recommendedAsset
import dev.sqdevs.substracker.domain.model.AppUpdateInfo
import dev.sqdevs.substracker.domain.model.ReleaseAsset
import dev.sqdevs.substracker.domain.model.UpdateUiState

@Composable
fun UpdateScreen(
    currentVersion: String,
    currentBuild: Int,
    serverVersion: String?,
    update: UpdateUiState,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onCheck: (manual: Boolean) -> Unit,
    onIgnore: (String) -> Unit,
    onDownload: (assetName: String, url: String, checksumUrl: String) -> Unit,
    onInstall: (path: String, (Boolean, String?) -> Unit) -> Unit,
) {
    val colors = AppTheme.colors
    val context = LocalContext.current
    val info: AppUpdateInfo? = update.info
    val recommended = remember(info) { info?.recommendedAsset(Build.SUPPORTED_ABIS.toList()) }
    var selected by remember(info) { mutableStateOf<ReleaseAsset?>(recommended) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val checksums = info?.assets?.firstOrNull { it.name.equals("SHA256SUMS.txt", true) }
    val installAllowed = remember { Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls() }
    LaunchedEffect(Unit) { if (info == null && !update.checking) onCheck(false) }

    ScreenScaffold(
        title = "版本与更新", subtitle = null, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion, showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
        actions = listOf(TopBarAction(Icons.Rounded.Refresh, "检查更新", { onCheck(true) }, enabled = !update.checking)),
    ) { padding ->
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)
            .padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (!message.isNullOrBlank()) InfoBanner(message!!)
            if (!error.isNullOrBlank()) InfoBanner(error!!, warning = true)
            SectionCard(title = "本机与服务端") {
                InfoRow("Android 原生版本", "$currentVersion（构建 $currentBuild）")
                InfoRow("服务端版本", serverVersion ?: "未知（服务端版本不是 Android 版本）")
                InfoRow("最近检查", update.lastCheckedAt?.let { java.text.SimpleDateFormat("MM-dd HH:mm", java.util.Locale.getDefault()).format(java.util.Date(it)) } ?: "尚未检查")
                if (info != null) InfoRow("最新发布", "${info.latestVersion} · ${if (info.hasUpdate) "有可用更新" else "已是最新"}")
                Spacer(Modifier.height(6.dp))
                AppButton(if (update.checking) "检查中…" else "检查更新", { onCheck(true) }, Modifier.fillMaxWidth(), enabled = !update.checking)
                if (!update.error.isNullOrBlank()) { Spacer(Modifier.height(6.dp)); Text(update.error!!, color = colors.danger, fontSize = 12.sp) }
                Spacer(Modifier.height(6.dp))
                AppButton("打开 GitHub 仓库", {
                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/Squarelan/SubsTracker-App")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                }, Modifier.fillMaxWidth(), secondary = true)
            }
            if (info != null) {
                SectionCard(title = "发布说明") {
                    Text(info.releaseTitle, color = colors.onBackground, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                    Text(info.latestVersion, color = colors.secondaryText, fontSize = 12.sp)
                    if (info.releaseNotes.isNotBlank()) Text(info.releaseNotes, color = colors.onBackground, fontSize = 13.sp, lineHeight = 19.sp, modifier = Modifier.padding(top = 8.dp))
                    if (update.ignoredVersion == info.latestVersion) {
                        Spacer(Modifier.height(8.dp)); InfoBanner("已忽略 ${info.latestVersion}；手动检查仍会显示该版本。")
                    }
                    if (info.hasUpdate && update.ignoredVersion != info.latestVersion) {
                        Spacer(Modifier.height(8.dp))
                        AppButton("忽略此版本", { onIgnore(info.latestVersion); message = "已忽略 ${info.latestVersion}" }, Modifier.fillMaxWidth(), secondary = true)
                    }
                }
                if (info.hasUpdate) {
                    SectionCard(title = "选择安装包") {
                        val apks = info.assets.filter { it.name.endsWith(".apk", true) }
                        if (apks.isEmpty()) Text("该发布没有 APK 资产。", color = colors.secondaryText, fontSize = 13.sp)
                        apks.forEach { asset ->
                            val isRecommended = recommended?.name == asset.name
                            val isSelected = selected?.name == asset.name
                            Row(
                                Modifier.fillMaxWidth().padding(vertical = 4.dp).clip(RoundedCornerShape(14.dp))
                                    .background(if (isSelected) colors.accent.copy(alpha = 0.12f) else colors.fill1)
                                    .clickable { selected = asset; message = null; error = null }.padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(asset.name, color = colors.onBackground, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                                    Text(formatBytes(asset.sizeBytes), color = colors.secondaryText, fontSize = 11.sp)
                                }
                                if (isRecommended) Pill("推荐 ABI", colors.online)
                                if (isSelected) { Spacer(Modifier.width(6.dp)); Pill("已选择", colors.accent) }
                            }
                        }
                        Spacer(Modifier.height(6.dp))
                        Text("设备 ABI：${Build.SUPPORTED_ABIS.joinToString(", ")}。优先 arm64-v8a，否则 universal。", color = colors.tertiaryText, fontSize = 11.sp)
                        Spacer(Modifier.height(8.dp))
                        val checksumMissing = checksums == null
                        if (checksumMissing) InfoBanner("发布中缺少 SHA256SUMS.txt，无法校验摘要，禁止下载安装。", warning = true)
                        if (update.downloading) {
                            Spacer(Modifier.height(6.dp))
                            LinearProgressIndicator(progress = { update.progress }, modifier = Modifier.fillMaxWidth())
                        }
                        Spacer(Modifier.height(8.dp))
                        AppButton(if (update.downloading) "下载中…" else "下载并校验", {
                            val asset = selected
                            if (asset == null) { error = "请先选择安装包"; return@AppButton }
                            if (checksumMissing) { error = "缺少 SHA256SUMS.txt，已阻止下载"; return@AppButton }
                            error = null; message = "开始下载，完成后按 SHA-256 校验"
                            onDownload(asset.name, asset.downloadUrl, checksums!!.downloadUrl)
                        }, Modifier.fillMaxWidth(), enabled = !update.downloading && selected != null && !checksumMissing)
                        if (!update.verifyError.isNullOrBlank()) { Spacer(Modifier.height(6.dp)); InfoBanner(update.verifyError!!, warning = true) }
                        val path = update.downloadedPath
                        if (!path.isNullOrBlank()) {
                            Spacer(Modifier.height(8.dp))
                            InfoBanner("下载完成并通过 SHA-256 校验。安装前将再次核验包名、版本单调与签名证书。")
                            Spacer(Modifier.height(8.dp))
                            AppButton(if (installAllowed) "校验并安装" else "允许安装未知应用", {
                                if (!installAllowed) {
                                    runCatching { context.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                                    message = "授权后返回此页面继续安装"
                                    return@AppButton
                                }
                                onInstall(path) { ok, reason ->
                                    if (ok) { error = null; message = "APK 校验通过，正在打开系统安装器" }
                                    else error = reason ?: "APK 校验失败，已阻止安装"
                                }
                            }, Modifier.fillMaxWidth())
                        }
                        Spacer(Modifier.height(6.dp))
                        Text("校验失败、包名不符、版本不递增或签名不连续都会阻止安装；仅通过 FileProvider 临时读取单个已验证 APK。", color = colors.tertiaryText, fontSize = 11.sp)
                    }
                }
            } else if (update.error != null) {
                InfoBanner(update.error!!, warning = true)
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}

@Composable
private fun InfoRow(label: String, value: String) {
    val colors = AppTheme.colors
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
        Text(label, color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.weight(0.4f))
        Text(value, color = colors.onBackground, fontSize = 13.sp, modifier = Modifier.weight(0.6f))
    }
}

private fun formatBytes(bytes: Long): String = when {
    bytes <= 0 -> "大小未知"
    bytes < 1024 * 1024 -> "${bytes / 1024} KB"
    else -> "%.1f MB".format(bytes / (1024.0 * 1024.0))
}
