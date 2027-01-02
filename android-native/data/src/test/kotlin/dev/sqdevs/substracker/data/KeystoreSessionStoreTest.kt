package dev.sqdevs.substracker.data

import dev.sqdevs.substracker.data.store.CryptoOutcome
import dev.sqdevs.substracker.data.store.KeystoreSessionStore
import dev.sqdevs.substracker.data.store.SessionCryptoBackend
import dev.sqdevs.substracker.data.store.SessionKeyValueStore
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.port.SessionPersistDiagnostic
import dev.sqdevs.substracker.domain.port.SessionPersistStage
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class InMemoryKV : SessionKeyValueStore {
    val map = linkedMapOf<String, String>()
    var failCommit = false
    override fun getString(key: String): String? = map[key]
    override fun getAll(): Map<String, String> = map.toMap()
    override fun putCommit(key: String, value: String): Boolean {
        if (failCommit) return false
        map[key] = value
        return true
    }
    override fun removeCommit(key: String): Boolean {
        map.remove(key)
        return true
    }
    override fun removeApply(key: String) {
        map.remove(key)
    }
}

private class FakeCryptoBackend : SessionCryptoBackend {
    val keys = linkedSetOf<String>()
    val failEncryptAliases = linkedMapOf<String, CryptoOutcome.Fail>()
    val failDecryptAliases = linkedMapOf<String, CryptoOutcome.Fail>()
    var failEnsureAlias: Pair<String, CryptoOutcome.Fail>? = null
    val deletedAliases = mutableListOf<String>()

    override fun hasKey(alias: String): CryptoOutcome<Boolean> = CryptoOutcome.Ok(keys.contains(alias))

    override fun ensureKey(alias: String): CryptoOutcome<Unit> {
        failEnsureAlias?.let { (target, fail) -> if (target == alias) return fail }
        keys.add(alias)
        return CryptoOutcome.Ok(Unit)
    }

    override fun deleteKey(alias: String): CryptoOutcome<Unit> {
        deletedAliases.add(alias)
        keys.remove(alias)
        return CryptoOutcome.Ok(Unit)
    }

    override fun encrypt(alias: String, plain: String): CryptoOutcome<String> {
        failEncryptAliases[alias]?.let { return it }
        keys.add(alias)
        // Reversibly obfuscate for unit test verification (never plaintext token in KV).
        val hex = plain.toByteArray(Charsets.UTF_8).joinToString("") { "%02x".format(it) }
        return CryptoOutcome.Ok("iv$alias.$hex")
    }

    override fun decrypt(alias: String, payload: String): CryptoOutcome<String> {
        failDecryptAliases[alias]?.let { return it }
        val parts = payload.split('.')
        if (parts.size != 2 || parts[0] != "iv$alias") {
            return CryptoOutcome.Fail(SessionPersistStage.DECRYPT, "AEADBadTagException", true)
        }
        val bytes = parts[1].chunked(2).map { it.toInt(16).toByte() }.toByteArray()
        return CryptoOutcome.Ok(String(bytes, Charsets.UTF_8))
    }
}

class KeystoreSessionStoreTest {
    @Test fun normalSaveAndReadbackSucceeds() = runTest {
        val kv = InMemoryKV()
        val crypto = FakeCryptoBackend()
        val logs = mutableListOf<SessionPersistDiagnostic>()
        val store = KeystoreSessionStore(kv, crypto) { logs.add(it) }

        val session = AuthSession(token = "secret-token-123", expiresAt = "2027-12-31T00:00:00Z")
        assertTrue(store.saveSession("srv-1", session))
        assertEquals(session, store.readSession("srv-1"))
        assertEquals(SessionPersistStage.NONE, store.lastDiagnostic()?.stage)
        assertFalse(kv.map.getValue("session_srv-1").contains("secret-token-123"))
        assertTrue(logs.isEmpty())
    }

    @Test fun corruptedV1KeyRecoversWithV2WithoutDeletingV1OrOtherSessions() = runTest {
        val kv = InMemoryKV()
        val crypto = FakeCryptoBackend()
        val logs = mutableListOf<SessionPersistDiagnostic>()
        val store = KeystoreSessionStore(kv, crypto) { logs.add(it) }

        // Existing readable v1 session on another server.
        val other = AuthSession(token = "other-profile-token")
        assertTrue(store.saveSession("srv-other", other))
        val originalOtherEnvelope = kv.map.getValue("session_srv-other")

        // Now v1 encryption starts throwing InvalidKeyException (e.g. MIUI KeyMint corruption).
        crypto.failEncryptAliases[KeystoreSessionStore.ALIAS_V1] =
            CryptoOutcome.Fail(SessionPersistStage.ENCRYPT, "InvalidKeyException", true)

        val current = AuthSession(token = "new-login-token-456")
        assertTrue(store.saveSession("srv-new", current))

        // Recovery must use ALIAS_V2, never delete ALIAS_V1, and leave srv-other intact.
        assertEquals(KeystoreSessionStore.ALIAS_V2, store.lastDiagnostic()?.recoveredWithAlias)
        assertTrue(kv.map.getValue("session_srv-new").startsWith(KeystoreSessionStore.V2_PREFIX))
        assertFalse(crypto.deletedAliases.contains(KeystoreSessionStore.ALIAS_V1))
        assertEquals(originalOtherEnvelope, kv.map.getValue("session_srv-other"))
        assertEquals(other, store.readSession("srv-other"))
        assertEquals(current, store.readSession("srv-new"))
    }

    @Test fun persistentFailureRecordsRedactedStageNeverWritesPlaintextAndRestoresPriorSession() = runTest {
        val kv = InMemoryKV()
        val crypto = FakeCryptoBackend()
        val logs = mutableListOf<SessionPersistDiagnostic>()
        val store = KeystoreSessionStore(kv, crypto) { logs.add(it) }

        val prior = AuthSession(token = "prior-valid-token")
        assertTrue(store.saveSession("srv-1", prior))
        val priorEnvelope = kv.map.getValue("session_srv-1")

        // Both v1 and v2 fail encryption.
        crypto.failEncryptAliases[KeystoreSessionStore.ALIAS_V1] =
            CryptoOutcome.Fail(SessionPersistStage.ENCRYPT, "KeyPermanentlyInvalidatedException", true)
        crypto.failEncryptAliases[KeystoreSessionStore.ALIAS_V2] =
            CryptoOutcome.Fail(SessionPersistStage.ENCRYPT, "ProviderException", true)

        val attempt = AuthSession(token = "never-persist-this-token")
        assertFalse(store.saveSession("srv-1", attempt))

        // Prior session is restored untouched; no plaintext token exists anywhere in KV or logs.
        assertEquals(priorEnvelope, kv.map.getValue("session_srv-1"))
        assertEquals(prior, store.readSession("srv-1"))
        assertTrue(kv.map.values.none { it.contains("never-persist-this-token") })

        val diag = store.lastDiagnostic()
        assertNotNull(diag)
        assertEquals(SessionPersistStage.ENCRYPT, diag!!.stage)
        assertEquals("ProviderException", diag.exceptionClass)
        assertEquals("ENCRYPT:ProviderException", diag.safeCode())
        assertEquals(1, logs.size)
        assertFalse(logs.single().safeCode().contains("never-persist"))
    }

    @Test fun readbackCommitFailureRestoresAndReportsCommitStage() = runTest {
        val kv = InMemoryKV()
        val crypto = FakeCryptoBackend()
        val store = KeystoreSessionStore(kv, crypto) {}

        kv.failCommit = true
        assertFalse(store.saveSession("srv-1", AuthSession(token = "tok")))
        assertNull(store.readSession("srv-1"))
        assertEquals(SessionPersistStage.PREFS_COMMIT, store.lastDiagnostic()?.stage)
        assertEquals("PREFS_COMMIT:CommitReturnedFalse", store.lastDiagnostic()?.safeCode())
    }

    @Test fun readSessionFailureRecordsRedactedDiagnostic() = runTest {
        val kv = InMemoryKV()
        val crypto = FakeCryptoBackend()
        val logs = mutableListOf<SessionPersistDiagnostic>()
        val store = KeystoreSessionStore(kv, crypto) { logs.add(it) }

        assertTrue(store.saveSession("srv-1", AuthSession(token = "secret-read-token")))
        crypto.failDecryptAliases[KeystoreSessionStore.ALIAS_V1] =
            CryptoOutcome.Fail(SessionPersistStage.DECRYPT, "AEADBadTagException", true)

        assertNull(store.readSession("srv-1"))
        assertEquals(SessionPersistStage.DECRYPT, store.lastDiagnostic()?.stage)
        assertEquals("DECRYPT:AEADBadTagException", store.lastDiagnostic()?.safeCode())
        assertEquals(1, logs.size)
        assertFalse(logs.single().safeCode().contains("secret-read-token"))
    }
}
