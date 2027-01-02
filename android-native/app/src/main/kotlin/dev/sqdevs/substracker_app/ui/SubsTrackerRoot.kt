package dev.sqdevs.substracker_app.ui

import android.app.Activity
import android.content.Context
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import dev.sqdevs.substracker.design.components.AppDialog
import dev.sqdevs.substracker.design.components.BrandMark
import dev.sqdevs.substracker.design.components.SnackbarBanner
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.design.theme.LocalUiExperienceMode
import dev.sqdevs.substracker.design.theme.SubsTrackerTheme
import dev.sqdevs.substracker.design.theme.UiExperienceMode
import dev.sqdevs.substracker_app.BuildConfig
import dev.sqdevs.substracker_app.platform.StartupThemeCache
import dev.sqdevs.substracker.feature.auth.AppLockScreen
import dev.sqdevs.substracker.feature.auth.LoginScreen
import dev.sqdevs.substracker.feature.auth.StartupBrandScreen
import top.yukonga.miuix.kmp.basic.Scaffold
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker_app.AppStartupGate
import dev.sqdevs.substracker_app.AppUiState
import dev.sqdevs.substracker_app.displayName
import dev.sqdevs.substracker_app.AppViewModel
import dev.sqdevs.substracker_app.LockReason
import dev.sqdevs.substracker_app.LoginPrefill
import dev.sqdevs.substracker_app.SubsTrackerApplication
import dev.sqdevs.substracker_app.StartupPhase

private data class ParsedDeepLink(val host: String, val subscriptionId: String?, val localNotify: Boolean, val serverId: String?)

private fun validLinkId(raw: String, maxLength: Int = 128): Boolean {
    if (raw.isEmpty() || raw.length > maxLength) return false
    return raw.none { it.isISOControl() || it == '/' || it == '\\' }
}

private fun parseDeepLink(uri: String): ParsedDeepLink? {
    if (uri.length > 2048 || !uri.startsWith("substracker://", true)) return null
    val parsed = runCatching { Uri.parse(uri) }.getOrNull() ?: return null
    if (!parsed.scheme.equals("substracker", true)) return null
    val host = parsed.host?.lowercase() ?: return null
    val segments = parsed.pathSegments ?: emptyList()
    val serverId = parsed.getQueryParameter("serverId")?.takeIf { validLinkId(it, 128) }
    return when (host) {
        "sub" -> {
            val id = segments.singleOrNull()?.takeIf { validLinkId(it) } ?: return null
            ParsedDeepLink("sub", id, false, serverId)
        }
        "dashboard" -> if (segments.isEmpty()) ParsedDeepLink("dashboard", null, false, serverId) else null
        "logs" -> if (segments.isEmpty()) ParsedDeepLink("logs", null, false, serverId) else null
        "settings" -> when {
            segments.isEmpty() -> ParsedDeepLink("settings", null, false, serverId)
            segments == listOf("local-notify") -> ParsedDeepLink("settings", null, true, serverId)
            else -> null
        }
        else -> null
    }
}

@Composable
fun SubsTrackerRoot() {
    val context = LocalContext.current
    val app = context.applicationContext as SubsTrackerApplication
    val vm: AppViewModel = viewModel(factory = object : ViewModelProvider.Factory {
        @Suppress("UNCHECKED_CAST")
        override fun <T : ViewModel> create(modelClass: Class<T>): T = AppViewModel(app) as T
    })
    val state by vm.state.collectAsStateWithLifecycle()
    val nav = remember { AppNavigator() }
    val stateHolder = rememberSaveableStateHolder()
    var deepLinkConfirm by remember { mutableStateOf<Pair<ParsedDeepLink, String>?>(null) }

    val fallbackMode = remember { StartupThemeCache.readMode(context) ?: "system" }
    val fallbackPreset = remember { dev.sqdevs.substracker.design.theme.AppThemePreset.fromId(StartupThemeCache.readPreset(context)) }
    val bootFrame = state.lockBootShield || state.phase == StartupPhase.LOADING
    val experienceMode = if (BuildConfig.IOS_PARITY) UiExperienceMode.IOS_PARITY else UiExperienceMode.NATIVE
    androidx.compose.runtime.CompositionLocalProvider(LocalUiExperienceMode provides experienceMode) {
    SubsTrackerTheme(if (bootFrame) fallbackPreset else state.themePreset, if (bootFrame) fallbackMode else state.themeMode) {
        val dark = AppTheme.isDark
        val view = LocalView.current
        SideEffect {
            val window = runCatching { (context as? Activity)?.window }.getOrNull() ?: return@SideEffect
            val controller = WindowCompat.getInsetsController(window, view)
            controller.isAppearanceLightStatusBars = !dark
            controller.isAppearanceLightNavigationBars = !dark
        }
        LaunchedEffect(state.lockBootShield, state.phase) {
            if (!state.lockBootShield) {
                withFrameNanos { }
                AppStartupGate.contentReady = true
            }
        }
        LaunchedEffect(state.activeServerId) { nav.reset() }
        LaunchedEffect(state.migrationNotice) {
            state.migrationNotice?.let { vm.showSnackbar(it); vm.clearMigrationNotice() }
        }
        LaunchedEffect(state.phase, state.hasSession, state.activeServerId, state.isLocked) {
            if (state.phase == StartupPhase.READY && state.hasSession && !state.isLocked && !state.loginVisible) {
                vm.checkForUpdate(false)
            }
        }
        LaunchedEffect(state.isLocked, state.lockReason, state.authenticating, state.lockMessage) {
            if (state.isLocked && (state.lockReason == LockReason.COLD_START || state.lockReason == LockReason.BACKGROUND) &&
                !state.authenticating && state.lockMessage == null) {
                vm.authenticate()
            }
        }
        LaunchedEffect(state.pendingDeepLink, state.isLocked, state.phase, state.hasSession, state.loginVisible, state.activeServerId, state.profiles) {
            val raw = state.pendingDeepLink ?: return@LaunchedEffect
            if (state.isLocked || state.phase != StartupPhase.READY || state.loginVisible || !state.hasSession) return@LaunchedEffect
            val parsed = parseDeepLink(raw)
            if (parsed == null) {
                vm.consumeDeepLink(); vm.showSnackbar("链接无效或不受支持")
                return@LaunchedEffect
            }
            if (parsed.serverId != null && parsed.serverId != state.activeServerId) {
                if (state.profiles.none { it.id == parsed.serverId }) {
                    vm.consumeDeepLink(); vm.showSnackbar("链接指向未知实例，已取消")
                    return@LaunchedEffect
                }
                if (deepLinkConfirm == null) deepLinkConfirm = parsed to raw
                return@LaunchedEffect
            }
            val ok = nav.navigateDeepLink(parsed.host, parsed.subscriptionId, parsed.localNotify)
            vm.consumeDeepLink()
            if (!ok) vm.showSnackbar("链接目标无效，已取消")
        }

        BackHandler(enabled = state.phase == StartupPhase.READY && !state.isLocked && !state.loginVisible) {
            when {
                nav.pop() -> Unit
                nav.backFromHiddenTab() -> Unit
                else -> Unit
            }
        }

        Scaffold(
            modifier = Modifier.fillMaxSize(),
            containerColor = Color.Transparent,
            contentWindowInsets = WindowInsets(0, 0, 0, 0),
        ) { _ ->
        Box(Modifier.fillMaxSize().background(AppTheme.colors.background)) {
            when {
                state.lockBootShield -> StartupBrandScreen()
                state.isLocked -> {
                    val canCancel = state.lockReason == LockReason.ENABLE_LOCK || state.lockReason == LockReason.DISABLE_LOCK
                    AppLockScreen(
                        reasonLabel = when (state.lockReason) {
                            LockReason.COLD_START -> "冷启动保护 · 请先验证身份再显示订阅数据"
                            LockReason.BACKGROUND -> "已离开应用超过 5 秒 · 已重新锁定"
                            LockReason.ENABLE_LOCK -> "开启应用锁前需要验证当前身份"
                            LockReason.DISABLE_LOCK -> "关闭应用锁前需要验证当前身份"
                            null -> "请验证身份"
                        },
                        message = state.lockMessage,
                        authenticating = state.authenticating,
                        canCancel = canCancel,
                        onAuthenticate = { vm.authenticate() },
                        onCancel = { vm.cancelLockPrompt() },
                        onExitToLogin = { vm.exitToLoginFromLock() },
                    )
                }
                state.phase == StartupPhase.LOADING -> StartupBrandScreen("正在恢复本机会话…")
                state.phase == StartupPhase.NEED_LOGIN || state.loginVisible -> {
                    val prefill = state.loginPrefill
                    LoginScreen(
                        profiles = state.profiles,
                        prefillName = prefill?.name ?: "",
                        prefillBaseUrl = prefill?.baseUrl ?: "",
                        prefillUsername = prefill?.username ?: "",
                        busy = state.loginBusy,
                        error = state.loginError,
                        canCancel = state.hasSession || (state.phase == StartupPhase.READY && state.bootstrap != null),
                        hasOfflineCache = state.bootstrap != null && !state.hasSession && !state.lockPolicy.lockEnabled,
                        editingProfileId = prefill?.editingProfileId,
                        onLogin = { name, base, user, pass, editingId -> vm.login(name, base, user, pass, editingId) },
                        onCancel = { vm.hideLogin() },
                        onSwitchProfile = { p -> vm.switchServer(p.id) },
                        onEditProfile = { p -> vm.showLogin(LoginPrefill(p.id, p.name, p.baseUrl, p.username, true, true)) },
                        onRemoveProfile = { p -> vm.removeProfile(p.id) },
                        onRenameProfile = { id, name -> vm.updateProfileName(id, name) { _, _ -> vm.hideLogin() } },
                        onOfflineCache = { vm.useOfflineCache() },
                        qaActionLabel = QaFeatureEntry.loginButtonLabel,
                        onQaAction = if (QaFeatureEntry.isAvailable) {
                            { QaFeatureEntry.openComparison(context, state.lastSessionDiagnostic) }
                        } else null,
                    )
                }
                else -> MainShell(state, vm, nav, stateHolder)
            }
            if (state.appBackgrounded && !state.isLocked && !state.lockBootShield) {
                Box(Modifier.fillMaxSize().background(AppTheme.colors.background), contentAlignment = Alignment.Center) {
                    BrandMark(84.dp)
                }
            }
            SnackbarBanner(
                message = state.snackbar,
                modifier = Modifier.align(Alignment.BottomCenter).padding(horizontal = 16.dp, vertical = 96.dp),
            )
        }
        }

        deepLinkConfirm?.let { (parsed, raw) ->
            val target = state.profiles.firstOrNull { it.id == parsed.serverId }
            AppDialog(
                show = true, title = "切换到另一个实例？",
                summary = "链接目标属于实例「${target?.name ?: parsed.serverId}」(${target?.baseUrl ?: "未知地址"})，当前实例为「${state.displayName()}」。切换前请确认当前草稿已保存。",
                confirmText = "切换并打开", dismissText = "留在此实例",
                onConfirm = {
                    deepLinkConfirm = null
                    parsed.serverId?.let { vm.switchServer(it) }
                },
                onDismiss = {
                    deepLinkConfirm = null
                    vm.consumeDeepLink()
                },
            )
        }
    }
    }
}

@Composable
fun PrivacyCover() {
    val colors = AppTheme.colors
    Box(Modifier.fillMaxSize().background(colors.background), contentAlignment = Alignment.Center) {
        BrandMark(84.dp)
    }
}
