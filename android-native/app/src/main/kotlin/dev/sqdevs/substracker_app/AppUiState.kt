package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.UpdateUiState
import dev.sqdevs.substracker.domain.port.LockPolicy
import dev.sqdevs.substracker.domain.port.PermissionState

enum class StartupPhase { LOADING, NEED_LOGIN, READY }

enum class LockReason { COLD_START, BACKGROUND, ENABLE_LOCK, DISABLE_LOCK }

data class LoginPrefill(
    val editingProfileId: String? = null,
    val name: String = "",
    val baseUrl: String = "",
    val username: String = "",
    val requiresPasswordForEdit: Boolean = false,
    val requireNewPassword: Boolean = true,
)

data class AppUiState(
    val phase: StartupPhase = StartupPhase.LOADING,
    val profiles: List<ServerProfile> = emptyList(),
    val activeServerId: String? = null,
    val hasSession: Boolean = false,
    val bootstrap: BootstrapData? = null,
    val dashboard: DashboardStats? = null,
    val dashboardLoading: Boolean = false,
    val dashboardError: String? = null,
    val syncing: Boolean = false,
    val syncError: String? = null,
    val offline: Boolean = false,
    val lastSyncAt: Long? = null,
    val serverVersion: String? = null,
    val loginPrefill: LoginPrefill? = null,
    val loginBusy: Boolean = false,
    val loginError: String? = null,
    val loginVisible: Boolean = false,
    val lockPolicy: LockPolicy = LockPolicy(),
    val isLocked: Boolean = false,
    val lockBootShield: Boolean = true,
    val lockReason: LockReason? = null,
    val authenticating: Boolean = false,
    val lockMessage: String? = null,
    val appBackgrounded: Boolean = false,
    val themePreset: AppThemePreset = AppThemePreset.VERCEL_BLACK,
    val themeMode: String = "system",
    val glassEnabled: Boolean = true,
    val reduceMotion: Boolean = false,
    val navPrefs: NavigationPreferences = NavigationPreferences.DEFAULT,
    val savedNavPreset: NavigationPreferences? = null,
    val savedNavPresetName: String? = null,
    val snackbar: String? = null,
    val pendingDeepLink: String? = null,
    val migrationNotice: String? = null,
    val update: UpdateUiState = UpdateUiState(),
    val permissionState: PermissionState = PermissionState(),
    val schedulerStatus: dev.sqdevs.substracker.domain.port.SchedulerStatus = dev.sqdevs.substracker.domain.port.SchedulerStatus(),
    val configRevision: Int = 0,
    val pendingIcons: Map<String, dev.sqdevs.substracker.domain.model.SubscriptionIconPreference> = emptyMap(),
    val iconConflicts: Map<String, dev.sqdevs.substracker.domain.model.SubscriptionIconState> = emptyMap(),
    val lockToggleBusy: Boolean = false,
    val lastSessionDiagnostic: String? = null,
)

fun AppUiState.activeProfile(): ServerProfile? = profiles.firstOrNull { it.id == activeServerId }
fun AppUiState.displayName(): String = activeProfile()?.name?.takeIf { it.isNotBlank() } ?: "SubsTracker"
