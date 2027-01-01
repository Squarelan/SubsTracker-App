package dev.sqdevs.substracker.migration

import android.content.Context
import dev.sqdevs.substracker.domain.model.ServerProfile
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import java.io.File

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
    val secureCredentialsReadable: Boolean = false,
    val warnings: List<String> = emptyList(),
)

/**
 * Read-only reader for the legacy Flutter shared_preferences store. Credentials live in
 * flutter_secure_storage and are intentionally NOT decrypted here; users re-authenticate.
 * The legacy files are never modified or deleted by this class.
 */
class LegacyMigrationReader(private val context: Context) {
    private val legacy = "legacy_flutter"
    private val bootstraps = "legacy_bootstrap_cache"

    suspend fun inspect(): LegacySnapshot = withContext(Dispatchers.IO) {
        val values = LinkedHashMap<String, Any?>()
        val candidates = listOf("FlutterSharedPreferences", "substracker_prefs", "FlutterSharedPreferences.xml")
        candidates.forEach { name ->
            val prefs = context.getSharedPreferences(name.removeSuffix(".xml"), Context.MODE_PRIVATE)
            prefs.all.forEach { (k, v) -> values[k.removePrefix("flutter.")] = v }
        }
        // Also scan XML files for flutter.-prefixed stores under a different file name.
        val prefsDir = File(context.applicationInfo.dataDir, "shared_prefs")
        prefsDir.listFiles()?.filter { it.name.endsWith(".xml") }?.forEach { file ->
            runCatching {
                val parsed = context.getSharedPreferences(file.name.removeSuffix(".xml"), Context.MODE_PRIVATE)
                parsed.all.forEach { (k, v) -> values.putIfAbsent(k.removePrefix("flutter."), v) }
            }
        }
        fun str(key: String): String? = values[key]?.toString()?.takeIf { it.isNotBlank() }
        val warnings = mutableListOf<String>()
        val profiles = runCatching {
            val raw = str("subs_server_profiles_v1") ?: return@runCatching emptyList()
            val arr = Json.parseToJsonElement(raw) as? JsonArray ?: return@runCatching emptyList()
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
        values.forEach { (k, v) ->
            if (k.startsWith("cache_bootstrap_") && !k.startsWith("cache_bootstrap_ts_") && v is String) {
                val id = k.removePrefix("cache_bootstrap_")
                runCatching { Json.parseToJsonElement(v) }.getOrNull()?.let { caches[id] = v }
            }
        }
        LegacySnapshot(
            profiles = profiles,
            activeServerId = str("subs_active_server_id_v1")?.takeIf { id -> profiles.any { it.id == id } },
            themePreset = str("subs_theme_preset"),
            themeMode = str("subs_theme_mode"),
            glassEnabled = values["subs_theme_glass"]?.toString()?.toBooleanStrictOrNull(),
            navigationRaw = str("subs_navigation_v1"),
            savedPresetRaw = str("subs_navigation_saved_preset_v1"),
            biometricLockEnabled = values["subs_biometric_lock_enabled"]?.toString()?.toBooleanStrictOrNull()
                ?: (values["subs_biometric_lock_enabled"] as? Boolean),
            cachedBootstrapByServer = caches,
            secureCredentialsReadable = false,
            warnings = warnings,
        )
    }
}
