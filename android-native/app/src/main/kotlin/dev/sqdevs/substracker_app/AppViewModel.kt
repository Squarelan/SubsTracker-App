package dev.sqdevs.substracker_app

import android.app.Application
import android.os.SystemClock
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.db.IconOutboxEntity
import dev.sqdevs.substracker.data.db.MigrationRunEntity
import dev.sqdevs.substracker.data.db.ReminderLedgerEntity
import dev.sqdevs.substracker.design.theme.AppThemePreset
import dev.sqdevs.substracker.domain.logic.WidgetSnapshot
import dev.sqdevs.substracker.domain.logic.validateBackupJson
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.DashboardStats
import dev.sqdevs.substracker.domain.model.IconConflictException
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.NotifyLogsPage
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionHistoryPage
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import dev.sqdevs.substracker.domain.model.UpdateUiState
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.LockPolicy
import dev.sqdevs.substracker.domain.port.messageOrNull
import dev.sqdevs.substracker.domain.port.AppEvent
import dev.sqdevs.substracker.migration.LegacyMigrationReader
import dev.sqdevs.substracker.migration.LegacyReminderEntry
import dev.sqdevs.substracker_app.platform.IconOutboxScheduler
import dev.sqdevs.substracker_app.platform.StartupThemeCache
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.Instant
import java.util.UUID

class AppViewModel(application: Application) : AndroidViewModel(application) {
    private companion object { const val LEGACY_MIGRATION_TAG = "migration_v2" }
    private val graph = (application as SubsTrackerApplication).graph
    private val json = kotlinx.serialization.json.Json { ignoreUnknownKeys = true; coerceInputValues = true; encodeDefaults = true; explicitNulls = false }
    private val _state = MutableStateFlow(AppUiState())
    val state: StateFlow<AppUiState> = _state.asStateFlow()
    private var snackbarJob: Job? = null
    private var pendingLockToggle: Boolean? = null
    // Instance/session generation: every switch/login/logout/removal increments it so late
    // responses from an old server can never write state, caches, widgets or 401 handling.
    private var instanceEpoch = 0L
    private var refreshSeq = 0L
    private var dashboardSeq = 0L
    private val restoreMutations = mutableMapOf<String, String>()
    private fun bumpEpoch() { instanceEpoch++; refreshSeq++ }
    private fun isCurrent(serverId: String?, epoch: Long): Boolean =
        epoch == instanceEpoch && _state.value.activeServerId == serverId
    private fun isRefreshCurrent(serverId: String?, epoch: Long, seq: Long): Boolean =
        seq == refreshSeq && isCurrent(serverId, epoch)

    init {
        viewModelScope.launch {
            graph.lifecycleGuard.backgrounded.collect { bg -> _state.update { it.copy(appBackgrounded = bg) } }
        }
        viewModelScope.launch {
            graph.lifecycleGuard.relockTicks.collect {
                val s = _state.value
                if (s.lockPolicy.lockEnabled && s.hasSession) lock(LockReason.BACKGROUND)
            }
        }
        viewModelScope.launch {
            graph.deepLinks.collect { uri -> handleDeepLink(uri) }
        }
        viewModelScope.launch {
            graph.networkAvailable.collect {
                val s = _state.value
                if (s.hasSession && s.activeServerId != null) flushIconOutbox()
            }
        }
        viewModelScope.launch { startup() }
    }

    private suspend fun startup() {
        // Legacy import must complete before reading lock/theme/navigation preferences so the
        // first unlocked frame already reflects migrated lock policy and privacy settings.
        // lockBootShield stays true through this entire window.
        runCatching { runLegacyMigration() }

        val themePreset = AppThemePreset.fromId(graph.settings.loadString("subs_theme_preset"))
        val themeMode = graph.settings.loadString("subs_theme_mode") ?: "system"
        StartupThemeCache.save(getApplication(), themeMode, themePreset.id)
        val glassEnabled = graph.settings.loadBoolean("subs_theme_glass", true)
        val reduceMotion = graph.settings.loadBoolean("subs_reduce_motion", false)
        val navRaw = graph.settings.loadString("subs_navigation_v1")
        val navPrefs = NavigationPreferences.decode(navRaw)
        val savedRaw = graph.settings.loadString("subs_navigation_saved_preset_v1")
        val savedPreset = if (savedRaw.isNullOrBlank()) null else NavigationPreferences.decode(savedRaw)
        val savedPresetName = graph.settings.loadString("subs_navigation_saved_preset_name")
        val ignoredUpdate = graph.settings.loadString("subs_ignored_update_version")
        val lockEnabled = graph.settings.loadBoolean("subs_biometric_lock_enabled", false)
        graph.lifecycleGuard.setLockEnabled(lockEnabled)
        _state.update {
            it.copy(themePreset = themePreset, themeMode = themeMode, glassEnabled = glassEnabled, reduceMotion = reduceMotion,
                navPrefs = navPrefs, savedNavPreset = savedPreset, savedNavPresetName = savedPresetName,
                update = it.update.copy(ignoredVersion = ignoredUpdate),
                lockPolicy = LockPolicy(lockEnabled, 5000L, graph.biometric.canAuthenticate()))
        }

        var profiles = graph.profiles.profiles()
        var activeId = graph.profiles.activeServerId()?.takeIf { id -> profiles.any { it.id == id } }
        if (activeId == null && profiles.isNotEmpty()) {
            activeId = profiles.first().id
            graph.profiles.setActive(activeId)
        }
        val session = activeId?.let { graph.sessions.readSession(it) }
        val cached = activeId?.let { graph.http.cached(it) }
        val pendingIcons = activeId?.let { serverId ->
            graph.dao.iconOutbox(serverId).mapNotNull { item ->
                runCatching {
                    item.subscriptionId to json.decodeFromString(SubscriptionIconPreference.serializer(), item.iconJson)
                }.getOrNull()
            }.toMap()
        } ?: emptyMap()
        val lockNow = session != null && lockEnabled
        _state.update {
            it.copy(
                profiles = profiles, activeServerId = activeId, hasSession = session != null,
                // Never surface cached account data for a locked profile without a usable credential.
                bootstrap = if (session == null && lockEnabled) null else cached,
                pendingIcons = pendingIcons,
                phase = if (session != null) StartupPhase.READY else StartupPhase.NEED_LOGIN,
                loginVisible = session == null,
                loginPrefill = profiles.firstOrNull { p -> p.id == activeId }?.let { p ->
                    LoginPrefill(p.id, p.name, p.baseUrl, p.username, false, false)
                },
                lockPolicy = it.lockPolicy.copy(lockEnabled = lockEnabled, credentialAvailable = graph.biometric.canAuthenticate()),
                lastSyncAt = cached?.let { graph.dao.cache(activeId ?: "", "bootstrap")?.updatedAt },
                lockBootShield = false, isLocked = lockNow,
                lockReason = if (lockNow) LockReason.COLD_START else null,
                authenticating = false, lockMessage = null,
            )
        }
        if (session == null) return
        if (lockNow) {
            updateWidgetAndSchedule()
        } else {
            refreshAll()
        }
    }

    private fun legacyLedgerKey(entry: LegacyReminderEntry): String? = when {
        !entry.onceKey.isNullOrBlank() -> "once:${entry.onceKey}"
        !entry.intervalKey.isNullOrBlank() -> "interval:${entry.intervalKey}"
        else -> null
    }

    private fun legacyLedgerTarget(entry: LegacyReminderEntry): Pair<String, String> {
        val raw = entry.onceKey ?: entry.intervalKey ?: return "legacy" to "legacy"
        val parts = raw.split('|')
        val subId = parts.getOrNull(1)?.takeIf { it.isNotBlank() } ?: "legacy"
        val ruleId = parts.getOrNull(2)?.takeIf { it.isNotBlank() } ?: "legacy"
        return subId to ruleId
    }

    private suspend fun runLegacyMigration() {
        val latest = graph.dao.latestMigration()
        if (latest?.state == "ACTIVE" && latest.notes.contains(LEGACY_MIGRATION_TAG)) return
        val snapshot = LegacyMigrationReader(getApplication()).inspect()
        val hasLegacy = snapshot.profiles.isNotEmpty() || snapshot.themeMode != null ||
            snapshot.navigationRaw != null || snapshot.cachedBootstrapByServer.isNotEmpty() ||
            snapshot.cachedDashboardByServer.isNotEmpty() || snapshot.pendingIconsByServer.isNotEmpty() ||
            snapshot.reminderLedgerByServer.isNotEmpty() || snapshot.widgetSnapshotRaw != null ||
            snapshot.updateIgnoredVersion != null || snapshot.localNotificationsEnabled != null ||
            snapshot.reminderSyncAt != null || snapshot.biometricLockEnabled != null
        if (!hasLegacy) return
        val warnings = snapshot.warnings.toMutableList()
        val id = "mig-" + UUID.randomUUID()
        val started = System.currentTimeMillis()
        graph.dao.putMigrationRun(MigrationRunEntity(id, "flutter_shared_preferences", "STAGED", snapshot.profiles.size, 0, warnings.joinToString("; "), started))
        if (snapshot.profiles.any { it.id.isBlank() || it.baseUrl.isBlank() }) {
            graph.dao.putMigrationRun(MigrationRunEntity(id, "flutter_shared_preferences", "FAILED", snapshot.profiles.size, 0, "staged data failed verification", started, System.currentTimeMillis()))
            return
        }
        graph.dao.putMigrationRun(MigrationRunEntity(id, "flutter_shared_preferences", "VERIFIED", snapshot.profiles.size, 0, warnings.joinToString("; "), started))

        val existing = graph.profiles.profiles().associateBy { it.id }
        snapshot.profiles.forEach { p -> if (!existing.containsKey(p.id)) graph.profiles.upsertProfile(p) }
        snapshot.cachedBootstrapByServer.forEach { (serverId, raw) ->
            val ts = snapshot.bootstrapTimestampsByServer[serverId] ?: System.currentTimeMillis()
            graph.dao.putCache(CacheEntity(serverId, "bootstrap", raw, ts))
        }
        snapshot.cachedDashboardByServer.forEach { (serverId, raw) ->
            val ts = snapshot.dashboardTimestampsByServer[serverId] ?: System.currentTimeMillis()
            graph.dao.putCache(CacheEntity(serverId, "dashboard", raw, ts))
        }
        val active = snapshot.activeServerId?.takeIf { id2 -> snapshot.profiles.any { it.id == id2 } } ?: snapshot.profiles.firstOrNull()?.id
        if (!active.isNullOrBlank()) graph.profiles.setActive(active)
        snapshot.themePreset?.let { graph.settings.saveString("subs_theme_preset", it) }
        snapshot.themeMode?.let { graph.settings.saveString("subs_theme_mode", it) }
        StartupThemeCache.save(getApplication(), snapshot.themeMode, snapshot.themePreset)
        snapshot.glassEnabled?.let { graph.settings.saveBoolean("subs_theme_glass", it) }
        snapshot.navigationRaw?.let { graph.settings.saveString("subs_navigation_v1", NavigationPreferences.decode(it).encode()) }
        snapshot.savedPresetRaw?.let { graph.settings.saveString("subs_navigation_saved_preset_v1", NavigationPreferences.decode(it).encode()) }
        snapshot.biometricLockEnabled?.let { graph.settings.saveBoolean("subs_biometric_lock_enabled", it) }
        snapshot.localNotificationsEnabled?.let { graph.settings.saveBoolean("subs_local_notifications_enabled", it) }
        snapshot.updateIgnoredVersion?.let { graph.settings.saveString("subs_ignored_update_version", it) }
        snapshot.updateLastCheckedMs?.let { graph.settings.saveString("subs_update_last_checked_ms", it.toString()) }
        snapshot.reminderSyncAt?.let { graph.settings.saveString("subs_last_reminder_sync_at", it) }
        snapshot.reminderSyncCount?.let { graph.settings.saveString("subs_last_reminder_sync_count", it.toString()) }

        // Pending icon mutations keep original mutationId; deterministic PK makes crash-restart idempotent.
        var pendingCount = 0
        snapshot.pendingIconsByServer.forEach { (serverId, list) ->
            list.forEach { item ->
                val outboxId = "legacy:${item.mutationId}"
                graph.dao.putIconOutbox(IconOutboxEntity(
                    id = outboxId, serverId = serverId, subscriptionId = item.subscriptionId,
                    expectedRevision = item.expectedRevision, mutationId = item.mutationId,
                    iconJson = json.encodeToString(SubscriptionIconPreference.serializer(), item.icon),
                    createdAt = if (item.createdAtMs > 0) item.createdAtMs else System.currentTimeMillis(),
                    attempts = 0, lastError = "migrated from legacy",
                ))
                pendingCount++
            }
        }
        if (pendingCount > 0) IconOutboxScheduler.enqueue(getApplication(), replace = true)

        // Migrate legacy reminder ledger; consumed records suppress duplicate once/interval scheduling.
        var ledgerCount = 0
        snapshot.reminderLedgerByServer.forEach { (serverId, entries) ->
            entries.forEach { entry ->
                val key = legacyLedgerKey(entry) ?: "legacy:${entry.id}"
                val (subId, ruleId) = legacyLedgerTarget(entry)
                graph.dao.putReminderLedger(ReminderLedgerEntity(
                    key = key, serverId = serverId, subscriptionId = subId, ruleId = ruleId,
                    scheduledAt = entry.scheduledAtMs, requestedAt = entry.scheduledAtMs,
                    firedAt = if (entry.status == "consumed") entry.scheduledAtMs else null, planVersion = 1,
                ))
                ledgerCount++
            }
        }

        // Widget: publish a sanitized snapshot if lock is enabled; never leak old names/amounts.
        var widgetNote = ""
        snapshot.widgetSnapshotRaw?.let { raw ->
            val parsed = WidgetSnapshot.decode(raw)
            if (parsed == null) {
                warnings += "旧 Widget 快照损坏，已跳过"
            } else {
                val safe = if (snapshot.biometricLockEnabled == true) {
                    WidgetSnapshot.empty(parsed.timezone).copy(updatedAt = Instant.now().toString(), isPrivate = true)
                } else parsed
                NativeWidgetStore.save(getApplication(), safe)
                NativeWidgetInstaller.updateAll(getApplication())
                widgetNote = if (snapshot.biometricLockEnabled == true) "旧 Widget 快照已脱敏" else "旧 Widget 快照已迁移"
            }
        }
        val oldIds = snapshot.scheduledNotificationIdsByServer.values.sumOf { it.size }
        if (oldIds > 0) warnings += "旧本地通知 ID $oldIds 个已记录，升级后由原生排程重新登记"
        if (widgetNote.isNotBlank()) warnings += widgetNote

        graph.dao.putMigrationRun(MigrationRunEntity(id, "flutter_shared_preferences", "ACTIVE", snapshot.profiles.size, pendingCount,
            (warnings + listOf("凭据由系统安全存储持有，迁移后需重新登录", LEGACY_MIGRATION_TAG)).joinToString("; "), started, System.currentTimeMillis()))
        _state.update { it.copy(migrationNotice = "已从旧版导入 ${snapshot.profiles.size} 个实例、${pendingCount} 条离线图标、${ledgerCount} 条提醒账本，请重新登录以恢复凭据") }
    }

    private fun lock(reason: LockReason) {
        _state.update {
            it.copy(isLocked = true, lockReason = reason, lockBootShield = false, lockMessage = null, authenticating = false)
        }
        viewModelScope.launch { updateWidgetAndSchedule() }
    }

    fun authenticate() {
        val s = _state.value
        if (s.authenticating) return
        val title = when (s.lockReason) {
            LockReason.COLD_START, LockReason.BACKGROUND -> "请验证身份以解锁 SubsTracker"
            LockReason.ENABLE_LOCK -> "请验证身份以开启 SubsTracker 应用锁"
            LockReason.DISABLE_LOCK -> "请验证身份以关闭 SubsTracker 应用锁"
            null -> "身份验证"
        }
        val subtitle = if (s.lockReason == LockReason.BACKGROUND) "返回应用，请验证身份以解锁 SubsTracker" else "请验证你的身份"
        _state.update { it.copy(authenticating = true, lockMessage = null) }
        graph.biometric.authenticate(title, subtitle) { ok, message ->
            if (ok) {
                val toggle = pendingLockToggle
                pendingLockToggle = null
                if (toggle != null) {
                    viewModelScope.launch {
                        graph.settings.saveBoolean("subs_biometric_lock_enabled", toggle)
                        graph.lifecycleGuard.setLockEnabled(toggle)
                        _state.update {
                            it.copy(isLocked = false, authenticating = false, lockBootShield = false,
                                lockPolicy = it.lockPolicy.copy(lockEnabled = toggle),
                                lockToggleBusy = false, lockMessage = null, lockReason = null)
                        }
                        showSnackbar(if (toggle) "应用锁已开启，后台超过 5 秒后需要重新验证" else "应用锁已关闭")
                    }
                } else {
                    _state.update {
                        it.copy(isLocked = false, authenticating = false, lockBootShield = false,
                            lockMessage = null, lockReason = null)
                    }
                    refreshAll()
                }
            } else {
                _state.update {
                    it.copy(authenticating = false,
                        lockMessage = if (message.isNullOrBlank()) "验证未完成，可重试" else message,
                        lockToggleBusy = false)
                }
                if (pendingLockToggle != null) pendingLockToggle = null
            }
        }
    }

    fun requestLockEnabled(enabled: Boolean) {
        val s = _state.value
        if (s.lockToggleBusy || s.authenticating) return
        if (!graph.biometric.canAuthenticate()) {
            _state.update { it.copy(lockMessage = "设备未配置可用的生物识别或锁屏凭据，请先在系统设置中配置") }
            showSnackbar("请先在系统设置中配置锁屏凭据")
            return
        }
        pendingLockToggle = enabled
        _state.update {
            it.copy(isLocked = true, authenticating = false,
                lockReason = if (enabled) LockReason.ENABLE_LOCK else LockReason.DISABLE_LOCK,
                lockMessage = null, lockBootShield = false, lockToggleBusy = true)
        }
        // authenticate() uses lock screen UI; launch prompt immediately.
        val host = graph.biometric.activity
        if (host != null) authenticate()
    }

    fun cancelLockPrompt() {
        if (_state.value.lockToggleBusy) {
            pendingLockToggle = null
            _state.update {
                it.copy(isLocked = it.lockPolicy.lockEnabled && it.hasSession && it.lockReason != LockReason.ENABLE_LOCK && it.lockReason != LockReason.DISABLE_LOCK,
                    authenticating = false, lockToggleBusy = false, lockReason = if (it.lockPolicy.lockEnabled) LockReason.COLD_START else null,
                    lockMessage = null)
            }
        }
    }

    fun exitToLoginFromLock() {
        _state.update { it.copy(isLocked = false, authenticating = false, lockBootShield = false, lockMessage = null, lockReason = null) }
        logoutCurrent()
    }

    // ---------------- auth / profiles ----------------

    fun login(name: String, baseUrl: String, username: String, password: String, editingProfileId: String? = null) {
        if (_state.value.loginBusy) return
        val loginEpoch = instanceEpoch
        val normalized = ServerProfile.normalizeBaseUrl(baseUrl)
        if (normalized.isBlank()) {
            _state.update { it.copy(loginError = "请输入有效的服务器地址") }; return
        }
        _state.update { it.copy(loginBusy = true, loginError = null) }
        viewModelScope.launch {
            when (val result = graph.http.login(normalized, username, password)) {
                is ApiResult.Success -> {
                    // A late login for an old session/instance must not save credentials or switch
                    // the active profile after the user switched/logged out/edited in the meantime.
                    if (loginEpoch != instanceEpoch) return@launch
                    val oldActive = graph.profiles.activeServerId()
                    val allProfiles = graph.profiles.profiles()
                    val duplicate = allProfiles.firstOrNull {
                        it.baseUrl == ServerProfile.normalizeBaseUrl(normalized) && it.username == username.trim()
                    }
                    val existing = editingProfileId?.let { id -> allProfiles.firstOrNull { it.id == id } }
                        ?: duplicate?.takeIf { editingProfileId == null && it.id == oldActive }
                    if (editingProfileId == null && duplicate != null && duplicate.id != oldActive) {
                        graph.profiles.setActive(oldActive ?: graph.profiles.activeServerId())
                        _state.update { it.copy(loginBusy = false, loginError = "该服务器与用户名已存在，请从实例列表中选择编辑") }
                        return@launch
                    }
                    val sameIdentity = existing != null && existing.baseUrl == normalized && existing.username == username.trim()
                    val newId = if (sameIdentity) existing!!.id else UUID.randomUUID().toString()
                    val profile = ServerProfile(
                        id = newId, name = name.trim().ifBlank { ServerProfile.normalizeBaseUrl(normalized) },
                        baseUrl = normalized, username = username.trim(),
                        lastSyncedAt = existing?.lastSyncedAt?.takeIf { sameIdentity },
                    )
                    if (loginEpoch != instanceEpoch) return@launch
                    // Persist credentials only for the new identity partition and verify the
                    // encrypted read-back before switching the active profile/session.
                    if (!graph.sessions.saveSession(newId, result.value)) {
                        val code = graph.sessions.lastDiagnostic()?.safeCode() ?: "UNKNOWN"
                        _state.update {
                            it.copy(
                                loginBusy = false,
                                loginError = "会话安全保存失败，请重新认证（诊断码：$code）",
                                lastSessionDiagnostic = code,
                            )
                        }
                        return@launch
                    }
                    val recoveredDiag = graph.sessions.lastDiagnostic()?.takeIf { it.recoveredWithAlias != null }?.safeCode()
                    if (recoveredDiag != null) {
                        _state.update { it.copy(lastSessionDiagnostic = recoveredDiag) }
                    }
                    if (loginEpoch != instanceEpoch) return@launch
                    graph.profiles.upsertProfile(profile)
                    if (existing != null && existing.id != newId) {
                        graph.sessions.clearSession(existing.id)
                        graph.profiles.removeProfile(existing.id)
                    }
                    val active = when {
                        editingProfileId != null && existing != null && existing.id != oldActive -> oldActive ?: newId
                        editingProfileId != null && existing == null -> oldActive ?: newId
                        else -> newId
                    }
                    bumpEpoch()
                    graph.profiles.setActive(active)
                    val profiles = graph.profiles.profiles()
                    _state.update {
                        it.copy(profiles = profiles, activeServerId = active, hasSession = true, phase = StartupPhase.READY,
                            loginBusy = false, loginError = null, loginVisible = false, bootstrap = null, dashboard = null,
                            syncError = null, offline = false, isLocked = false, lockToggleBusy = false)
                    }
                    if (active != newId) {
                        // Edited a non-active profile without displacing the active one.
                        showSnackbar("实例已更新：${profile.name}")
                        val activeSession = graph.sessions.readSession(active)
                        if (activeSession != null) loadActive(); else _state.update { it.copy(phase = StartupPhase.NEED_LOGIN, loginVisible = true, hasSession = false) }
                    } else {
                        loadActive()
                    }
                }
                else -> {
                    if (loginEpoch != instanceEpoch) return@launch
                    val msg = result.messageOrNull() ?: when (result) {
                        ApiResult.Offline -> "网络连接失败，请检查服务器地址与网络状态"
                        ApiResult.Unauthenticated -> "用户名或密码错误"
                        is ApiResult.ProtocolError -> "服务端响应格式异常，可能不是 SubsTracker"
                        else -> "登录失败"
                    }
                    _state.update { it.copy(loginBusy = false, loginError = msg) }
                }
            }
        }
    }

    fun showLogin(prefill: LoginPrefill? = null) {
        _state.update {
            it.copy(loginVisible = true, loginError = null,
                loginPrefill = prefill ?: LoginPrefill(null, "", "", "", false, true))
        }
    }

    fun hideLogin() {
        if (_state.value.hasSession) _state.update { it.copy(loginVisible = false, loginError = null) }
    }

    fun clearLoginError() { _state.update { it.copy(loginError = null) } }

    fun useOfflineCache() {
        if (_state.value.lockPolicy.lockEnabled) return
        val cached = _state.value.bootstrap ?: return
        _state.update {
            it.copy(phase = StartupPhase.READY, loginVisible = false, hasSession = false, offline = true,
                syncError = "仅查看离线缓存；写操作需要重新登录", loginError = null)
        }
    }

    fun updateProfileName(profileId: String, name: String, onDone: (Boolean, String?) -> Unit = { _, _ -> }) {
        viewModelScope.launch {
            val p = graph.profiles.profiles().firstOrNull { it.id == profileId }
            if (p == null) { onDone(false, "实例不存在"); return@launch }
            graph.profiles.upsertProfile(p.copy(name = name.trim().ifBlank { p.name }))
            val profiles = graph.profiles.profiles()
            _state.update { it.copy(profiles = profiles) }
            onDone(true, null)
        }
    }

    fun removeProfile(profileId: String) {
        viewModelScope.launch {
            val active = _state.value.activeServerId
            if (profileId == active) {
                bumpEpoch()
                // Invalidate reminders/widget before dropping the session/cache.
                runCatching { graph.scheduler.clearPlan() }
                runCatching { graph.widget.clear(profileId) }
                NativeWidgetInstaller.updateAll(getApplication())
            }
            graph.sessions.clearSession(profileId)
            graph.profiles.removeProfile(profileId)
            val remaining = graph.profiles.profiles()
            if (profileId == active) {
                val next = remaining.firstOrNull()
                graph.profiles.setActive(next?.id)
                val session = next?.let { graph.sessions.readSession(it.id) }
                val cached = next?.let { graph.http.cached(it.id) }
                _state.update {
                    it.copy(profiles = remaining, activeServerId = next?.id, hasSession = session != null,
                        bootstrap = cached, dashboard = null, pendingIcons = emptyMap(), iconConflicts = emptyMap(),
                        syncing = false, dashboardLoading = false, syncError = null, serverVersion = null,
                        phase = if (session != null) StartupPhase.READY else StartupPhase.NEED_LOGIN,
                        loginVisible = session == null, loginBusy = false,
                        loginPrefill = if (session == null) next?.let { p -> LoginPrefill(p.id, p.name, p.baseUrl, p.username, false, true) } else null)
                }
                if (session != null) loadActive()
            } else {
                _state.update { it.copy(profiles = remaining) }
            }
            showSnackbar("实例已移除，本机数据已清理")
        }
    }

    fun switchServer(profileId: String) {
        if (profileId == _state.value.activeServerId) return
        val p = _state.value.profiles.firstOrNull { it.id == profileId } ?: return
        viewModelScope.launch {
            bumpEpoch()
            graph.profiles.setActive(profileId)
            val session = graph.sessions.readSession(profileId)
            val cached = graph.http.cached(profileId)
            val pending = graph.dao.iconOutbox(profileId).mapNotNull { item ->
                runCatching { item.subscriptionId to json.decodeFromString(SubscriptionIconPreference.serializer(), item.iconJson) }.getOrNull()
            }.toMap()
            _state.update {
                it.copy(activeServerId = profileId, hasSession = session != null, bootstrap = cached, dashboard = null,
                    dashboardLoading = false, syncing = false, pendingIcons = pending, iconConflicts = emptyMap(),
                    serverVersion = null, syncError = null, offline = false,
                    phase = if (session != null) StartupPhase.READY else StartupPhase.NEED_LOGIN,
                    loginVisible = session == null, loginError = null, loginBusy = false,
                    loginPrefill = if (session == null) LoginPrefill(profileId, p.name, p.baseUrl, p.username, false, true) else null)
            }
            if (session != null) loadActive()
        }
    }

    fun logoutCurrent() {
        viewModelScope.launch {
            bumpEpoch()
            val active = _state.value.activeServerId
            // Invalidate local plans and sanitize widgets before clearing the session.
            runCatching { graph.scheduler.clearPlan() }
            runCatching { graph.widget.clear(active) }
            NativeWidgetInstaller.updateAll(getApplication())
            if (active != null) graph.http.logout(active)
            _state.update { it.copy(hasSession = false, phase = StartupPhase.NEED_LOGIN, loginVisible = true,
                loginBusy = false, loginError = null,
                bootstrap = null, dashboard = null, syncing = false, dashboardLoading = false,
                pendingIcons = emptyMap(), iconConflicts = emptyMap(), serverVersion = null,
                syncError = null, pendingDeepLink = it.pendingDeepLink,
                loginPrefill = it.activeProfile()?.let { p -> LoginPrefill(p.id, p.name, p.baseUrl, p.username, false, true) }) }
        }
    }

    fun logoutAll() {
        viewModelScope.launch {
            bumpEpoch()
            runCatching { graph.scheduler.clearPlan() }
            runCatching { graph.widget.clear(null) }
            NativeWidgetInstaller.updateAll(getApplication())
            _state.value.profiles.forEach { graph.sessions.clearSession(it.id) }
            _state.update { it.copy(hasSession = false, phase = StartupPhase.NEED_LOGIN, loginVisible = true,
                loginBusy = false, loginError = null,
                bootstrap = null, dashboard = null, syncing = false, dashboardLoading = false,
                pendingIcons = emptyMap(), iconConflicts = emptyMap(), serverVersion = null,
                syncError = null,
                loginPrefill = it.activeProfile()?.let { p -> LoginPrefill(p.id, p.name, p.baseUrl, p.username, false, true) }) }
        }
    }

    // ---------------- sync ----------------

    private suspend fun loadActive() {
        val active = _state.value.activeServerId ?: return
        val epoch = instanceEpoch
        val cached = graph.http.cached(active)
        if (!isCurrent(active, epoch)) return
        if (cached != null) _state.update { it.copy(bootstrap = cached, phase = StartupPhase.READY) }
        refreshAll()
    }

    fun refreshAll(manual: Boolean = false) {
        if (!_state.value.hasSession) return
        val active = _state.value.activeServerId ?: return
        val epoch = instanceEpoch
        val seq = ++refreshSeq
        viewModelScope.launch {
            if (!isRefreshCurrent(active, epoch, seq)) return@launch
            _state.update { it.copy(syncing = true, syncError = null) }
            val bootstrapJob = async { runCatching { graph.http.fetchBootstrap(active) } }
            val dashboardJob = async { runCatching { graph.http.fetchDashboard(active) } }
            val b = bootstrapJob.await().getOrNull()
            if (!isRefreshCurrent(active, epoch, seq)) return@launch
            when (b) {
                is ApiResult.Success -> {
                    graph.http.saveCache(active, b.value)
                    if (!isRefreshCurrent(active, epoch, seq)) return@launch
                    val profile = graph.profiles.profiles().firstOrNull { it.id == active }
                    if (profile != null) {
                        val now = Instant.now().toString()
                        graph.profiles.upsertProfile(profile.copy(lastSyncedAt = now))
                        if (!isRefreshCurrent(active, epoch, seq)) return@launch
                        _state.update { it.copy(profiles = graph.profiles.profiles(), lastSyncAt = System.currentTimeMillis()) }
                    }
                    if (!isRefreshCurrent(active, epoch, seq)) return@launch
                    _state.update {
                        it.copy(bootstrap = b.value, offline = false, syncing = false, syncError = null,
                            configRevision = it.configRevision + 1)
                    }
                    // version check in parallel is cheap; failures keep last known.
                    val version = runCatching { graph.http.checkVersion(active) }.getOrNull()
                    if (version is ApiResult.Success && isRefreshCurrent(active, epoch, seq)) {
                        _state.update { it.copy(serverVersion = version.value) }
                    }
                    if (isRefreshCurrent(active, epoch, seq)) flushIconOutbox(active, epoch)
                }
                ApiResult.Unauthenticated -> {
                    if (!isRefreshCurrent(active, epoch, seq)) return@launch
                    graph.sessions.clearSession(active)
                    _state.update {
                        it.copy(hasSession = false, phase = StartupPhase.NEED_LOGIN, loginVisible = true, syncing = false,
                            syncError = "登录已过期，请重新登录以继续同步",
                            loginPrefill = it.activeProfile()?.let { p -> LoginPrefill(p.id, p.name, p.baseUrl, p.username, false, true) })
                    }
                    return@launch
                }
                ApiResult.Offline -> {
                    if (!isRefreshCurrent(active, epoch, seq)) return@launch
                    _state.update { it.copy(syncing = false, offline = true, syncError = "网络连接失败，已显示缓存数据") }
                }
                null -> {
                    if (!isRefreshCurrent(active, epoch, seq)) return@launch
                    _state.update { it.copy(syncing = false, offline = true, syncError = "网络连接失败，已显示缓存数据") }
                }
                else -> {
                    if (!isRefreshCurrent(active, epoch, seq)) return@launch
                    _state.update {
                        it.copy(syncing = false, syncError = (b as? ApiResult<*>)?.messageOrNull() ?: "同步失败，已保留缓存数据")
                    }
                }
            }
            val d = dashboardJob.await().getOrNull()
            if (!isRefreshCurrent(active, epoch, seq)) return@launch
            when (d) {
                is ApiResult.Success -> _state.update { it.copy(dashboard = d.value, dashboardError = null, dashboardLoading = false) }
                ApiResult.Unauthenticated -> Unit
                ApiResult.Offline, null -> _state.update { it.copy(dashboardLoading = false, dashboardError = "网络连接失败，仪表盘数据暂未更新") }
                else -> _state.update { it.copy(dashboardLoading = false, dashboardError = (d as? ApiResult<*>)?.messageOrNull() ?: "仪表盘刷新失败") }
            }
            if (!isRefreshCurrent(active, epoch, seq)) return@launch
            updateWidgetAndSchedule()
        }
    }

    fun refreshDashboard() {
        val active = _state.value.activeServerId ?: return
        if (_state.value.dashboardLoading) return
        val epoch = instanceEpoch
        val seq = ++dashboardSeq
        viewModelScope.launch {
            if (!isCurrent(active, epoch) || seq != dashboardSeq) return@launch
            _state.update { it.copy(dashboardLoading = true, dashboardError = null) }
            val d = graph.http.fetchDashboard(active)
            if (!isCurrent(active, epoch) || seq != dashboardSeq) return@launch
            when (d) {
                is ApiResult.Success -> {
                    _state.update { it.copy(dashboard = d.value, dashboardError = null, dashboardLoading = false) }
                    updateWidgetAndSchedule()
                }
                ApiResult.Unauthenticated -> _state.update { it.copy(dashboardLoading = false, dashboardError = "登录已过期，请重新登录") }
                ApiResult.Offline -> _state.update { it.copy(dashboardLoading = false, dashboardError = "网络连接失败，已保留上次数据") }
                else -> _state.update { it.copy(dashboardLoading = false, dashboardError = d.messageOrNull() ?: "仪表盘刷新失败") }
            }
        }
    }

    private suspend fun updateWidgetAndSchedule() {
        val s = _state.value
        val b = s.bootstrap ?: return
        val active = s.activeServerId
        val epoch = instanceEpoch
        if (!isCurrent(active, epoch)) return
        val snapshot = WidgetSnapshot.fromAppData(b, s.dashboard, Instant.now(), active, s.displayName(), s.lockPolicy.lockEnabled && s.isLocked)
        runCatching { graph.widget.update(snapshot) }
        NativeWidgetInstaller.updateAll(getApplication())
        if (!isCurrent(active, epoch)) return
        val status = runCatching { graph.scheduler.reconcile() }.getOrNull()
        if (status != null && isCurrent(active, epoch)) _state.update { it.copy(schedulerStatus = status) }
        runCatching { graph.scheduler.requestPermissionsState() }.getOrNull()?.let { p ->
            if (isCurrent(active, epoch)) _state.update { it.copy(permissionState = p) }
        }
    }

    // ---------------- subscription writes ----------------

    private fun replaceSubscription(updated: Subscription, serverId: String? = _state.value.activeServerId, epoch: Long = instanceEpoch) {
        if (!isCurrent(serverId, epoch)) return
        _state.update { s ->
            val b = s.bootstrap ?: return@update s
            val list = b.subscriptions.map { if (it.id == updated.id) updated else it }
            s.copy(bootstrap = b.copy(subscriptions = list))
        }
        viewModelScope.launch {
            if (!isCurrent(serverId, epoch)) return@launch
            val s = _state.value
            val b = s.bootstrap ?: return@launch
            val active = s.activeServerId ?: return@launch
            graph.http.saveCache(active, b)
            updateWidgetAndSchedule()
        }
    }

    fun createSubscription(payload: JsonObject, icon: SubscriptionIconPreference? = null, onResult: (Boolean, Subscription?, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onResult(false, null, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.create(active, payload)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch onResult(false, null, "实例已切换，结果已忽略")
                    var sub = r.value
                    var warning: String? = null
                    if (icon != null && !icon.isAutoDefault) {
                        when (val ir = graph.http.putIcon(active, sub.id, 0, UUID.randomUUID().toString(), icon)) {
                            is ApiResult.Success -> sub = sub.copy(iconState = ir.value)
                            else -> warning = "订阅已创建，但图标保存失败，可在详情中重试"
                        }
                    }
                    if (!isCurrent(active, epoch)) return@launch onResult(false, null, "实例已切换，结果已忽略")
                    replaceSubscription(sub, active, epoch)
                    _state.update { it.copy(bootstrap = it.bootstrap?.copy(subscriptions = (it.bootstrap?.subscriptions ?: emptyList()).let { l -> if (l.any { x -> x.id == sub.id }) l else l + sub })) }
                    refreshAll()
                    onResult(true, sub, warning)
                }
                else -> onResult(false, null, r.messageOrNull() ?: "创建失败，请检查网络与输入")
            }
        }
    }

    fun updateSubscription(
        id: String, payload: JsonObject?, icon: SubscriptionIconPreference? = null, iconDirty: Boolean = false,
        onResult: (Boolean, Subscription?, String?) -> Unit,
    ) {
        val active = _state.value.activeServerId ?: return onResult(false, null, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            var current = _state.value.bootstrap?.subscriptions?.firstOrNull { it.id == id }
            var warning: String? = null
            if (payload != null) {
                when (val r = graph.http.update(active, id, payload)) {
                    is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onResult(false, null, "实例已切换，结果已忽略"); current = r.value; replaceSubscription(current, active, epoch) }
                    else -> { onResult(false, null, r.messageOrNull() ?: "保存失败，请稍后重试"); return@launch }
                }
            }
            if (iconDirty && icon != null && current != null) {
                val expected = current.iconState?.revision ?: current.revision
                when (val ir = graph.http.putIcon(active, id, expected, UUID.randomUUID().toString(), icon)) {
                    is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onResult(false, null, "实例已切换，结果已忽略"); current = current.copy(iconState = ir.value); replaceSubscription(current, active, epoch) }
                    is ApiResult.Conflict -> {
                        if (!isCurrent(active, epoch)) return@launch onResult(false, null, "实例已切换，结果已忽略")
                        val state = parseConflictState(ir.payload)
                        _state.update { it.copy(iconConflicts = it.iconConflicts + (id to (state ?: SubscriptionIconState(expected + 1, icon)))) }
                        onResult(true, current, "业务信息已保存，图标与远端版本冲突，请处理")
                        return@launch
                    }
                    else -> warning = "业务信息已保存，但图标保存失败，可在详情中重试"
                }
            }
            if (!isCurrent(active, epoch)) return@launch onResult(false, null, "实例已切换，结果已忽略")
            if (current != null) replaceSubscription(current, active, epoch)
            refreshAll()
            onResult(true, current, warning)
        }
    }

    private fun parseConflictState(payload: JsonObject?): SubscriptionIconState? {
        val obj = (payload?.get("iconState") as? JsonObject) ?: (payload?.get("current") as? JsonObject) ?: return null
        val revision = (obj["revision"] as? JsonPrimitive)?.content?.toIntOrNull() ?: 0
        val iconObj = obj["icon"] as? JsonObject
        val color = (iconObj?.get("color") as? JsonPrimitive)?.content?.takeIf { dev.sqdevs.substracker.domain.logic.isValidIconColorId(it) }
        val icon = SubscriptionIconPreference(1, (iconObj?.get("mode") as? JsonPrimitive)?.content ?: "auto",
            (iconObj?.get("value") as? JsonPrimitive)?.content, color)
        return SubscriptionIconState(revision, icon)
    }

    fun changeIcon(id: String, icon: SubscriptionIconPreference, expectedRevision: Int, onConflict: (SubscriptionIconState?) -> Unit = {}, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        // Reuse ONE mutationId across live PUT and offline outbox replay so retries remain idempotent.
        val mutationId = UUID.randomUUID().toString()
        viewModelScope.launch {
            when (val ir = graph.http.putIcon(active, id, expectedRevision, mutationId, icon)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    _state.update { s ->
                        val b = s.bootstrap ?: return@update s
                        s.copy(bootstrap = b.copy(subscriptions = b.subscriptions.map {
                            if (it.id == id) it.copy(iconState = ir.value) else it
                        }), pendingIcons = s.pendingIcons - id, iconConflicts = s.iconConflicts - id)
                    }
                    onDone(true, null)
                }
                is ApiResult.Conflict -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    val state = parseConflictState(ir.payload)
                    _state.update { it.copy(iconConflicts = it.iconConflicts + (id to (state ?: SubscriptionIconState(expectedRevision + 1, icon)))) }
                    onConflict(state)
                    onDone(false, ir.message)
                }
                ApiResult.Offline, is ApiResult.UnknownWrite -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    // Keep one pending write per subscription: the latest user choice wins.
                    graph.dao.deleteIconOutboxForSubscription(active, id)
                    graph.dao.putIconOutbox(IconOutboxEntity(UUID.randomUUID().toString(), active, id, expectedRevision, mutationId,
                        json.encodeToString(SubscriptionIconPreference.serializer(), icon), System.currentTimeMillis()))
                    _state.update { it.copy(pendingIcons = it.pendingIcons + (id to icon)) }
                    IconOutboxScheduler.enqueue(getApplication(), replace = true)
                    onDone(true, "已离线排队，恢复网络后自动重试")
                }
                else -> onDone(false, ir.messageOrNull() ?: "图标保存失败")
            }
        }
    }

    fun resolveIconConflict(id: String, useRemote: Boolean, localIcon: SubscriptionIconPreference, serverState: SubscriptionIconState, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
            if (useRemote) {
                graph.dao.deleteIconOutboxForSubscription(active, id)
                _state.update { s ->
                    val b = s.bootstrap ?: return@update s
                    s.copy(bootstrap = b.copy(subscriptions = b.subscriptions.map {
                        if (it.id == id) it.copy(iconState = serverState) else it
                    }), iconConflicts = s.iconConflicts - id, pendingIcons = s.pendingIcons - id)
                }
                onDone(true, "已采用远端图标")
            } else {
                when (val r = graph.http.putIcon(active, id, serverState.revision, UUID.randomUUID().toString(), localIcon)) {
                    is ApiResult.Success -> {
                        if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                        graph.dao.deleteIconOutboxForSubscription(active, id)
                        _state.update { s ->
                            val b = s.bootstrap ?: return@update s
                            s.copy(bootstrap = b.copy(subscriptions = b.subscriptions.map {
                                if (it.id == id) it.copy(iconState = r.value) else it
                            }), iconConflicts = s.iconConflicts - id, pendingIcons = s.pendingIcons - id)
                        }
                        onDone(true, "已用最新 revision 覆盖远端图标")
                    }
                    else -> onDone(false, r.messageOrNull() ?: "覆盖失败")
                }
            }
        }
    }

    private suspend fun flushIconOutbox(expectedServer: String? = null, expectedEpoch: Long = instanceEpoch) {
        val active = _state.value.activeServerId ?: return
        if (expectedServer != null && (!isCurrent(expectedServer, expectedEpoch) || active != expectedServer)) return
        if (graph.sessions.readSession(active) == null) return
        val report = graph.iconOutboxFlusher.flush(active)
        if (!isCurrent(active, expectedEpoch)) return
        val conflictStates = report.conflicts.mapNotNull { (id, payload) ->
            parseConflictState(payload)?.let { id to it }
        }.toMap()
        if (report.updated.isNotEmpty() || report.conflicts.isNotEmpty()) {
            _state.update { s ->
                val b = s.bootstrap ?: return@update s
                s.copy(
                    bootstrap = b.copy(subscriptions = b.subscriptions.map { sub ->
                        val state = report.updated[sub.id]
                        if (state != null) sub.copy(iconState = state) else sub
                    }),
                    pendingIcons = s.pendingIcons - report.updated.keys - report.conflicts.keys,
                    iconConflicts = s.iconConflicts + conflictStates,
                )
            }
            _state.value.bootstrap?.let { graph.http.saveCache(active, it) }
        }
    }

    fun deleteSubscription(id: String, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.delete(active, id)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    _state.update { s ->
                        val b = s.bootstrap ?: return@update s
                        s.copy(bootstrap = b.copy(subscriptions = b.subscriptions.filterNot { it.id == id }),
                            pendingIcons = s.pendingIcons - id, iconConflicts = s.iconConflicts - id)
                    }
                    _state.value.bootstrap?.let { graph.http.saveCache(active, it) }
                    refreshAll()
                    onDone(true, null)
                }
                else -> onDone(false, r.messageOrNull() ?: "删除失败")
            }
        }
    }

    fun toggleSubscription(id: String, isActive: Boolean, deleteConfirmed: Boolean = false, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.toggleStatus(active, id, isActive, deleteConfirmed)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    _state.update { s ->
                        val b = s.bootstrap ?: return@update s
                        s.copy(bootstrap = b.copy(subscriptions = b.subscriptions.map { if (it.id == id) it.copy(isActive = isActive) else it }))
                    }
                    refreshAll(); onDone(true, null)
                }
                else -> onDone(false, r.messageOrNull() ?: "状态切换失败")
            }
        }
    }

    fun testNotify(id: String, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.testNotify(active, id)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略"); onDone(true, r.value) }
                else -> onDone(false, r.messageOrNull() ?: "测试发送失败")
            }
        }
    }

    fun renew(id: String, paymentDate: String?, amount: Double?, multiplier: Int, note: String?, onDone: (Boolean, Subscription?, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, null, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.renew(active, id, paymentDate, amount, multiplier, note)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, null, "实例已切换，结果已忽略"); replaceSubscription(r.value, active, epoch); refreshAll(); onDone(true, r.value, null) }
                is ApiResult.UnknownWrite -> onDone(false, null, "请求结果未知，请勿重复提交；请刷新详情核对到期日与付款记录")
                else -> onDone(false, null, r.messageOrNull() ?: "续订失败")
            }
        }
    }

    fun updatePayment(subId: String, paymentId: String, payload: JsonObject, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.updatePayment(active, subId, paymentId, payload)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略"); refreshSubscriptionAndAll(subId, active, epoch); onDone(true, null) }
                else -> onDone(false, r.messageOrNull() ?: "更新付款记录失败")
            }
        }
    }

    fun deletePayment(subId: String, paymentId: String, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.deletePayment(active, subId, paymentId)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略"); refreshSubscriptionAndAll(subId, active, epoch); onDone(true, null) }
                else -> onDone(false, r.messageOrNull() ?: "删除付款记录失败")
            }
        }
    }

    private fun refreshSubscriptionAndAll(subId: String, expectedServer: String, expectedEpoch: Long) {
        viewModelScope.launch {
            if (!isCurrent(expectedServer, expectedEpoch)) return@launch
            refreshDetail(subId) { if (isCurrent(expectedServer, expectedEpoch)) refreshAll() }
        }
    }

    fun refreshDetail(id: String, onDone: (Subscription?) -> Unit = {}) {
        val active = _state.value.activeServerId ?: return
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.get(active, id)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch
                    val existingRules = _state.value.bootstrap?.subscriptions?.firstOrNull { it.id == id }?.reminderRules
                    val merged = if (r.value.reminderRules.isEmpty() && !existingRules.isNullOrEmpty()) {
                        r.value.copy(reminderRules = existingRules)
                    } else r.value
                    replaceSubscription(merged, active, epoch)
                    // Independently fetch /reminders so missing rules in single-item GET never overwrite cache.
                    when (val rr = graph.http.getReminders(active, id)) {
                        is ApiResult.Success -> {
                            if (isCurrent(active, epoch)) {
                                replaceSubscription(merged.copy(reminderRules = rr.value), active, epoch)
                                onDone(merged.copy(reminderRules = rr.value))
                            }
                        }
                        else -> onDone(merged)
                    }
                }
                is ApiResult.Invalid -> {
                    if (!isCurrent(active, epoch)) return@launch
                    if (r.message.contains("不存在") || r.message.contains("已删除")) {
                        _state.update { s ->
                            val b = s.bootstrap ?: return@update s
                            s.copy(bootstrap = b.copy(subscriptions = b.subscriptions.filterNot { it.id == id }))
                        }
                        _state.value.bootstrap?.let { graph.http.saveCache(active, it) }
                    }
                    onDone(null)
                }
                else -> onDone(null)
            }
        }
    }

    fun loadReminders(subId: String, onDone: (ApiResult<List<ReminderRule>>) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(ApiResult.Failure("未登录"))
        val epoch = instanceEpoch
        viewModelScope.launch {
            val r = graph.http.getReminders(active, subId)
            if (!isCurrent(active, epoch)) return@launch onDone(ApiResult.Failure("实例已切换，结果已忽略"))
            if (r is ApiResult.Success) {
                val cur = _state.value.bootstrap?.subscriptions?.firstOrNull { it.id == subId }
                if (cur != null) replaceSubscription(cur.copy(reminderRules = r.value), active, epoch)
            }
            onDone(r)
        }
    }

    fun replaceReminders(subId: String, rules: List<ReminderRule>, onDone: (Boolean, List<ReminderRule>?, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, null, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.replaceReminders(active, subId, rules)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, null, "实例已切换，结果已忽略"); refreshDetail(subId) { if (isCurrent(active, epoch)) refreshAll() }; onDone(true, r.value, null) }
                else -> onDone(false, null, r.messageOrNull() ?: "保存提醒规则失败")
            }
        }
    }

    fun acknowledgeRule(subId: String, ruleId: String, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.acknowledgeRule(active, subId, ruleId)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略"); refreshDetail(subId) { if (isCurrent(active, epoch)) refreshAll() }; onDone(true, null) }
                else -> onDone(false, r.messageOrNull() ?: "确认失败")
            }
        }
    }

    fun applyPresetReminders(subId: String, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.applyPresetReminders(active, subId)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略"); refreshDetail(subId) { if (isCurrent(active, epoch)) refreshAll() }; onDone(true, null) }
                else -> onDone(false, r.messageOrNull() ?: "应用模板失败")
            }
        }
    }

    fun createCategory(name: String, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.createCategory(active, name)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略"); refreshAll(); onDone(true, null) }
                else -> onDone(false, r.messageOrNull() ?: "新增分类失败")
            }
        }
    }

    // ---------------- history / logs ----------------

    fun loadHistory(stateName: String, cursor: String?, query: String?, onResult: (ApiResult<SubscriptionHistoryPage>) -> Unit) {
        val active = _state.value.activeServerId ?: return onResult(ApiResult.Failure("未登录"))
        val epoch = instanceEpoch
        viewModelScope.launch {
            val r = graph.http.history(active, stateName, cursor, query, 30)
            onResult(if (isCurrent(active, epoch)) r else ApiResult.Failure("实例已切换，结果已忽略"))
        }
    }

    fun restoreFromHistory(id: String, expectedRevision: Int, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val mutationKey = "$active|$id|$expectedRevision"
        val mutationId = restoreMutations.getOrPut(mutationKey) { UUID.randomUUID().toString() }
        val epoch = instanceEpoch
        viewModelScope.launch {
            val r = graph.http.restore(active, id, expectedRevision, mutationId)
            if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
            when (r) {
                is ApiResult.Success -> { restoreMutations.remove(mutationKey); refreshAll(); onDone(true, "已恢复") }
                is ApiResult.Conflict -> { restoreMutations.remove(mutationKey); onDone(false, "版本冲突：记录已被其他操作更新，请刷新后重试") }
                is ApiResult.Invalid -> { restoreMutations.remove(mutationKey); onDone(false, r.message.ifBlank { "恢复失败或已过期" }) }
                is ApiResult.UnknownWrite, ApiResult.Offline -> onDone(false, r.messageOrNull() ?: "结果未知，请核对后重试（同一恢复请求不会重复创建）")
                else -> onDone(false, r.messageOrNull() ?: "恢复失败")
            }
        }
    }

    fun loadNotifyLogs(subId: String?, channel: String?, status: String?, cursor: String?, onResult: (ApiResult<NotifyLogsPage>) -> Unit) {
        val active = _state.value.activeServerId ?: return onResult(ApiResult.Failure("未登录"))
        val epoch = instanceEpoch
        viewModelScope.launch {
            val r = graph.http.notifyLogs(active, subId, channel, status, 50, cursor)
            onResult(if (isCurrent(active, epoch)) r else ApiResult.Failure("实例已切换，结果已忽略"))
        }
    }

    fun loadSchedulerLogs(onResult: (ApiResult<List<dev.sqdevs.substracker.domain.model.SchedulerLogEntry>>) -> Unit) {
        val active = _state.value.activeServerId ?: return onResult(ApiResult.Failure("未登录"))
        val epoch = instanceEpoch
        viewModelScope.launch {
            val r = graph.http.schedulerLogs(active, 30)
            onResult(if (isCurrent(active, epoch)) r else ApiResult.Failure("实例已切换，结果已忽略"))
        }
    }

    // ---------------- config / settings ----------------

    fun updateConfig(payload: JsonObject, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.update(active, payload)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    refreshAll()
                    onDone(true, if (r.value != null) "已保存，登录令牌已轮换" else null)
                }
                ApiResult.Unauthenticated -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    onDone(false, "登录已过期，请重新登录"); _state.update { it.copy(hasSession = false, phase = StartupPhase.NEED_LOGIN, loginVisible = true) }
                }
                else -> onDone(false, r.messageOrNull() ?: "保存配置失败")
            }
        }
    }

    fun changeCredentials(newUsername: String, newPassword: String, onDone: (Boolean, String?) -> Unit) {
        val payload = buildJsonObject {
            if (newUsername.isNotBlank()) put("ADMIN_USERNAME", newUsername.trim())
            if (newPassword.isNotBlank()) put("ADMIN_PASSWORD", newPassword)
        }
        if (payload.isEmpty()) { onDone(false, "新用户名和新密码不能同时为空"); return }
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.update(active, payload)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    if (newUsername.isNotBlank()) {
                        val p = graph.profiles.profiles().firstOrNull { it.id == active }
                        if (p != null) {
                            graph.profiles.upsertProfile(p.copy(username = newUsername.trim()))
                            _state.update { it.copy(profiles = graph.profiles.profiles()) }
                        }
                    }
                    refreshAll()
                    onDone(true, "账号信息已更新" + if (r.value != null) "，会话令牌已轮换" else "")
                }
                else -> onDone(false, r.messageOrNull() ?: "更新账号信息失败")
            }
        }
    }

    fun testChannel(type: String, overrides: Map<String, Any?>, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.testChannel(active, type, overrides)) {
                is ApiResult.Success -> { if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略"); onDone(true, r.value) }
                else -> onDone(false, r.messageOrNull() ?: "测试发送失败")
            }
        }
    }

    fun exportBackup(includeSecrets: Boolean, onDone: (String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(null)
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.exportBackup(active, includeSecrets)) {
                is ApiResult.Success -> onDone(if (isCurrent(active, epoch)) r.value else null)
                else -> { showSnackbar(r.messageOrNull() ?: "导出失败"); onDone(null) }
            }
        }
    }

    fun importBackup(text: String, mode: String, includeSecrets: Boolean, onDone: (Boolean, String?) -> Unit) {
        val active = _state.value.activeServerId ?: return onDone(false, "未登录")
        val validation = validateBackupJson(text)
        if (!validation.ok) { onDone(false, validation.error ?: "备份文件无效"); return }
        val epoch = instanceEpoch
        viewModelScope.launch {
            when (val r = graph.http.importBackup(active, validation.backup!!, mode, includeSecrets)) {
                is ApiResult.Success -> {
                    if (!isCurrent(active, epoch)) return@launch onDone(false, "实例已切换，结果已忽略")
                    refreshAll()
                    val v = r.value
                    val iconText = v.icons?.let { " 图标 ${it.applied}/${it.skipped}/${it.conflicts}/${it.failed}" } ?: ""
                    onDone(true, "${v.message} · 订阅 ${v.subscriptions} · 规则 ${v.reminderRules} · 分类 ${v.categories}$iconText")
                }
                is ApiResult.UnknownWrite -> onDone(false, "恢复结果未知，请刷新后核对；不要重复提交")
                else -> onDone(false, r.messageOrNull() ?: "恢复失败")
            }
        }
    }

    // ---------------- local notifications / update ----------------

    fun refreshPermissionState() {
        viewModelScope.launch {
            val p = graph.scheduler.requestPermissionsState()
            _state.update { it.copy(permissionState = p) }
        }
    }

    fun reconcileScheduler() {
        viewModelScope.launch {
            _state.update { it.copy(schedulerStatus = graph.scheduler.reconcile()) }
        }
    }

    fun openNotificationSettings() = graph.scheduler.openNotificationSettings()
    fun openExactAlarmSettings() = graph.scheduler.openExactAlarmSettings()
    fun openBatterySettings() = graph.scheduler.openBatterySettings()
    fun sendTestNotification() = graph.scheduler.sendTestNotification()

    fun checkForUpdate(manual: Boolean = true) {
        val s = _state.value
        val now = System.currentTimeMillis()
        val last = s.update.lastCheckedAt
        if (!manual && last != null && now - last < 12L * 3600 * 1000) return
        if (s.update.checking) return
        _state.update { it.copy(update = it.update.copy(checking = true, error = null, lastCheckedAt = now)) }
        val version = runCatching {
            getApplication<Application>().packageManager.getPackageInfo(getApplication<Application>().packageName, 0).versionName
        }.getOrNull() ?: "0.0.0"
        viewModelScope.launch {
            when (val r = graph.http.checkForUpdate(version)) {
                is ApiResult.Success -> _state.update { s2 ->
                    val info = r.value
                    s2.copy(update = s2.update.copy(checking = false, info = info,
                        error = if (!manual && info.latestVersion == s2.update.ignoredVersion) null else null))
                }
                ApiResult.Offline -> _state.update { s2 -> s2.copy(update = s2.update.copy(checking = false, error = if (manual) "网络不可用，无法检查更新" else null)) }
                else -> _state.update { s2 -> s2.copy(update = s2.update.copy(checking = false, error = (r as ApiResult<*>)?.messageOrNull() ?: "检查更新失败")) }
            }
        }
    }

    fun ignoreUpdate(version: String) {
        viewModelScope.launch {
            graph.settings.saveString("subs_ignored_update_version", version)
            _state.update { it.copy(update = it.update.copy(ignoredVersion = version)) }
        }
    }

    fun downloadUpdate(assetName: String, url: String, checksumUrl: String) {
        if (_state.value.update.downloading) return
        _state.update { it.copy(update = it.update.copy(downloading = true, progress = 0f, verifyError = null, downloadedPath = null)) }
        viewModelScope.launch {
            val text = graph.updateDownload.fetchText(checksumUrl)
            val sha = when (text) {
                is ApiResult.Success -> dev.sqdevs.substracker.domain.logic.UpdateParsing.parseSha256ForAsset(text.value, assetName)
                else -> null
            }
            if (sha == null) {
                _state.update { it.copy(update = it.update.copy(downloading = false, verifyError = text.messageOrNull() ?: "未能从 SHA256SUMS 解析该安装包的摘要")) }
                return@launch
            }
            when (val r = graph.updateDownload.downloadAndVerify(assetName, url, sha)) {
                is ApiResult.Success -> _state.update { it.copy(update = it.update.copy(downloading = false, progress = 1f, downloadedPath = r.value)) }
                else -> _state.update { it.copy(update = it.update.copy(downloading = false, verifyError = r.messageOrNull() ?: "下载或校验失败")) }
            }
        }
    }

    fun installDownloadedUpdate() {
        val path = _state.value.update.downloadedPath ?: return
        graph.updateDownload.installApk(path)
    }

    // ---------------- theme / navigation ----------------

    fun setTheme(preset: AppThemePreset? = null, mode: String? = null, glass: Boolean? = null, reduceMotion: Boolean? = null) {
        viewModelScope.launch {
            preset?.let { graph.settings.saveString("subs_theme_preset", it.id) }
            mode?.let { graph.settings.saveString("subs_theme_mode", it) }
            StartupThemeCache.save(getApplication(), mode, preset?.id)
            glass?.let { graph.settings.saveBoolean("subs_theme_glass", it) }
            reduceMotion?.let { graph.settings.saveBoolean("subs_reduce_motion", it) }
            _state.update {
                it.copy(
                    themePreset = preset ?: it.themePreset,
                    themeMode = mode ?: it.themeMode,
                    glassEnabled = glass ?: it.glassEnabled,
                    reduceMotion = reduceMotion ?: it.reduceMotion,
                )
            }
        }
    }

    fun applyNavigation(prefs: NavigationPreferences) {
        viewModelScope.launch {
            val clean = prefs.normalize().copy(schema = 1, unknownSchemaJson = null)
            graph.settings.saveString("subs_navigation_v1", clean.encode())
            _state.update { it.copy(navPrefs = clean) }
        }
    }

    fun saveNavigationPreset(prefs: NavigationPreferences) {
        viewModelScope.launch {
            graph.settings.saveString("subs_navigation_saved_preset_v1", prefs.normalize().encode())
            showSnackbar("自定义预设已保存")
        }
    }

    fun loadNavigationPreset(onResult: (NavigationPreferences?) -> Unit) {
        viewModelScope.launch {
            val raw = graph.settings.loadString("subs_navigation_saved_preset_v1")
            onResult(if (raw.isNullOrBlank()) null else NavigationPreferences.decode(raw))
        }
    }

    fun saveNavPresetWithName(prefs: NavigationPreferences, name: String) {
        viewModelScope.launch {
            graph.settings.saveString("subs_navigation_saved_preset_v1", prefs.normalize().encode())
            graph.settings.saveString("subs_navigation_saved_preset_name", name.trim().ifBlank { "我的预设" })
            val loaded = prefs.normalize()
            val n = name.trim().ifBlank { "我的预设" }
            _state.update { it.copy(savedNavPreset = loaded, savedNavPresetName = n) }
            showSnackbar("自定义预设已保存：$n")
        }
    }

    fun deleteNavPreset() {
        viewModelScope.launch {
            graph.settings.saveString("subs_navigation_saved_preset_v1", "")
            graph.settings.saveString("subs_navigation_saved_preset_name", "")
            _state.update { it.copy(savedNavPreset = null, savedNavPresetName = null) }
            showSnackbar("自定义预设已删除")
        }
    }

    fun refreshWidget() {
        viewModelScope.launch {
            updateWidgetAndSchedule()
            showSnackbar("小组件快照与提醒排程已刷新")
        }
    }

    // ---------------- deep link / messages ----------------

    private fun handleDeepLink(uri: String) {
        val normalized = dev.sqdevs.substracker_app.platform.AppDeepLinks.normalizeIncoming(uri)
            ?: if (uri.startsWith("substracker://", ignoreCase = true) && !BuildConfig.IOS_PARITY) uri else return
        _state.update { it.copy(pendingDeepLink = normalized) }
    }

    fun consumeDeepLink(): String? {
        val link = _state.value.pendingDeepLink ?: return null
        _state.update { it.copy(pendingDeepLink = null) }
        return link
    }

    fun clearMigrationNotice() { _state.update { it.copy(migrationNotice = null) } }

    fun showSnackbar(message: String) {
        snackbarJob?.cancel()
        _state.update { it.copy(snackbar = message) }
        snackbarJob = viewModelScope.launch {
            delay(4500)
            _state.update { if (it.snackbar == message) it.copy(snackbar = null) else it }
        }
    }

    fun dismissSnackbar() { _state.update { it.copy(snackbar = null) } }

    override fun onCleared() {
        super.onCleared()
    }
}
