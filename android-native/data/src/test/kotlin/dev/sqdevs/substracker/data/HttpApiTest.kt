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
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.port.ApiResult
import dev.sqdevs.substracker.domain.port.SessionStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

private class FakeSessionStore(initial: AuthSession? = null) : SessionStore {
    var session: AuthSession? = initial
    override suspend fun readSession(serverId: String) = session
    override suspend fun saveSession(serverId: String, session: AuthSession) { this.session = session }
    override suspend fun clearSession(serverId: String) { session = null }
}

private class FakeDao : SubsDao {
    val profiles = LinkedHashMap<String, ProfileEntity>()
    val cache = LinkedHashMap<String, CacheEntity>()
    override fun profilesFlow(): Flow<List<ProfileEntity>> = flowOf(profiles.values.toList())
    override suspend fun profiles() = profiles.values.toList()
    override suspend fun profile(id: String) = profiles[id]
    override suspend fun upsertProfile(profile: ProfileEntity) { profiles[profile.id] = profile }
    override suspend fun deleteProfile(id: String) { profiles.remove(id) }
    override suspend fun clearCache(serverId: String) { cache.keys.removeAll { it.startsWith("$serverId/") } }
    override suspend fun clearIconOutbox(serverId: String) {}
    override suspend fun clearReminderLedger(serverId: String) {}
    override suspend fun clearHistory(serverId: String) {}
    override suspend fun putCache(entity: CacheEntity) { cache["${entity.serverId}/${entity.kind}"] = entity }
    override suspend fun cache(serverId: String, kind: String) = cache["$serverId/$kind"]
    override suspend fun putIconOutbox(entity: IconOutboxEntity) {}
    override suspend fun iconOutbox(serverId: String) = emptyList<IconOutboxEntity>()
    override suspend fun iconOutboxServerIds(): List<String> = emptyList()
    override suspend fun deleteIconOutboxForSubscription(serverId: String, subscriptionId: String) {}
    override suspend fun markIconOutboxAttempt(id: String, error: String) {}
    override suspend fun deleteIconOutbox(id: String) {}
    override suspend fun putReminderLedger(entity: ReminderLedgerEntity) {}
    override suspend fun reminderLedger(serverId: String) = emptyList<ReminderLedgerEntity>()
    override suspend fun reminderLedgerEntry(key: String) = null
    override suspend fun putWriteJournal(entity: WriteJournalEntity) {}
    override suspend fun writeJournal(serverId: String) = emptyList<WriteJournalEntity>()
    override suspend fun putMigrationRun(entity: MigrationRunEntity) {}
    override suspend fun latestMigration(): MigrationRunEntity? = null
    override suspend fun putHistory(entry: HistoryCacheEntity) {}
    override suspend fun history(serverId: String, state: String) = emptyList<HistoryCacheEntity>()
}

class HttpApiTest {
    private lateinit var server: MockWebServer
    private lateinit var dao: FakeDao
    private lateinit var sessions: FakeSessionStore
    private lateinit var api: HttpApi
    private val base = "http://127.0.0.1:1" // replaced in setup

    @Before fun setUp() {
        server = MockWebServer()
        server.start()
        dao = FakeDao()
        sessions = FakeSessionStore()
        api = HttpApi(null, dao, sessions)
        dao.profiles["srv-a"] = ProfileEntity("srv-a", "A", server.url("/base/").toString().trimEnd('/'), "admin")
    }

    @After fun tearDown() { server.shutdown() }

    private fun enqueue(code: Int, body: String) { server.enqueue(MockResponse().setResponseCode(code).setHeader("Content-Type", "application/json").setBody(body)) }

    @Test fun loginPostsContractAndPreservesSubpath() = runTest {
        enqueue(200, """{"success":true,"token":"tok-login","expiresInSeconds":300,"expiresAt":"2027-01-01T00:00:00Z"}""")
        val res = api.login("${server.url("/base/")}", " admin ", "secret")
        assertTrue(res is ApiResult.Success)
        val req = server.takeRequest()
        assertEquals("POST", req.method)
        assertEquals("/base/api/login", req.path)
        assertEquals("bearer", req.getHeader("X-Auth-Mode"))
        assertEquals("application/json", req.getHeader("Accept"))
        val body = req.body.readUtf8()
        assertTrue(body.contains("\"returnToken\":true"))
        assertTrue(body.contains("\"username\":\"admin\""))
        assertEquals("tok-login", (res as ApiResult.Success).value.token)
    }

    @Test fun loginRejectsBadUrlAndShowsServerMessage() = runTest {
        val invalid = api.login("https://user:pass@example.com", "a", "b")
        assertTrue(invalid is ApiResult.Invalid)
        enqueue(401, """{"success":false,"message":"用户名或密码错误"}""")
        val wrong = api.login(server.url("/base/").toString(), "admin", "bad")
        assertTrue(wrong is ApiResult.Invalid)
        assertEquals("用户名或密码错误", (wrong as ApiResult.Invalid).message)
    }

    @Test fun authenticatedRequestsInjectHeadersAndParseBootstrap() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"success":true,"data":{"version":"1.2.3","serverTime":"2027-01-01T00:00:00Z","timezone":"Asia/Shanghai","config":{"TIMEZONE":"Asia/Shanghai"},"categories":["影音"],"subscriptions":[{"id":"s1","name":"Test","subscriptionMode":"once","expiryDay":"2027-01-02","amount":10,"currency":"CNY","reminderRules":[]}],"capabilities":{"subscriptionIcons":true,"subscriptionModes":{"version":1,"modes":["cycle","once"],"actions":["keep"],"retentionDays":7,"automationReady":true}}}}""")
        val res = api.fetchBootstrap("srv-a")
        assertTrue(res is ApiResult.Success)
        val b = (res as ApiResult.Success).value
        assertEquals("1.2.3", b.version)
        assertEquals(1, b.subscriptions.size)
        assertEquals("2027-01-02", b.subscriptions[0].expiryDay)
        assertTrue(b.subscriptionModesCapability!!.automationReady)
        val req = server.takeRequest()
        assertEquals("/base/api/mobile/bootstrap", req.path)
        assertEquals("Bearer tok", req.getHeader("Authorization"))
        assertEquals("1", req.getHeader("X-SubsTracker-Modes"))
    }

    @Test fun unauthorizedClearsNoLocalSessionByItself() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(401, """{"success":false,"message":"expired"}""")
        val res = api.list("srv-a")
        assertTrue(res is ApiResult.Unauthenticated)
        // ApiClient contract: caller handles clearing; HttpApi returns Unauthenticated for VM gating.
        assertEquals("tok", sessions.readSession("srv-a")?.token)
    }

    @Test fun conflictCarriesPayloadForIconResolution() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(409, """{"success":false,"message":"图标已被其他设备更新","iconState":{"revision":4,"icon":{"v":1,"mode":"symbol","value":"book","color":"teal"}}}""")
        val res = api.putIcon("srv-a", "s1", 3, "mut-1", SubscriptionIconPreference(1, "symbol", "play", "red"))
        assertTrue(res is ApiResult.Conflict)
        val conflict = res as ApiResult.Conflict
        assertEquals(4, (conflict.payload!!["iconState"] as kotlinx.serialization.json.JsonObject)["revision"]!!.toString().toInt())
        assertEquals("PUT", server.takeRequest().method)
    }

    @Test fun createAndDeleteUseExpectedEnvelopes() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"success":true,"subscription":{"id":"new-1","name":"New","subscriptionMode":"cycle","expiryDate":"2027-02-01","amount":12.5,"currency":"CNY"}}""")
        val created = api.create("srv-a", buildJsonObject { put("name", "New"); put("subscriptionMode", "cycle") })
        assertTrue(created is ApiResult.Success)
        assertEquals("new-1", (created as ApiResult.Success).value.id)
        enqueue(200, """{"success":true}""")
        val deleted = api.delete("srv-a", "new/1")
        assertTrue(deleted is ApiResult.Success)
        server.takeRequest()
        val del = server.takeRequest()
        assertEquals("/base/api/subscriptions/new%2F1", del.path)
        assertEquals("DELETE", del.method)
    }

    @Test fun nonJsonAndServerErrorsMapToProtocolOrFailure() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, "<html>not json</html>")
        assertTrue(api.list("srv-a") is ApiResult.ProtocolError)
        enqueue(503, """{"message":"unavailable"}""")
        assertTrue(api.list("srv-a") is ApiResult.Failure)
        enqueue(503, """{"message":"unavailable"}""")
        val write = api.create("srv-a", buildJsonObject { put("name", "x") })
        assertTrue(write is ApiResult.UnknownWrite)
    }

    @Test fun redirectsAreNotFollowedWithCredentials() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        server.enqueue(MockResponse().setResponseCode(302).setHeader("Location", "https://evil.example/steal"))
        val res = api.list("srv-a")
        assertTrue(res is ApiResult.ProtocolError)
        assertEquals(1, server.requestCount)
    }

    @Test fun logsAndBackupParseDynamicShapes() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"logs":[{"key":"k1","timestamp":"2027-01-01T00:00:00Z","subId":"s1","channel":"telegram","status":"failed","error":"x"}],"cursor":"c2","hasMore":true}""")
        val page = api.notifyLogs("srv-a", null, null, "failed", 50, null)
        assertTrue(page is ApiResult.Success)
        assertEquals("c2", (page as ApiResult.Success).value.cursor)
        enqueue(200, """{"format":"substracker-backup","subscriptions":[]}""")
        val export = api.exportBackup("srv-a", false)
        assertTrue(export is ApiResult.Success)
        assertTrue((export as ApiResult.Success).value.contains("substracker-backup"))
        enqueue(200, """{"success":true,"message":"完成","stats":{"subscriptions":2,"reminderRules":3,"categories":1,"configRestored":true,"secretsApplied":false,"icons":{"applied":2,"skipped":1,"conflicts":1,"failed":0}}}""")
        val restore = api.importBackup("srv-a", buildJsonObject { }, "merge", false)
        assertTrue(restore is ApiResult.Success)
        assertEquals(1, (restore as ApiResult.Success).value.icons!!.conflicts)
    }
}
