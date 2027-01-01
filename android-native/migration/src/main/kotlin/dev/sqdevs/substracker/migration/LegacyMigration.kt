package dev.sqdevs.substracker.migration

import android.content.Context
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.time.Instant

data class LegacyPendingIcon(
    val subscriptionId: String,
    val expectedRevision: Int,
    val mutationId: String,
    val icon: SubscriptionIconPreference,
    val createdAtMs: Long,
)

data class LegacyReminderEntry(
    val id: Int,
    val scheduledAtMs: Long,
    val status: String,
    val onceKey: String?,
    val intervalKey: String?,
)

data class LegacySnapshot(
    val profiles: List<ServerProfile>,
    val activeServerId: String?,
    val themePreset: String?,
    val themeMode: String?,
    val glassEnabled: Boolean?,
    val navigationRaw: String?,
    val savedPresetRaw: String?,
    val biometricLockEnabled: Boolean?,
    val cachedBootstrapByServer: Map<String, String>,
    val bootstrapTimestampsByServer: Map<String, Long> = emptyMap(),
    val cachedDashboardByServer: Map<String, String> = emptyMap(),
    val dashboardTimestampsByServer: Map<String, Long> = emptyMap(),
    val pendingIconsByServer: Map<String, List<LegacyPendingIcon>> = emptyMap(),
    val reminderLedgerByServer: Map<String, List<LegacyReminderEntry>> = emptyMap(),
    val scheduledNotificationIdsByServer: Map<String, List<Int>> = emptyMap(),
    val localNotificationsEnabled: Boolean? = null,
    val reminderSyncAt: String? = null,
    val reminderSyncCount: Int? = null,
    val widgetSnapshotRaw: String? = null,
    val updateIgnoredVersion: String? = null,
    val updateLastCheckedMs: Long? = null,
    val secureCredentialsReadable: Boolean = false,
    val warnings: List<String> = emptyList(),
)

/**
 * Read-only reader for the legacy Flutter shared_preferences and HomeWidget stores.
 * Credentials live in flutter_secure_storage and are intentionally NOT decrypted here;
 * users re-authenticate. Legacy files are never modified or deleted by this class.
 */
class LegacyMigrationReader(private val context: Context) {
    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true; explicitNulls = false }

    suspend fun inspect(): LegacySnapshot = withContext(Dispatchers.IO) {
        val values = LinkedHashMap<String, Any?>()
        val candidates = listOf("FlutterSharedPreferences", "substracker_prefs", "FlutterSharedPreferences.xml", "HomeWidgetPreferences")
        candidates.forEach { name ->
            val prefs = context.getSharedPreferences(name.removeSuffix(".xml"), Context.MODE_PRIVATE)
            prefs.all.forEach { (k, v) -> values[k.removePrefix("flutter.")] = v }
        }
        // Scan XML files for legacy stores under other file names (including HomeWidgetPreferences).
        val prefsDir = File(context.applicationInfo.dataDir, "shared_prefs")
        prefsDir.listFiles()?.filter { it.name.endsWith(".xml") }?.forEach { file ->
            runCatching {
                val parsed = context.getSharedPreferences(file.name.removeSuffix(".xml"), Context.MODE_PRIVATE)
                parsed.all.forEach { (k, v) -> values.putIfAbsent(k.removePrefix("flutter."), v) }
            }
        }
        fun str(key: String): String? = values[key]?.toString()?.takeIf { it.isNotBlank() }
        fun bool(key: String): Boolean? = when (val v = values[key]) {
            is Boolean -> v
            else -> v?.toString()?.toBooleanStrictOrNull()
        }
        val warnings = mutableListOf<String>()
        val profiles = runCatching {
            val raw = str("subs_server_profiles_v1") ?: return@runCatching emptyList()
            val arr = json.parseToJsonElement(raw) as? JsonArray ?: return@runCatching emptyList()
            arr.mapNotNull { el ->
                val o = el as? JsonObject ?: return@mapNotNull null
                val id = o["id"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                val url = ServerProfile.normalizeBaseUrl(o["baseUrl"]?.jsonPrimitive?.contentOrNull ?: "")
                if (url.isBlank()) return@mapNotNull null
                ServerProfile(id, o["name"]?.jsonPrimitive?.contentOrNull ?: "旧实例", url,
                    o["username"]?.jsonPrimitive?.contentOrNull ?: "", o["lastSyncedAt"]?.jsonPrimitive?.contentOrNull)
            }
        }.onFailure { warnings += "旧实例列表解析失败，已跳过：${it.javaClass.simpleName}" }.getOrDefault(emptyList())

        val caches = LinkedHashMap<String, String>()
        val bootstrapTs = LinkedHashMap<String, Long>()
        val dashboardCache = LinkedHashMap<String, String>()
        val dashboardTs = LinkedHashMap<String, Long>()
        values.forEach { (k, v) ->
            fun asLong(): Long? = when (v) {
                is Long -> v
                is Int -> v.toLong()
                is String -> v.toLongOrNull()
                else -> null
            }
            when {
                k.startsWith("cache_bootstrap_ts_") -> {
                    val id = k.removePrefix("cache_bootstrap_ts_")
                    asLong()?.let { bootstrapTs[id] = it }
                }
                k.startsWith("cache_dashboard_ts_v2_") -> {
                    val id = k.removePrefix("cache_dashboard_ts_v2_")
                    asLong()?.let { dashboardTs[id] = it }
                }
                k.startsWith("cache_dashboard_ts_") -> {
                    val id = k.removePrefix("cache_dashboard_ts_")
                    asLong()?.let { dashboardTs.putIfAbsent(id, it) }
                }
                v is String && k.startsWith("cache_bootstrap_") -> {
                    val id = k.removePrefix("cache_bootstrap_")
                    runCatching { json.parseToJsonElement(v) }.getOrNull()?.let { caches[id] = v }
                }
                v is String && (k.startsWith("cache_dashboard_v2_") || (k.startsWith("cache_dashboard_") && !k.startsWith("cache_dashboard_ts"))) -> {
                    val id = if (k.startsWith("cache_dashboard_v2_")) k.removePrefix("cache_dashboard_v2_") else k.removePrefix("cache_dashboard_")
                    runCatching { json.parseToJsonElement(v) }.getOrNull()?.let { dashboardCache[id] = v }
                }
            }
        }

        // icon_sync.v1.{length}:{serverId} => {confirmed, pending, conflicts, local}
        val confirmedByServer = LinkedHashMap<String, MutableMap<String, SubscriptionIconState>>()
        val localByServer = LinkedHashMap<String, MutableMap<String, SubscriptionIconPreference>>()
        val pendingByServer = LinkedHashMap<String, MutableList<LegacyPendingIcon>>()
        values.forEach { (k, v) ->
            if (!k.startsWith("substracker.icon_sync.v1.") || v !is String) return@forEach
            val suffix = k.removePrefix("substracker.icon_sync.v1.")
            val serverId = suffix.substringAfter(':', "").takeIf { it.isNotBlank() } ?: return@forEach
            runCatching {
                val obj = json.parseToJsonElement(v) as? JsonObject ?: error("not an object")
                (obj["confirmed"] as? JsonObject)?.forEach { (subId, el) ->
                    runCatching { json.decodeFromJsonElement(SubscriptionIconState.serializer(), el) }.getOrNull()?.let {
                        confirmedByServer.getOrPut(serverId) { LinkedHashMap() }[subId] = it
                    }
                }
                (obj["local"] as? JsonObject)?.forEach { (subId, el) ->
                    runCatching { json.decodeFromJsonElement(SubscriptionIconPreference.serializer(), el) }.getOrNull()?.let {
                        localByServer.getOrPut(serverId) { LinkedHashMap() }[subId] = it
                    }
                }
                (obj["pending"] as? JsonObject)?.forEach { (subId, el) ->
                    val po = el as? JsonObject ?: return@forEach
                    val targetId = (po["subscriptionId"] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() } ?: subId
                    val mutationId = (po["mutationId"] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() } ?: return@forEach
                    val expected = (po["expectedRevision"] as? JsonPrimitive)?.content?.toIntOrNull() ?: return@forEach
                    val iconEl = po["icon"] ?: return@forEach
                    val icon = runCatching { json.decodeFromJsonElement(SubscriptionIconPreference.serializer(), iconEl) }.getOrNull() ?: return@forEach
                    val createdAt = (po["createdAtMs"] as? JsonPrimitive)?.content?.toLongOrNull() ?: 0L
                    pendingByServer.getOrPut(serverId) { mutableListOf() }.add(
                        LegacyPendingIcon(targetId, expected, mutationId, icon, createdAt)
                    )
                }
            }.onFailure { warnings += "旧图标同步数据解析失败（$serverId）：${it.javaClass.simpleName}" }
        }

        // Apply confirmed/local/pending icon choices into the cached bootstrap snapshot without touching server data.
        val adjustedCaches = LinkedHashMap<String, String>()
        caches.forEach { (serverId, raw) ->
            val confirmed = confirmedByServer[serverId]
            val local = localByServer[serverId]
            val pending = pendingByServer[serverId]?.associateBy { it.subscriptionId }
            var output = raw
            if (!confirmed.isNullOrEmpty() || !local.isNullOrEmpty() || !pending.isNullOrEmpty()) {
                runCatching {
                    val root = json.parseToJsonElement(raw) as? JsonObject ?: return@runCatching
                    val subsEl = root["subscriptions"] as? JsonArray ?: return@runCatching
                    val mapped = ArrayList<JsonElement>(subsEl.size)
                    for (el in subsEl) {
                        val so = el as? JsonObject
                        if (so == null) { mapped.add(el); continue }
                        val id = (so["id"] as? JsonPrimitive)?.contentOrNull
                        if (id == null) { mapped.add(el); continue }
                        val existingState = so["iconState"] as? JsonObject
                        val existingRev = (existingState?.get("revision") as? JsonPrimitive)?.content?.toIntOrNull() ?: 0
                        val confirmedState = confirmed?.get(id)
                        val pendingState = pending?.get(id)
                        val chosen = local?.get(id) ?: pendingState?.icon ?: confirmedState?.icon
                        if (chosen == null) { mapped.add(el); continue }
                        val rev = maxOf(existingRev, confirmedState?.revision ?: 0, pendingState?.expectedRevision ?: 0)
                        val stateEl = json.encodeToJsonElement(
                            SubscriptionIconState.serializer(),
                            SubscriptionIconState(rev, chosen, confirmedState?.updatedAt, confirmedState?.updatedBy),
                        )
                        mapped.add(JsonObject(so + ("iconState" to stateEl)))
                    }
                    output = JsonObject(root + ("subscriptions" to JsonArray(mapped))).toString()
                }.onFailure { warnings += "旧图标状态合并缓存失败（$serverId）：${it.javaClass.simpleName}" }
            }
            adjustedCaches[serverId] = output
        }

        // Reminder ledger / scheduled notification ids / last sync summary.
        val ledgerByServer = LinkedHashMap<String, MutableList<LegacyReminderEntry>>()
        val scheduledIdsByServer = LinkedHashMap<String, MutableList<Int>>()
        values.forEach { (k, v) ->
            if (v !is String) return@forEach
            if (k.startsWith("subs_reminder_ledger_v1_")) {
                val serverId = k.removePrefix("subs_reminder_ledger_v1_")
                runCatching {
                    val arr = json.parseToJsonElement(v) as? JsonArray ?: return@runCatching
                    val list = ledgerByServer.getOrPut(serverId) { mutableListOf() }
                    for (el in arr) {
                        val o = el as? JsonObject ?: continue
                        val id = (o["id"] as? JsonPrimitive)?.content?.toIntOrNull() ?: continue
                        val at = (o["scheduledAtUtc"] as? JsonPrimitive)?.contentOrNull ?: continue
                        val ms = runCatching { Instant.parse(at).toEpochMilli() }.getOrNull() ?: continue
                        val status = (o["status"] as? JsonPrimitive)?.contentOrNull ?: "scheduled"
                        val onceKey = (o["onceKey"] as? JsonPrimitive)?.contentOrNull
                        val intervalKey = (o["intervalKey"] as? JsonPrimitive)?.contentOrNull
                        list.add(LegacyReminderEntry(id, ms, status, onceKey, intervalKey))
                    }
                }.onFailure { warnings += "旧提醒账本解析失败（$serverId）：${it.javaClass.simpleName}" }
            }
            if (k.startsWith("subs_scheduled_notif_ids_")) {
                val serverId = k.removePrefix("subs_scheduled_notif_ids_")
                runCatching {
                    val arr = json.parseToJsonElement(v) as? JsonArray ?: return@runCatching
                    scheduledIdsByServer[serverId] = arr.mapNotNull { (it as? JsonPrimitive)?.content?.toIntOrNull() }.toMutableList()
                }.onFailure { warnings += "旧通知 ID 列表解析失败（$serverId）：${it.javaClass.simpleName}" }
            }
        }

        LegacySnapshot(
            profiles = profiles,
            activeServerId = str("subs_active_server_id_v1")?.takeIf { id -> profiles.any { it.id == id } },
            themePreset = str("subs_theme_preset"),
            themeMode = str("subs_theme_mode"),
            glassEnabled = bool("subs_theme_glass"),
            navigationRaw = str("subs_navigation_v1"),
            savedPresetRaw = str("subs_navigation_saved_preset_v1"),
            biometricLockEnabled = bool("subs_biometric_lock_enabled"),
            cachedBootstrapByServer = adjustedCaches,
            bootstrapTimestampsByServer = bootstrapTs,
            cachedDashboardByServer = dashboardCache,
            dashboardTimestampsByServer = dashboardTs,
            pendingIconsByServer = pendingByServer,
            reminderLedgerByServer = ledgerByServer,
            scheduledNotificationIdsByServer = scheduledIdsByServer,
            localNotificationsEnabled = bool("subs_local_notifications_enabled"),
            reminderSyncAt = str("subs_last_reminder_sync_at"),
            reminderSyncCount = values["subs_last_reminder_sync_count"]?.toString()?.toIntOrNull(),
            widgetSnapshotRaw = str("substracker_widget_snapshot"),
            updateIgnoredVersion = str("subs_update_ignored_version"),
            updateLastCheckedMs = values["subs_update_last_checked_ms"]?.toString()?.toLongOrNull(),
            secureCredentialsReadable = false,
            warnings = warnings,
        )
    }
}
