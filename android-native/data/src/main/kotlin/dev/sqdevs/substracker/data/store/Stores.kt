package dev.sqdevs.substracker.data.store

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dev.sqdevs.substracker.data.db.ProfileEntity
import dev.sqdevs.substracker.data.db.SubsDao
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.ProfileStore
import dev.sqdevs.substracker.domain.port.SessionStore
import dev.sqdevs.substracker.domain.port.SettingsStore
import kotlinx.coroutines.flow.first
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

private val Context.dataStore: DataStore<Preferences> by preferencesDataStore(name = "substracker_native")

class DataStoreSettingsStore(private val context: Context) : SettingsStore {
    override suspend fun loadString(key: String): String? = context.dataStore.data.first()[stringPreferencesKey(key)]
    override suspend fun saveString(key: String, value: String) { context.dataStore.edit { it[stringPreferencesKey(key)] = value } }
    override suspend fun loadBoolean(key: String, default: Boolean): Boolean = context.dataStore.data.first()[booleanPreferencesKey(key)] ?: default
    override suspend fun saveBoolean(key: String, value: Boolean) { context.dataStore.edit { it[booleanPreferencesKey(key)] = value } }
    suspend fun clearAll() { context.dataStore.edit { it.clear() } }
}

class KeystoreSessionStore(private val context: Context) : SessionStore {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    private fun key(): SecretKey? = runCatching {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey) ?: run {
            val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            gen.init(
                KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setRandomizedEncryptionRequired(true)
                    .build()
            )
            gen.generateKey()
        }
    }.getOrNull()

    private fun encrypt(plain: String): String? = runCatching {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key() ?: return null)
        val iv = cipher.iv
        val body = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        Base64.encodeToString(iv, Base64.NO_WRAP) + "." + Base64.encodeToString(body, Base64.NO_WRAP)
    }.getOrNull()

    private fun decrypt(payload: String): String? = runCatching {
        val parts = payload.split('.')
        if (parts.size != 2) return null
        val iv = Base64.decode(parts[0], Base64.NO_WRAP)
        val body = Base64.decode(parts[1], Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key() ?: return null, GCMParameterSpec(128, iv))
        String(cipher.doFinal(body), Charsets.UTF_8)
    }.getOrNull()

    private fun prefs() = context.getSharedPreferences("native_secure_sessions", Context.MODE_PRIVATE)

    override suspend fun readSession(serverId: String): AuthSession? {
        val envelope = prefs().getString("session_$serverId", null) ?: return null
        val plain = decrypt(envelope) ?: return null
        return runCatching { json.decodeFromString<AuthSession>(plain) }.getOrNull()
    }

    override suspend fun saveSession(serverId: String, session: AuthSession): Boolean {
        // Encrypt and verify read-back before reporting success; never fall back to plaintext.
        val encrypted = encrypt(json.encodeToString(session)) ?: return false
        val committed = prefs().edit().putString("session_$serverId", encrypted).commit()
        if (!committed) return false
        val readBack = readSession(serverId)
        if (readBack?.token != session.token) {
            prefs().edit().remove("session_$serverId").commit()
            return false
        }
        return true
    }

    override suspend fun clearSession(serverId: String) {
        prefs().edit().remove("session_$serverId").apply()
    }

    private companion object { const val ALIAS = "substracker_session_key_v1" }
}

class RoomProfileStore(private val context: Context, private val dao: SubsDao) : ProfileStore {
    override suspend fun profiles(): List<ServerProfile> = dao.profiles().map { it.toModel() }
    override suspend fun activeServerId(): String? = DataStoreSettingsStore(context).loadString(KEY_ACTIVE)
    override suspend fun upsertProfile(profile: ServerProfile) { dao.upsertProfile(profile.toEntity()) }
    override suspend fun setActive(serverId: String?) {
        val store = DataStoreSettingsStore(context)
        if (serverId == null) store.saveString(KEY_ACTIVE, "") else store.saveString(KEY_ACTIVE, serverId)
    }
    override suspend fun removeProfile(serverId: String) {
        dao.deleteProfile(serverId); dao.clearCache(serverId); dao.clearIconOutbox(serverId)
        dao.clearReminderLedger(serverId); dao.clearHistory(serverId)
    }
    private companion object { const val KEY_ACTIVE = "subs_active_server_id_v1" }
}

fun ProfileEntity.toModel() = ServerProfile(id, name, baseUrl, username, lastSyncedAt)
fun ServerProfile.toEntity() = ProfileEntity(id, name, baseUrl, username, lastSyncedAt)
