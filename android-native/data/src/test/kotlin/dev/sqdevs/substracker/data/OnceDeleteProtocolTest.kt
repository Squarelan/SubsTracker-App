package dev.sqdevs.substracker.data

import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.db.HistoryCacheEntity
import dev.sqdevs.substracker.data.db.IconOutboxEntity
import dev.sqdevs.substracker.data.db.MigrationRunEntity
import dev.sqdevs.substracker.data.db.ProfileEntity
import dev.sqdevs.substracker.data.db.ReminderLedgerEntity
import dev.sqdevs.substracker.data.db.SubsDao
import dev.sqdevs.substracker.data.db.WriteJournalEntity
import dev.sqdevs.substracker.data.network.HttpApi
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.SessionStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

private class ProtocolSessionStore : SessionStore {
    var session: AuthSession? = AuthSession("tok", "2099-01-01T00:00:00Z", 999999)
    override suspend fun readSession(serverId: String) = session
    override suspend fun saveSession(serverId: String, session: AuthSession): Boolean { this.session = session; return true }
    override suspend fun clearSession(serverId: String) { session = null }
}

private class ProtocolDao : SubsDao {
    val profiles = LinkedHashMap<String, ProfileEntity>()
    override fun profilesFlow(): Flow<List<ProfileEntity>> = flowOf(profiles.values.toList())
    override suspend fun profiles() = profiles.values.toList()
    override suspend fun profile(id: String) = profiles[id]
    override suspend fun upsertProfile(profile: ProfileEntity) { profiles[profile.id] = profile }
    override suspend fun deleteProfile(id: String) { profiles.remove(id) }
    override suspend fun clearCache(serverId: String) {}
    override suspend fun clearIconOutbox(serverId: String) {}
    override suspend fun clearReminderLedger(serverId: String) {}
    override suspend fun clearHistory(serverId: String) {}
    override suspend fun putCache(entity: CacheEntity) {}
    override suspend fun cache(serverId: String, kind: String) = null
    override suspend fun putIconOutbox(entity: IconOutboxEntity) {}
    override suspend fun iconOutbox(serverId: String) = emptyList<IconOutboxEntity>()
    override suspend fun iconOutboxServerIds(): List<String> = emptyList()
    override suspend fun deleteIconOutboxForSubscription(serverId: String, subscriptionId: String) {}
    override suspend fun markIconOutboxAttempt(id: String, error: String) {}
    override suspend fun deleteIconOutbox(id: String) {}
    override suspend fun putReminderLedger(entity: ReminderLedgerEntity) {}
    override suspend fun reminderLedger(serverId: String) = emptyList<ReminderLedgerEntity>()
    override suspend fun reminderLedgerEntry(key: String) = null
    override suspend fun claimReminderLedger(key: String, now: Long, staleBefore: Long) = 0
    override suspend fun completeReminderLedger(key: String, firedAt: Long) = 0
    override suspend fun releaseReminderLedger(key: String) {}
    override suspend fun bumpReminderInterval(key: String, value: Long) {}
    override suspend fun putWriteJournal(entity: WriteJournalEntity) {}
    override suspend fun writeJournal(serverId: String) = emptyList<WriteJournalEntity>()
    override suspend fun putMigrationRun(entity: MigrationRunEntity) {}
    override suspend fun latestMigration(): MigrationRunEntity? = null
    override suspend fun putHistory(entry: HistoryCacheEntity) {}
    override suspend fun history(serverId: String, state: String) = emptyList<HistoryCacheEntity>()
}

/** Isolated mock server enforcing the Web/iOS once + deleteConfirmed protocol (422 on missing/false). */
class OnceDeleteProtocolTest {
    private lateinit var server: MockWebServer
    private lateinit var dao: ProtocolDao
    private lateinit var sessions: ProtocolSessionStore
    private lateinit var api: HttpApi
    private val json = Json { ignoreUnknownKeys = true }
    private val recorded = mutableListOf<String>()
    private val subscriptionId = "once-1"

    @Before fun setUp() {
        recorded.clear()
        server = MockWebServer()
        dao = ProtocolDao()
        sessions = ProtocolSessionStore()
        api = HttpApi(null, dao, sessions)
        dao.profiles["srv-a"] = ProfileEntity("srv-a", "A", server.url("/base/").toString().trimEnd('/'), "admin")
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path ?: ""
                val method = request.method ?: ""
                val body = request.body.readUtf8()
                val obj = runCatching { json.parseToJsonElement(body) as? JsonObject }.getOrNull()
                recorded += "$method $path $body"
                return when {
                    method == "POST" && path == "/base/api/subscriptions" -> handleOnceWrite(obj, create = true)
                    method == "PUT" && path == "/base/api/subscriptions/$subscriptionId" -> handleOnceWrite(obj, create = false)
                    method == "POST" && path == "/base/api/subscriptions/$subscriptionId/toggle-status" -> {
                        val active = obj?.get("isActive")?.jsonPrimitive?.booleanOrNull
                        val confirmed = obj?.get("deleteConfirmed")?.jsonPrimitive?.booleanOrNull == true
                        if (active == true) {
                            if (!confirmed) unprocessable("一次性自动删除订阅重新启用需要 deleteConfirmed=true")
                            else ok("""{"success":true}""")
                        } else ok("""{"success":true}""")
                    }
                    else -> MockResponse().setResponseCode(404).setBody("""{"success":false,"message":"not found"}""")
                }
            }
        }
    }

    @After fun tearDown() { server.shutdown() }

    private fun ok(body: String) = MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json").setBody(body)
    private fun unprocessable(message: String) = MockResponse().setResponseCode(422).setHeader("Content-Type", "application/json")
        .setBody("""{"success":false,"message":"$message"}""")

    private fun handleOnceWrite(obj: JsonObject?, create: Boolean): MockResponse {
        val once = obj?.get("subscriptionMode")?.jsonPrimitive?.let { runCatching { it.content }.getOrNull() } == "once"
        val action = obj?.get("expiryAction")?.jsonPrimitive?.content
        val confirmed = obj?.get("deleteConfirmed")
        if (once && action == "delete") {
            if (confirmed == null) return unprocessable("一次性自动删除需要 deleteConfirmed=true")
            if (confirmed.jsonPrimitive.booleanOrNull != true) return unprocessable("deleteConfirmed 不能为 false")
        }
        val id = if (create) "once-created" else subscriptionId
        return ok("""{"success":true,"subscription":{"id":"$id","name":"流量券","subscriptionMode":"once","expiryDay":"2027-12-31","expiryAction":"${action ?: "keep"}","deleteConfirmed":${confirmed?.jsonPrimitive?.booleanOrNull ?: false},"revision":2}}""")
    }

    private fun oncePayload(confirmed: Boolean? = null): JsonObject = buildJsonObject {
        put("name", "流量券"); put("subscriptionMode", "once")
        put("expiryDate", "2027-12-31"); put("expiryDay", "2027-12-31")
        put("expiryAction", "delete"); put("retentionDays", 7); put("autoRenew", false); put("isActive", true)
        put("currency", "CNY")
        if (confirmed != null) put("deleteConfirmed", confirmed)
    }

    @Test fun createOnceDeleteWithoutConfirmationIs422AndWithTrueSucceeds() = runTest {
        val missing = api.create("srv-a", oncePayload(null))
        assertTrue("expected Invalid 422, got $missing", missing is ApiResult.Invalid)
        assertEquals("一次性自动删除需要 deleteConfirmed=true", (missing as ApiResult.Invalid).message)
        val falseValue = api.create("srv-a", oncePayload(false))
        assertTrue(falseValue is ApiResult.Invalid)
        assertEquals("deleteConfirmed 不能为 false", (falseValue as ApiResult.Invalid).message)
        val accepted = api.create("srv-a", oncePayload(true))
        assertTrue(accepted is ApiResult.Success)
        assertEquals("once-created", (accepted as ApiResult.Success).value.id)
        assertEquals(3, recorded.size)
        assertTrue(recorded[0].contains("\"retentionDays\":7"))
        assertFalse(recorded[0].contains("deleteConfirmed"))
        assertTrue(recorded[2].contains("\"deleteConfirmed\":true"))
    }

    @Test fun updateOnceDeleteFollowsSameContract() = runTest {
        val missing = api.update("srv-a", subscriptionId, oncePayload(null))
        assertEquals("一次性自动删除需要 deleteConfirmed=true", (missing as? ApiResult.Invalid)?.message)
        val accepted = api.update("srv-a", subscriptionId, oncePayload(true))
        assertTrue(accepted is ApiResult.Success)
    }

    @Test fun toggleReactivationRequiresConfirmedFlagAndNeverSendsFalse() = runTest {
        val missing = api.toggleStatus("srv-a", subscriptionId, true)
        assertTrue(missing is ApiResult.Invalid)
        assertEquals("一次性自动删除订阅重新启用需要 deleteConfirmed=true", (missing as ApiResult.Invalid).message)
        assertFalse(recorded.last().contains("deleteConfirmed"))
        val accepted = api.toggleStatus("srv-a", subscriptionId, true, deleteConfirmed = true)
        assertTrue(accepted is ApiResult.Success)
        assertTrue(recorded.last().contains("\"deleteConfirmed\":true"))
        // Disabling never needs deleteConfirmed.
        val disable = api.toggleStatus("srv-a", subscriptionId, false)
        assertTrue(disable is ApiResult.Success)
        assertFalse(recorded.last().contains("deleteConfirmed"))
    }

    @Test fun isolatedServerFlowRejectsThenSucceedsAfterConfirmation() = runTest {
        val first = api.create("srv-a", oncePayload(null))
        val second = api.create("srv-a", oncePayload(true))
        val third = api.toggleStatus("srv-a", subscriptionId, true)
        val fourth = api.toggleStatus("srv-a", subscriptionId, true, deleteConfirmed = true)
        assertTrue(first is ApiResult.Invalid)
        assertTrue(second is ApiResult.Success)
        assertTrue(third is ApiResult.Invalid)
        assertTrue(fourth is ApiResult.Success)
        assertEquals(4, recorded.size)
    }
}
