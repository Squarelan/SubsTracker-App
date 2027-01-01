package dev.sqdevs.substracker.feature.settings

import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.SectionCard
import dev.sqdevs.substracker.design.components.SwitchRow
import dev.sqdevs.substracker.design.glass.ScreenScaffold
import dev.sqdevs.substracker.design.glass.TopBarAction
import dev.sqdevs.substracker.design.glass.ShellChrome
import dev.sqdevs.substracker.design.theme.AppTheme

@Composable
fun AccountScreen(
    username: String,
    lockEnabled: Boolean,
    credentialAvailable: Boolean,
    lockToggleBusy: Boolean,
    chrome: ShellChrome,
    onBack: () -> Unit,
    onChangeCredentials: (username: String, newPassword: String, onDone: (Boolean, String?) -> Unit) -> Unit,
    onToggleLock: (Boolean) -> Unit,
) {
    val colors = AppTheme.colors
    val context = LocalContext.current
    var newUsername by remember { mutableStateOf("") }
    var newPassword by remember { mutableStateOf("") }
    var confirmPassword by remember { mutableStateOf("") }
    var showPassword by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }

    ScreenScaffold(
        title = "账号与应用锁", subtitle = null, collapse = 1f, largeTitle = false,
        glassEnabled = chrome.glassEnabled, reduceMotion = chrome.reduceMotion,
        showDock = false, navPrefs = chrome.prefs,
        onBack = onBack,
    ) { padding ->
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp).padding(top = padding.calculateTopPadding(), bottom = padding.calculateBottomPadding() + 24.dp),
        ) {
            SectionCard(title = "当前身份") {
                Text("已登录用户名：$username", color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Text("修改这里只会更新当前实例的服务端管理员账号；不会修改其他实例或设备。", color = colors.secondaryText, fontSize = 12.sp, modifier = Modifier.padding(top = 4.dp))
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "修改用户名 / 密码") {
                AppTextField(newUsername, { newUsername = it; error = null; message = null }, "新用户名（留空表示不修改）", Modifier.fillMaxWidth(), enabled = !busy)
                Spacer(Modifier.height(10.dp))
                AppTextField(newPassword, { newPassword = it; error = null; message = null }, "新密码（留空表示不修改）", Modifier.fillMaxWidth(), enabled = !busy, password = !showPassword,
                    trailing = {
                        Icon(if (showPassword) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility, "显示或隐藏新密码", tint = colors.secondaryText,
                            modifier = Modifier.clickable { showPassword = !showPassword }.padding(8.dp).size(20.dp))
                    })
                Spacer(Modifier.height(10.dp))
                AppTextField(confirmPassword, { confirmPassword = it; error = null; message = null }, "确认新密码", Modifier.fillMaxWidth(), enabled = !busy, password = !showPassword)
                if (!error.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); Text(error!!, color = colors.danger, fontSize = 12.sp) }
                if (!message.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); InfoBanner(message!!) }
                Spacer(Modifier.height(12.dp))
                AppButton(if (busy) "正在保存…" else "更新账号信息", {
                    error = null; message = null
                    if (newUsername.isBlank() && newPassword.isBlank()) { error = "请填写新用户名或新密码"; return@AppButton }
                    if (newPassword.isNotBlank() && newPassword != confirmPassword) { error = "两次输入的新密码不一致"; return@AppButton }
                    if (newPassword.isNotBlank() && newPassword.length < 8) { error = "新密码至少 8 位（建议包含字母、数字与符号）"; return@AppButton }
                    busy = true
                    onChangeCredentials(newUsername, newPassword) { ok, msg ->
                        busy = false
                        if (ok) { newUsername = ""; newPassword = ""; confirmPassword = ""; message = msg ?: "账号信息已更新" }
                        else error = msg ?: "更新账号信息失败"
                    }
                }, Modifier.fillMaxWidth(), enabled = !busy)
                Spacer(Modifier.height(8.dp))
                Text("改密/改用户名成功后，服务端可能轮换登录令牌；新令牌会原子替换本机会话，旧令牌的迟到 401 不会清掉新会话。", color = colors.tertiaryText, fontSize = 11.sp)
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "应用锁") {
                SwitchRow(
                    "启用 SubsTracker 应用锁",
                    "冷启动自动弹系统身份验证；进入后台严格超过 5000ms 后重锁一次（4999/5000ms 不锁）。",
                    lockEnabled, { onToggleLock(it) }, enabled = !lockToggleBusy && credentialAvailable,
                )
                if (lockToggleBusy) Text("等待系统身份验证…", color = colors.secondaryText, fontSize = 12.sp)
                if (!credentialAvailable) {
                    Spacer(Modifier.height(8.dp))
                    InfoBanner("设备未配置生物识别或锁屏凭据，应用锁不可用。请先到系统设置中配置。", warning = true)
                    Spacer(Modifier.height(8.dp))
                    AppButton("打开系统安全设置", {
                        runCatching { context.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                    }, Modifier.fillMaxWidth(), secondary = true)
                }
                Spacer(Modifier.height(8.dp))
                Text("• 开启或关闭应用锁都需要先通过系统身份验证，取消则开关不变。\n• 无论锁是否开启，进入后台或失焦时窗口立即加 FLAG_SECURE 并显示不透明隐私遮罩。\n• 验证失败/取消后停留锁屏，可手动重试或安全退出到登录；不会循环自动弹窗。", color = colors.secondaryText, fontSize = 12.sp, lineHeight = 18.sp)
            }
            Spacer(Modifier.height(14.dp))
            SectionCard(title = "锁定策略") {
                Text("重锁阈值：5000ms（严格大于）", color = colors.onBackground, fontSize = 13.sp)
                Text("锁定时机：冷启动、后台返回、切服/退出后废弃旧验证结果；系统权限与旋转不触发重锁。", color = colors.secondaryText, fontSize = 12.sp)
                Text("隐私保护：锁定时清空快照内容，不含金额、订阅名、实例或令牌。", color = colors.secondaryText, fontSize = 12.sp)
            }
            Spacer(Modifier.height(20.dp))
        }
    }
}
