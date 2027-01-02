package dev.sqdevs.substracker.domain.port

import dev.sqdevs.substracker.domain.model.AppUpdateInfo
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.NotifyLogsPage
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.RestoreResult
import dev.sqdevs.substracker.domain.model.SafeConfig
import dev.sqdevs.substracker.domain.model.SchedulerLogEntry
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionHistoryPage
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import kotlinx.serialization.json.JsonObject

sealed interface ApiResult<out T> {
    data class Success<T>(val value: T) : ApiResult<T>
    data object Unauthenticated : ApiResult<Nothing>
    data object Forbidden : ApiResult<Nothing>
    data class Invalid(val field: String? = null, val message: String) : ApiResult<Nothing>
    data class Conflict(val message: String, val payload: JsonObject? = null) : ApiResult<Nothing>
    data object Unsupported : ApiResult<Nothing>
    data object Offline : ApiResult<Nothing>
    data class UnknownWrite(val message: String) : ApiResult<Nothing>
    data class ProtocolError(val message: String) : ApiResult<Nothing>
    data class Failure(val message: String, val status: Int? = null) : ApiResult<Nothing>
}

inline fun <T> ApiResult<T>.onSuccess(block: (T) -> Unit): ApiResult<T> {
    if (this is ApiResult.Success) block(value)
    return this
}

fun ApiResult<*>.messageOrNull(): String? = when (this) {
    is ApiResult.Invalid -> message
    is ApiResult.Conflict -> message
    is ApiResult.UnknownWrite -> message
    is ApiResult.ProtocolError -> message
    is ApiResult.Failure -> message
    else -> null
}

interface AuthApi {
    suspend fun login(baseUrl: String, username: String, password: String): ApiResult<AuthSession>
    suspend fun logout(serverId: String)
    suspend fun checkVersion(serverId: String): ApiResult<String>
}

interface BootstrapApi {
    suspend fun fetchBootstrap(serverId: String): ApiResult<BootstrapData>
    suspend fun cached(serverId: String): BootstrapData?
    suspend fun saveCache(serverId: String, data: BootstrapData)
}

interface SubscriptionApi {
    suspend fun list(serverId: String): ApiResult<List<Subscription>>
    suspend fun get(serverId: String, id: String): ApiResult<Subscription>
    suspend fun create(serverId: String, payload: JsonObject): ApiResult<Subscription>
    suspend fun update(serverId: String, id: String, payload: JsonObject): ApiResult<Subscription>
    suspend fun delete(serverId: String, id: String): ApiResult<Unit>
    suspend fun history(serverId: String, state: String, cursor: String?, query: String?, limit: Int = 30): ApiResult<SubscriptionHistoryPage>
    suspend fun restore(serverId: String, id: String, expectedRevision: Int, mutationId: String): ApiResult<Subscription>
    suspend fun renew(serverId: String, id: String, paymentDate: String?, amount: Double?, periodMultiplier: Int, note: String?): ApiResult<Subscription>
    suspend fun toggleStatus(serverId: String, id: String, isActive: Boolean, deleteConfirmed: Boolean = false): ApiResult<Unit>
    suspend fun testNotify(serverId: String, id: String): ApiResult<String>
    suspend fun acknowledgeRule(serverId: String, subId: String, ruleId: String): ApiResult<Unit>
    suspend fun getReminders(serverId: String, subId: String): ApiResult<List<ReminderRule>>
    suspend fun applyPresetReminders(serverId: String, subId: String): ApiResult<Unit>
    suspend fun replaceReminders(serverId: String, subId: String, rules: List<ReminderRule>): ApiResult<List<ReminderRule>>
    suspend fun updateReminderRule(serverId: String, subId: String, ruleId: String, payload: JsonObject): ApiResult<ReminderRule>
    suspend fun deleteReminderRule(serverId: String, subId: String, ruleId: String): ApiResult<Unit>
    suspend fun createCategory(serverId: String, name: String): ApiResult<Unit>
    suspend fun updatePayment(serverId: String, subId: String, paymentId: String, payload: JsonObject): ApiResult<Unit>
    suspend fun deletePayment(serverId: String, subId: String, paymentId: String): ApiResult<Unit>
    suspend fun getIcon(serverId: String, subId: String): ApiResult<SubscriptionIconState>
    suspend fun putIcon(serverId: String, subId: String, expectedRevision: Int, mutationId: String, icon: SubscriptionIconPreference): ApiResult<SubscriptionIconState>
}

interface ConfigApi {
    suspend fun fetchConfig(serverId: String): ApiResult<SafeConfig>
    suspend fun update(serverId: String, payload: JsonObject): ApiResult<AuthSession?>
    suspend fun testChannel(serverId: String, type: String, overrides: Map<String, Any?> = emptyMap()): ApiResult<String>
    suspend fun exportBackup(serverId: String, includeSecrets: Boolean): ApiResult<String>
    suspend fun importBackup(serverId: String, backup: JsonObject, mode: String, includeSecrets: Boolean): ApiResult<RestoreResult>
}

interface DashboardApi {
    suspend fun fetchDashboard(serverId: String): ApiResult<DashboardStats>
}

interface LogsApi {
    suspend fun notifyLogs(serverId: String, subId: String?, channel: String?, status: String?, limit: Int, cursor: String?): ApiResult<NotifyLogsPage>
    suspend fun schedulerLogs(serverId: String, limit: Int): ApiResult<List<SchedulerLogEntry>>
}

interface UpdateGateway {
    suspend fun checkForUpdate(currentVersion: String): ApiResult<AppUpdateInfo>
}

enum class SessionPersistStage {
    NONE,
    LOAD_KEYSTORE,
    GET_KEY,
    GENERATE_KEY,
    ENCRYPT,
    PREFS_COMMIT,
    PREFS_READBACK,
    DECRYPT,
    JSON_DECODE,
    TOKEN_VERIFY,
}

data class SessionPersistDiagnostic(
    val stage: SessionPersistStage,
    val exceptionClass: String? = null,
    val recoveredWithAlias: String? = null,
    val timestampMs: Long = 0L,
) {
    /** Strictly redacted code: stage + exception class only, never messages/tokens/URLs. */
    fun safeCode(): String = buildString {
        append(stage.name)
        if (!exceptionClass.isNullOrBlank()) {
            append(':')
            append(exceptionClass)
        }
        if (!recoveredWithAlias.isNullOrBlank()) {
            append("(recovered:")
            append(recoveredWithAlias)
            append(')')
        }
    }
}

interface SessionStore {
    suspend fun readSession(serverId: String): AuthSession?
    suspend fun saveSession(serverId: String, session: AuthSession): Boolean
    suspend fun clearSession(serverId: String)
    fun lastDiagnostic(): SessionPersistDiagnostic? = null
}

interface ProfileStore {
    suspend fun profiles(): List<ServerProfile>
    suspend fun activeServerId(): String?
    suspend fun upsertProfile(profile: ServerProfile)
    suspend fun setActive(serverId: String?)
    suspend fun removeProfile(serverId: String)
}

interface SettingsStore {
    suspend fun loadString(key: String): String?
    suspend fun saveString(key: String, value: String)
    suspend fun loadBoolean(key: String, default: Boolean): Boolean
    suspend fun saveBoolean(key: String, value: Boolean)
}

data class LockPolicy(
    val lockEnabled: Boolean = false,
    val lockAfterMs: Long = 5000L,
    val credentialAvailable: Boolean = false,
)

interface LockPreferences {
    suspend fun read(): LockPolicy
    suspend fun setEnabled(enabled: Boolean)
}

interface BiometricGateway {
    fun canAuthenticate(): Boolean
    fun authenticate(title: String, subtitle: String, onResult: (Boolean, String?) -> Unit)
}

interface SchedulerGateway {
    /** Invalidates pending local alarms immediately (logout/switch profile/removal). */
    suspend fun clearPlan() {}
    suspend fun reconcile(): SchedulerStatus
    suspend fun requestPermissionsState(): PermissionState
    fun openNotificationSettings()
    fun openExactAlarmSettings()
    fun openBatterySettings()
    fun sendTestNotification()
}

data class SchedulerStatus(val planned: Int = 0, val scheduled: Int = 0, val failed: Int = 0, val lastRun: String? = null)
data class PermissionState(val notifications: Boolean = false, val exactAlarm: Boolean = false, val batteryUnrestricted: Boolean = false)

interface WidgetGateway {
    suspend fun update(snapshot: dev.sqdevs.substracker.domain.logic.WidgetSnapshot)
    suspend fun clear(serverId: String? = null)
}

interface BackupDocumentGateway {
    suspend fun createDocument(fileName: String, content: String): Boolean
    suspend fun openDocument(): Pair<String, String>?
}

interface UpdateDownloadGateway {
    suspend fun fetchText(url: String): ApiResult<String>
    suspend fun downloadAndVerify(assetName: String, url: String, expectedSha256: String): ApiResult<String>
    fun installApk(path: String)
}

interface PrivacyOverlayController {
    fun setLocked(locked: Boolean)
}

interface AppEventBus {
    fun emit(event: AppEvent)
    suspend fun events(): kotlinx.coroutines.flow.Flow<AppEvent>
}

sealed interface AppEvent {
    data class DeepLink(val uri: String) : AppEvent
    data object SessionExpired : AppEvent
    data object NetworkAvailable : AppEvent
}
