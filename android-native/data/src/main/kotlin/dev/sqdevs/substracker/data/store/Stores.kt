package dev.sqdevs.substracker.data.store

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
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
import dev.sqdevs.substracker.domain.port.ProfileStore
import dev.sqdevs.substracker.domain.port.SessionPersistDiagnostic
import dev.sqdevs.substracker.domain.port.SessionPersistStage
import dev.sqdevs.substracker.domain.port.SessionStore
import dev.sqdevs.substracker.domain.port.SettingsStore
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.security.GeneralSecurityException
import java.security.InvalidAlgorithmParameterException
import java.security.KeyStore
import java.security.ProviderException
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

internal sealed interface CryptoOutcome<out T> {
    data class Ok<T>(val value: T) : CryptoOutcome<T>
    data class Fail(val stage: SessionPersistStage, val exceptionClass: String, val recoverable: Boolean) : CryptoOutcome<Nothing>
}

internal interface SessionCryptoBackend {
    fun hasKey(alias: String): CryptoOutcome<Boolean>
    fun ensureKey(alias: String): CryptoOutcome<Unit>
    fun deleteKey(alias: String): CryptoOutcome<Unit>
    fun encrypt(alias: String, plain: String): CryptoOutcome<String>
    fun decrypt(alias: String, payload: String): CryptoOutcome<String>
}

internal interface SessionKeyValueStore {
    fun getString(key: String): String?
    fun getAll(): Map<String, String>
    fun putCommit(key: String, value: String): Boolean
    fun removeCommit(key: String): Boolean
    fun removeApply(key: String)
}

private class SharedPrefsSessionKV(private val context: Context) : SessionKeyValueStore {
    private fun prefs() = context.getSharedPreferences("native_secure_sessions", Context.MODE_PRIVATE)
    override fun getString(key: String): String? = prefs().getString(key, null)
    override fun getAll(): Map<String, String> = prefs().all.mapNotNull { (k, v) -> (v as? String)?.let { k to it } }.toMap()
    override fun putCommit(key: String, value: String): Boolean = prefs().edit().putString(key, value).commit()
    override fun removeCommit(key: String): Boolean = prefs().edit().remove(key).commit()
    override fun removeApply(key: String) { prefs().edit().remove(key).apply() }
}

private class AndroidKeyStoreCryptoBackend : SessionCryptoBackend {
    private fun isKeyError(t: Throwable): Boolean =
        t is GeneralSecurityException || t is ProviderException

    private fun loadStore(): CryptoOutcome<KeyStore> = try {
        CryptoOutcome.Ok(KeyStore.getInstance("AndroidKeyStore").apply { load(null) })
    } catch (t: Throwable) {
        CryptoOutcome.Fail(SessionPersistStage.LOAD_KEYSTORE, t.javaClass.simpleName, isKeyError(t))
    }

    private fun getExistingKey(store: KeyStore, alias: String): CryptoOutcome<SecretKey?> = try {
        CryptoOutcome.Ok(store.getKey(alias, null) as? SecretKey)
    } catch (t: Throwable) {
        CryptoOutcome.Fail(SessionPersistStage.GET_KEY, t.javaClass.simpleName, isKeyError(t))
    }

    private fun generateKey(alias: String): CryptoOutcome<SecretKey> {
        fun buildAndGenerate(explicitKeySize: Boolean): SecretKey {
            val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            val builder = KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
            if (explicitKeySize) builder.setKeySize(256)
            gen.init(builder.build())
            return gen.generateKey()
        }
        return try {
            CryptoOutcome.Ok(buildAndGenerate(explicitKeySize = true))
        } catch (_: InvalidAlgorithmParameterException) {
            try {
                // Retry once without explicit 256-bit size for older/quirky KeyMint hardware.
                CryptoOutcome.Ok(buildAndGenerate(explicitKeySize = false))
            } catch (t: Throwable) {
                CryptoOutcome.Fail(SessionPersistStage.GENERATE_KEY, t.javaClass.simpleName, isKeyError(t))
            }
        } catch (t: Throwable) {
            CryptoOutcome.Fail(SessionPersistStage.GENERATE_KEY, t.javaClass.simpleName, isKeyError(t))
        }
    }

    override fun hasKey(alias: String): CryptoOutcome<Boolean> {
        val store = when (val r = loadStore()) {
            is CryptoOutcome.Ok -> r.value
            is CryptoOutcome.Fail -> return r
        }
        return try {
            CryptoOutcome.Ok(store.containsAlias(alias))
        } catch (t: Throwable) {
            CryptoOutcome.Fail(SessionPersistStage.GET_KEY, t.javaClass.simpleName, isKeyError(t))
        }
    }

    override fun ensureKey(alias: String): CryptoOutcome<Unit> {
        val store = when (val r = loadStore()) {
            is CryptoOutcome.Ok -> r.value
            is CryptoOutcome.Fail -> return r
        }
        val existing = when (val r = getExistingKey(store, alias)) {
            is CryptoOutcome.Ok -> r.value
            is CryptoOutcome.Fail -> return r
        }
        if (existing != null) return CryptoOutcome.Ok(Unit)
        return when (val g = generateKey(alias)) {
            is CryptoOutcome.Ok -> CryptoOutcome.Ok(Unit)
            is CryptoOutcome.Fail -> g
        }
    }

    override fun deleteKey(alias: String): CryptoOutcome<Unit> {
        val store = when (val r = loadStore()) {
            is CryptoOutcome.Ok -> r.value
            is CryptoOutcome.Fail -> return r
        }
        return try {
            if (store.containsAlias(alias)) store.deleteEntry(alias)
            CryptoOutcome.Ok(Unit)
        } catch (t: Throwable) {
            CryptoOutcome.Fail(SessionPersistStage.GENERATE_KEY, t.javaClass.simpleName, false)
        }
    }

    override fun encrypt(alias: String, plain: String): CryptoOutcome<String> {
        val store = when (val r = loadStore()) {
            is CryptoOutcome.Ok -> r.value
            is CryptoOutcome.Fail -> return r
        }
        val key = when (val r = getExistingKey(store, alias)) {
            is CryptoOutcome.Ok -> r.value ?: when (val g = generateKey(alias)) {
                is CryptoOutcome.Ok -> g.value
                is CryptoOutcome.Fail -> return g
            }
            is CryptoOutcome.Fail -> return r
        }
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key)
            val iv = cipher.iv
            val body = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
            val encoded = Base64.encodeToString(iv, Base64.NO_WRAP) + "." + Base64.encodeToString(body, Base64.NO_WRAP)
            CryptoOutcome.Ok(encoded)
        } catch (t: Throwable) {
            CryptoOutcome.Fail(SessionPersistStage.ENCRYPT, t.javaClass.simpleName, isKeyError(t))
        }
    }

    override fun decrypt(alias: String, payload: String): CryptoOutcome<String> {
        val store = when (val r = loadStore()) {
            is CryptoOutcome.Ok -> r.value
            is CryptoOutcome.Fail -> return r
        }
        val key = when (val r = getExistingKey(store, alias)) {
            is CryptoOutcome.Ok -> r.value
                ?: return CryptoOutcome.Fail(SessionPersistStage.GET_KEY, "KeyNotFound", true)
            is CryptoOutcome.Fail -> return r
        }
        return try {
            val parts = payload.split('.')
            if (parts.size != 2) {
                return CryptoOutcome.Fail(SessionPersistStage.DECRYPT, "MalformedEnvelope", false)
            }
            val iv = Base64.decode(parts[0], Base64.NO_WRAP)
            val body = Base64.decode(parts[1], Base64.NO_WRAP)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
            CryptoOutcome.Ok(String(cipher.doFinal(body), Charsets.UTF_8))
        } catch (t: Throwable) {
            CryptoOutcome.Fail(SessionPersistStage.DECRYPT, t.javaClass.simpleName, isKeyError(t))
        }
    }
}

class KeystoreSessionStore internal constructor(
    private val kv: SessionKeyValueStore,
    private val crypto: SessionCryptoBackend,
    private val ioDispatcher: CoroutineDispatcher,
    private val logger: (SessionPersistDiagnostic) -> Unit,
) : SessionStore {
    internal constructor(
        kv: SessionKeyValueStore,
        crypto: SessionCryptoBackend,
        logger: (SessionPersistDiagnostic) -> Unit,
    ) : this(kv = kv, crypto = crypto, ioDispatcher = Dispatchers.IO, logger = logger)

    constructor(context: Context) : this(
        kv = SharedPrefsSessionKV(context),
        crypto = AndroidKeyStoreCryptoBackend(),
        ioDispatcher = Dispatchers.IO,
        logger = { diag ->
            runCatching { Log.w("SessionStore", "session persist: ${diag.safeCode()}") }
        },
    )

    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    @Volatile
    private var lastDiag: SessionPersistDiagnostic? = null

    override fun lastDiagnostic(): SessionPersistDiagnostic? = lastDiag

    private fun recordFailure(stage: SessionPersistStage, exceptionClass: String?): SessionPersistDiagnostic {
        val diag = SessionPersistDiagnostic(
            stage = stage,
            exceptionClass = exceptionClass,
            timestampMs = System.currentTimeMillis(),
        )
        lastDiag = diag
        logger(diag)
        return diag
    }

    private fun recordSuccess(recoveredAlias: String? = null) {
        lastDiag = SessionPersistDiagnostic(
            stage = SessionPersistStage.NONE,
            recoveredWithAlias = recoveredAlias,
            timestampMs = System.currentTimeMillis(),
        )
    }

    private fun decodeEnvelope(envelope: String): Pair<AuthSession?, SessionPersistDiagnostic?> {
        val (alias, raw) = if (envelope.startsWith(V2_PREFIX)) {
            ALIAS_V2 to envelope.removePrefix(V2_PREFIX)
        } else {
            ALIAS_V1 to envelope
        }
        val plain = when (val dec = crypto.decrypt(alias, raw)) {
            is CryptoOutcome.Ok -> dec.value
            is CryptoOutcome.Fail -> return null to SessionPersistDiagnostic(
                dec.stage, dec.exceptionClass, timestampMs = System.currentTimeMillis(),
            )
        }
        return try {
            json.decodeFromString<AuthSession>(plain) to null
        } catch (t: Throwable) {
            null to SessionPersistDiagnostic(
                SessionPersistStage.JSON_DECODE, t.javaClass.simpleName, timestampMs = System.currentTimeMillis(),
            )
        }
    }

    private fun otherV2SessionReadable(excludeKey: String): Boolean {
        return kv.getAll().any { (k, v) ->
            k != excludeKey && k.startsWith("session_") && v.startsWith(V2_PREFIX) && decodeEnvelope(v).first != null
        }
    }

    private fun formatEnvelope(alias: String, encoded: String): String =
        if (alias == ALIAS_V2) "$V2_PREFIX$encoded" else encoded

    private fun restorePrevious(key: String, previous: String?) {
        if (previous != null) kv.putCommit(key, previous) else kv.removeCommit(key)
    }

    override suspend fun readSession(serverId: String): AuthSession? = withContext(ioDispatcher) {
        val envelope = kv.getString("session_$serverId") ?: return@withContext null
        val (session, diag) = decodeEnvelope(envelope)
        if (diag != null) {
            recordFailure(diag.stage, diag.exceptionClass)
        }
        session
    }

    private fun tryWriteAndVerify(
        key: String,
        alias: String,
        encodedJson: String,
        expectedToken: String,
    ): CryptoOutcome<Unit> {
        val encrypted = when (val e = crypto.encrypt(alias, encodedJson)) {
            is CryptoOutcome.Ok -> formatEnvelope(alias, e.value)
            is CryptoOutcome.Fail -> return e
        }
        if (!kv.putCommit(key, encrypted)) {
            return CryptoOutcome.Fail(SessionPersistStage.PREFS_COMMIT, "CommitReturnedFalse", false)
        }
        val stored = kv.getString(key)
            ?: return CryptoOutcome.Fail(SessionPersistStage.PREFS_READBACK, "MissingAfterCommit", false)
        val (readBack, decodeDiag) = decodeEnvelope(stored)
        if (decodeDiag != null) {
            val recoverable = decodeDiag.stage == SessionPersistStage.DECRYPT ||
                decodeDiag.stage == SessionPersistStage.GET_KEY
            return CryptoOutcome.Fail(decodeDiag.stage, decodeDiag.exceptionClass ?: "DecodeError", recoverable)
        }
        if (readBack?.token != expectedToken) {
            return CryptoOutcome.Fail(SessionPersistStage.TOKEN_VERIFY, "TokenMismatch", false)
        }
        return CryptoOutcome.Ok(Unit)
    }

    override suspend fun saveSession(serverId: String, session: AuthSession): Boolean = withContext(ioDispatcher) {
        val key = "session_$serverId"
        val previous = kv.getString(key)
        val encodedJson = json.encodeToString(session)
        // Prefer v2 if it already exists; otherwise keep using legacy v1 until a key error occurs.
        val hasV2 = (crypto.hasKey(ALIAS_V2) as? CryptoOutcome.Ok)?.value == true
        val primaryAlias = if (hasV2) ALIAS_V2 else ALIAS_V1

        when (val first = tryWriteAndVerify(key, primaryAlias, encodedJson, session.token)) {
            is CryptoOutcome.Ok -> {
                recordSuccess()
                true
            }
            is CryptoOutcome.Fail -> {
                if (!first.recoverable) {
                    restorePrevious(key, previous)
                    recordFailure(first.stage, first.exceptionClass)
                    false
                } else {
                    // Automatic non-destructive recovery on ALIAS_V2; never delete ALIAS_V1.
                    if (primaryAlias == ALIAS_V2 && !otherV2SessionReadable(key)) {
                        when (val del = crypto.deleteKey(ALIAS_V2)) {
                            is CryptoOutcome.Fail -> {
                                restorePrevious(key, previous)
                                recordFailure(first.stage, first.exceptionClass)
                                return@withContext false
                            }
                            is CryptoOutcome.Ok -> Unit
                        }
                    }
                    when (val ensure = crypto.ensureKey(ALIAS_V2)) {
                        is CryptoOutcome.Fail -> {
                            restorePrevious(key, previous)
                            recordFailure(ensure.stage, ensure.exceptionClass)
                            return@withContext false
                        }
                        is CryptoOutcome.Ok -> Unit
                    }
                    when (val retry = tryWriteAndVerify(key, ALIAS_V2, encodedJson, session.token)) {
                        is CryptoOutcome.Ok -> {
                            recordSuccess(recoveredAlias = ALIAS_V2)
                            true
                        }
                        is CryptoOutcome.Fail -> {
                            restorePrevious(key, previous)
                            recordFailure(retry.stage, retry.exceptionClass)
                            false
                        }
                    }
                }
            }
        }
    }

    override suspend fun clearSession(serverId: String) = withContext(ioDispatcher) {
        kv.removeApply("session_$serverId")
    }

    internal companion object {
        const val ALIAS_V1 = "substracker_session_key_v1"
        const val ALIAS_V2 = "substracker_session_key_v2"
        const val V2_PREFIX = "v2:"
    }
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
