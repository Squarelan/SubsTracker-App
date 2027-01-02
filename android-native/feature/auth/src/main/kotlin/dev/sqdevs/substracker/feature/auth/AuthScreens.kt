package dev.sqdevs.substracker.feature.auth

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalDensity
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Edit
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.Icon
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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.sqdevs.substracker.design.components.AppButton
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.AppSheet
import dev.sqdevs.substracker.design.components.AppTextField
import dev.sqdevs.substracker.design.components.BrandMark
import dev.sqdevs.substracker.design.components.ErrorBanner
import dev.sqdevs.substracker.design.components.InfoBanner
import dev.sqdevs.substracker.design.components.Pill
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.model.ServerProfile

@Composable
fun StartupBrandScreen(message: String? = null) {
    val colors = AppTheme.colors
    Box(Modifier.fillMaxSize().background(colors.background), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            BrandMark(84.dp)
            Spacer(Modifier.height(16.dp))
            Text("SubsTracker", color = colors.onBackground, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            if (message != null) {
                Spacer(Modifier.height(8.dp))
                Text(message, color = colors.secondaryText, fontSize = 13.sp)
            }
        }
    }
}

@Composable
fun AppLockScreen(
    reasonLabel: String,
    message: String?,
    authenticating: Boolean,
    canCancel: Boolean,
    onAuthenticate: () -> Unit,
    onCancel: () -> Unit,
    onExitToLogin: () -> Unit,
) {
    val colors = AppTheme.colors
    Box(
        Modifier.fillMaxSize().background(colors.background)
            .windowInsetsPadding(WindowInsets.statusBars)
            .windowInsetsPadding(WindowInsets.navigationBars),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            BrandMark(84.dp)
            Spacer(Modifier.height(20.dp))
            Text("SubsTracker 已锁定", color = colors.onBackground, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(6.dp))
            Text(reasonLabel, color = colors.secondaryText, fontSize = 14.sp)
            if (!message.isNullOrBlank()) {
                Spacer(Modifier.height(10.dp))
                InfoBanner(message, warning = true)
            }
            Spacer(Modifier.height(24.dp))
            AppButton(
                if (authenticating) "验证中…" else "验证身份",
                onAuthenticate,
                Modifier.fillMaxWidth(),
                enabled = !authenticating,
            )
            Spacer(Modifier.height(10.dp))
            if (canCancel) {
                AppButton("取消", onCancel, Modifier.fillMaxWidth(), secondary = true)
            } else {
                AppButton("退出到登录", onExitToLogin, Modifier.fillMaxWidth(), secondary = true)
            }
            Spacer(Modifier.height(20.dp))
            Text("身份验证由 Android 系统提供，支持生物识别或设备锁屏凭据", color = colors.tertiaryText, fontSize = 12.sp)
        }
    }
}

@Composable
fun LoginScreen(
    profiles: List<ServerProfile>,
    prefillName: String,
    prefillBaseUrl: String,
    prefillUsername: String,
    busy: Boolean,
    error: String?,
    canCancel: Boolean,
    hasOfflineCache: Boolean,
    editingProfileId: String?,
    onLogin: (name: String, baseUrl: String, username: String, password: String, editingProfileId: String?) -> Unit,
    onCancel: () -> Unit,
    onSwitchProfile: (ServerProfile) -> Unit,
    onEditProfile: (ServerProfile) -> Unit,
    onRemoveProfile: (ServerProfile) -> Unit,
    onRenameProfile: (profileId: String, name: String) -> Unit,
    onOfflineCache: () -> Unit,
    qaActionLabel: String? = null,
    onQaAction: (() -> Unit)? = null,
) {
    val colors = AppTheme.colors
    val focus = LocalFocusManager.current
    var name by remember(prefillBaseUrl, prefillUsername, editingProfileId) { mutableStateOf(prefillName) }
    var baseUrl by remember(prefillBaseUrl, prefillUsername, editingProfileId) { mutableStateOf(prefillBaseUrl) }
    var username by remember(prefillBaseUrl, prefillUsername, editingProfileId) { mutableStateOf(prefillUsername) }
    var password by remember { mutableStateOf("") }
    var showPassword by remember { mutableStateOf(false) }
    var showServers by remember { mutableStateOf(false) }
    var editTarget by remember { mutableStateOf<ServerProfile?>(null) }
    var removeTarget by remember { mutableStateOf<ServerProfile?>(null) }
    var localError by remember { mutableStateOf<String?>(null) }
    val editTargetProfile = editingProfileId?.let { id -> profiles.firstOrNull { it.id == id } }
    fun submit() {
        focus.clearFocus()
        if (baseUrl.isBlank()) { localError = "请输入服务器地址"; return }
        if (editTargetProfile != null) {
            val sameIdentity = ServerProfile.normalizeBaseUrl(baseUrl) == editTargetProfile.baseUrl && username.trim() == editTargetProfile.username
            // Same identity + empty password is an explicit rename (zero network). Any entered
            // password, or a changed address/username, is an authentication request.
            if (sameIdentity && password.isBlank()) {
                onRenameProfile(editTargetProfile.id, name)
                return
            }
            if (password.isBlank()) { localError = "修改地址或用户名必须输入新密码"; return }
            onLogin(name, baseUrl, username, password, editingProfileId)
            return
        }
        if (username.isBlank()) { localError = "请输入用户名"; return }
        if (password.isBlank()) { localError = "请输入密码"; return }
        onLogin(name, baseUrl, username, password, null)
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(colors.background), contentAlignment = Alignment.TopCenter) {
        val density = LocalDensity.current
        val isIosParity = LocalUiExperienceMode.current == UiExperienceMode.IOS_PARITY
        val largeFont = density.fontScale >= 1.5f
        val imeVisible = WindowInsets.ime.getBottom(density) > 0
        val compactBrand = maxHeight < 600.dp
        val hideSubtitle = compactBrand || imeVisible
        val maxFormW = if (isIosParity && largeFont) 520.dp else 480.dp
        val brandSizeDp = if (isIosParity) {
            animateDpAsState(
                targetValue = if (imeVisible) 40.dp else 56.dp,
                animationSpec = tween(240),
                label = "loginBrandSize",
            ).value
        } else {
            if (compactBrand) 48.dp else 76.dp
        }
        val subtitleAlpha = if (isIosParity) {
            animateFloatAsState(
                targetValue = if (hideSubtitle) 0f else 1f,
                animationSpec = tween(240),
                label = "loginSubAlpha",
            ).value
        } else {
            1f
        }
        val subtitleShift = if (isIosParity) {
            animateDpAsState(
                targetValue = if (hideSubtitle) (-5).dp else 0.dp,
                animationSpec = tween(240),
                label = "loginSubShift",
            ).value
        } else {
            0.dp
        }
        Column(
            Modifier.widthIn(max = maxFormW).fillMaxSize().verticalScroll(rememberScrollState()).imePadding()
                .windowInsetsPadding(WindowInsets.statusBars).windowInsetsPadding(WindowInsets.navigationBars)
                .padding(horizontal = 24.dp, vertical = 16.dp),
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                if (canCancel) {
                    Text("取消", color = colors.secondaryText, fontSize = 15.sp,
                        modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable(onClick = onCancel).padding(10.dp))
                }
                Spacer(Modifier.weight(1f))
                if (profiles.isNotEmpty()) {
                    Text("实例", color = colors.accent, fontSize = 14.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.clip(RoundedCornerShape(10.dp)).clickable { showServers = true }.padding(10.dp))
                }
            }
            Spacer(Modifier.height(16.dp))
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                BrandMark(brandSizeDp)
                Spacer(Modifier.height(if (compactBrand) 8.dp else 14.dp))
                Text(
                    if (editTargetProfile != null) "编辑实例" else "连接 SubsTracker",
                    color = colors.onBackground, fontSize = if (hideSubtitle) 20.sp else 24.sp, fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                )
                if (!hideSubtitle || isIosParity) {
                    Spacer(Modifier.height(4.dp))
                    Text(
                        if (editTargetProfile != null) "更新实例信息和登录凭据" else "登录到你的自托管订阅服务",
                        color = colors.secondaryText, fontSize = 13.sp, textAlign = TextAlign.Center,
                        modifier = Modifier.offset(y = subtitleShift).alpha(subtitleAlpha),
                    )
                }
            }
            Spacer(Modifier.height(if (hideSubtitle) 14.dp else 24.dp))
            AppTextField(baseUrl, { baseUrl = it; localError = null }, "服务器地址", Modifier.fillMaxWidth(),
                error = localError?.takeIf { baseUrl.isBlank() }, enabled = !busy,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Next))
            Spacer(Modifier.height(12.dp))
            AppTextField(name, { name = it }, "实例名称（可选）", Modifier.fillMaxWidth(), enabled = !busy,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next))
            Spacer(Modifier.height(12.dp))
            AppTextField(username, { username = it; localError = null }, "用户名", Modifier.fillMaxWidth(), enabled = !busy,
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next))
            Spacer(Modifier.height(12.dp))
            AppTextField(
                password, { password = it; localError = null }, "密码", Modifier.fillMaxWidth(), enabled = !busy,
                password = !showPassword,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { submit() }),
                trailing = {
                    Icon(
                        if (showPassword) Icons.Rounded.VisibilityOff else Icons.Rounded.Visibility,
                        if (showPassword) "隐藏密码" else "显示密码",
                        modifier = Modifier.clickable { showPassword = !showPassword }.padding(8.dp).size(20.dp),
                        tint = colors.secondaryText,
                    )
                },
            )
            val shownError = error ?: localError
            if (!shownError.isNullOrBlank()) {
                Spacer(Modifier.height(10.dp)); ErrorBanner(shownError)
            }
            Spacer(Modifier.height(18.dp))
            AppButton(if (busy) "正在登录…" else if (editTargetProfile != null && ServerProfile.normalizeBaseUrl(baseUrl) == editTargetProfile.baseUrl && username.trim() == editTargetProfile.username && password.isBlank()) "保存名称" else "登录", {
                submit()
            }, Modifier.fillMaxWidth(), enabled = !busy)
            if (hasOfflineCache) {
                Spacer(Modifier.height(10.dp))
                AppButton("离线查看上次缓存", onOfflineCache, Modifier.fillMaxWidth(), secondary = true)
            }
            if (!qaActionLabel.isNullOrBlank() && onQaAction != null) {
                Spacer(Modifier.height(10.dp))
                AppButton(qaActionLabel, onQaAction, Modifier.fillMaxWidth(), secondary = true)
            }
            Spacer(Modifier.height(24.dp))
            InfoBanner("密码仅用于本次登录并换取 Bearer Token，不会写入日志或缓存。服务器地址支持 HTTPS 子路径；HTTP 仅适用于隔离测试实例。")
            if (profiles.isNotEmpty()) {
                Spacer(Modifier.height(20.dp))
                Text("已保存实例", color = colors.secondaryText, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.height(8.dp))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    profiles.forEach { p ->
                        Row(
                            Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(colors.cardSurface)
                                .clickable { onSwitchProfile(p) }.padding(14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(p.name, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                val sub = if (p.name.trim().equals(p.baseUrl.trim(), ignoreCase = true)) p.username else "${p.baseUrl} · ${p.username}"
                                Text(sub, color = colors.secondaryText, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            Text("切换", color = colors.accent, fontSize = 13.sp)
                        }
                    }
                }
            }
            Spacer(Modifier.height(48.dp))
        }
    }

    if (showServers) {
        AppSheet(show = true, title = "服务器实例", onDismiss = { showServers = false }) {
            profiles.forEach { p ->
                Row(
                    Modifier.fillMaxWidth().padding(vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    BrandMark(32.dp)
                    Spacer(Modifier.width(10.dp))
                    Column(Modifier.weight(1f)) {
                        Text(p.name, color = colors.onBackground, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                        Text("${p.baseUrl} · ${p.username}", color = colors.secondaryText, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Icon(Icons.Rounded.Edit, "编辑", tint = colors.secondaryText, modifier = Modifier.clickable { showServers = false; editTarget = p }.padding(8.dp).size(20.dp))
                    Icon(Icons.Rounded.Delete, "移除", tint = colors.danger, modifier = Modifier.clickable { removeTarget = p }.padding(8.dp).size(20.dp))
                }
            }
            if (profiles.isEmpty()) Text("暂无已保存实例", color = colors.secondaryText)
            Spacer(Modifier.height(8.dp))
            AppButton("新增实例", { showServers = false; onCancel(); }, Modifier.fillMaxWidth(), secondary = true)
        }
    }

    editTarget?.let { target ->
        ServerEditDialog(
            profile = target,
            busy = busy,
            error = error,
            onDismiss = { editTarget = null },
            onSave = { name2, base2, user2, pass2 ->
                if (base2.trim().trimEnd('/') == target.baseUrl && user2.trim() == target.username) {
                    onRenameProfile(target.id, name2)
                    editTarget = null
                } else {
                    onLogin(name2, base2, user2, pass2, target.id)
                    editTarget = null
                }
            },
        )
    }
    removeTarget?.let { target ->
        AppDialog(
            show = true, title = "移除实例？", destructive = true, confirmText = "移除",
            summary = "将移除 ${target.name}（${target.baseUrl}）的本机数据、图标队列与提醒账本；服务端数据不会被删除。",
            onConfirm = { onRemoveProfile(target); removeTarget = null }, onDismiss = { removeTarget = null },
        )
    }
}

@Composable
private fun ServerEditDialog(
    profile: ServerProfile,
    busy: Boolean,
    error: String?,
    onDismiss: () -> Unit,
    onSave: (name: String, baseUrl: String, username: String, password: String) -> Unit,
) {
    val colors = AppTheme.colors
    var name by remember(profile.id) { mutableStateOf(profile.name) }
    var baseUrl by remember(profile.id) { mutableStateOf(profile.baseUrl) }
    var username by remember(profile.id) { mutableStateOf(profile.username) }
    var password by remember { mutableStateOf("") }
    val identityChanged = baseUrl.trim().trimEnd('/') != profile.baseUrl || username.trim() != profile.username
    AppDialog(
        show = true,
        title = "编辑实例",
        summary = "仅修改名称无需联网；修改地址或用户名必须输入密码重新登录，并建立新的身份分区。",
        confirmText = if (busy) "处理中…" else "保存",
        onConfirm = {
            if (identityChanged && password.isBlank()) return@AppDialog
            onSave(name, baseUrl, username, password)
        },
        onDismiss = onDismiss,
    ) {
        AppTextField(name, { name = it }, "实例名称", Modifier.fillMaxWidth(), enabled = !busy)
        Spacer(Modifier.height(10.dp))
        AppTextField(baseUrl, { baseUrl = it }, "服务器地址", Modifier.fillMaxWidth(), enabled = !busy)
        Spacer(Modifier.height(10.dp))
        AppTextField(username, { username = it }, "用户名", Modifier.fillMaxWidth(), enabled = !busy)
        if (identityChanged) {
            Spacer(Modifier.height(10.dp))
            AppTextField(password, { password = it }, "新密码（必填）", Modifier.fillMaxWidth(), enabled = !busy, password = true)
        }
        if (!error.isNullOrBlank()) { Spacer(Modifier.height(8.dp)); ErrorBanner(error) }
    }
}
