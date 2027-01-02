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
    override suspend fun saveSession(serverId: String, session: AuthSession): Boolean { this.session = session; return true }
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

    @Test fun fourModesCreateAndRenewPayloads() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        for (mode in listOf("cycle", "reset", "once", "lifetime")) {
            enqueue(200, """{"success":true,"subscription":{"id":"sub-$mode","name":"Mode $mode","subscriptionMode":"$mode","expiryDate":"2027-02-01","amount":12.5,"currency":"CNY"}}""")
            val created = api.create("srv-a", buildJsonObject { put("name", "Mode $mode"); put("subscriptionMode", mode) })
            assertTrue(created is ApiResult.Success)
            assertEquals(mode, (created as ApiResult.Success).value.subscriptionMode)
            val req = server.takeRequest()
            assertEquals("/base/api/subscriptions", req.path)
            assertTrue(req.body.readUtf8().contains("\"subscriptionMode\":\"$mode\""))
        }
        enqueue(200, """{"success":true,"subscription":{"id":"sub-cycle","name":"Mode cycle","subscriptionMode":"cycle","expiryDate":"2027-03-01","periodMultiplier":2}}""")
        val renewed = api.renew("srv-a", "sub-cycle", "2027-02-01", 25.0, 2, "manual")
        assertTrue(renewed is ApiResult.Success)
        assertEquals("2027-03-01", (renewed as ApiResult.Success).value.expiryDate)
        val req = server.takeRequest()
        assertEquals("/base/api/subscriptions/sub-cycle/renew", req.path)
        val body = req.body.readUtf8()
        assertTrue(body.contains("\"periodMultiplier\":2") && body.contains("\"amount\":25.0") && body.contains("\"paymentDate\":\"2027-02-01\""))
    }

    @Test fun historyAndRestoreContract() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"state":"archived","items":[{"id":"old-1","name":"Old","subscriptionMode":"cycle","expiryDate":"2026-12-01","revision":4}],"nextCursor":"c2","serverNow":"2027-01-01T00:00:00Z","retentionDays":7,"timezone":"Asia/Shanghai"}""")
        val page = api.history("srv-a", "archived", null, "Old", 30)
        assertTrue(page is ApiResult.Success)
        assertEquals("old-1", (page as ApiResult.Success).value.items.single().id)
        val histReq = server.takeRequest()
        assertTrue(histReq.path!!.startsWith("/base/api/subscription-history?"))
        assertTrue(histReq.path!!.contains("state=archived") && histReq.path!!.contains("q=Old"))
        enqueue(200, """{"success":true,"subscription":{"id":"old-1","name":"Old","subscriptionMode":"cycle","expiryDate":"2027-02-01","revision":5,"lifecycleState":"normal"}}""")
        val restored = api.restore("srv-a", "old-1", 4, "mut-restore-1")
        assertTrue(restored is ApiResult.Success)
        val req = server.takeRequest()
        assertEquals("/base/api/subscriptions/old-1/restore", req.path)
        val body = req.body.readUtf8()
        assertTrue(body.contains("\"expectedRevision\":4") && body.contains("\"mutationId\":\"mut-restore-1\""))
        enqueue(410, """{"success":false,"message":"恢复已过期"}""")
        val expired = api.restore("srv-a", "old-1", 4, "mut-restore-2")
        assertTrue(expired is ApiResult.Invalid)
        assertEquals("资源已过期或不可用", (expired as ApiResult.Invalid).message)
    }

    @Test fun iconConflictResolutionUsesLatestRevisionAndNewMutation() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(409, """{"success":false,"message":"icon conflict","iconState":{"revision":7,"icon":{"v":1,"mode":"symbol","value":"cloud","color":"blue"}}}""")
        val conflict = api.putIcon("srv-a", "s1", 6, "mut-old", SubscriptionIconPreference(1, "symbol", "book", "red"))
        assertTrue(conflict is ApiResult.Conflict)
        server.takeRequest()
        enqueue(200, """{"iconState":{"revision":8,"icon":{"v":1,"mode":"symbol","value":"book","color":"red"}}}""")
        val resolved = api.putIcon("srv-a", "s1", 7, "mut-new", SubscriptionIconPreference(1, "symbol", "book", "red"))
        assertTrue(resolved is ApiResult.Success)
        assertEquals(8, (resolved as ApiResult.Success).value.revision)
        val body = server.takeRequest().body.readUtf8()
        assertTrue(body.contains("\"expectedRevision\":7") && body.contains("\"mutationId\":\"mut-new\""))
    }

    @Test fun backupReplaceAndIncludeSecretsContract() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"format":"substracker-backup","subscriptions":[]}""")
        val export = api.exportBackup("srv-a", true)
        assertTrue(export is ApiResult.Success)
        assertTrue(server.takeRequest().path!!.endsWith("/base/api/backup?includeSecrets=1"))
        enqueue(200, """{"success":true,"message":"替换完成","stats":{"subscriptions":3,"reminderRules":4,"categories":2,"configRestored":true,"secretsApplied":true,"icons":{"applied":3,"skipped":0,"conflicts":0,"failed":0}}}""")
        val restore = api.importBackup("srv-a", buildJsonObject { put("format", "substracker-backup") }, "replace", true)
        assertTrue(restore is ApiResult.Success)
        assertEquals(3, (restore as ApiResult.Success).value.subscriptions)
        val req = server.takeRequest()
        assertEquals("/base/api/restore", req.path)
        val body = req.body.readUtf8()
        assertTrue(body.contains("\"mode\":\"replace\"") && body.contains("\"includeSecrets\":true"))
    }

    @Test fun reminderChannelAndCursorContracts() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"success":true}""")
        assertTrue(api.applyPresetReminders("srv-a", "s1") is ApiResult.Success)
        assertTrue(server.takeRequest().body.readUtf8().contains("\"preset\":true"))
        enqueue(200, """{"success":true,"rules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","matchMode":"exact","repeatUntil":"renewed","isEnabled":true}]}""")
        val rules = api.replaceReminders("srv-a", "s1", listOf(dev.sqdevs.substracker.domain.model.ReminderRule(id = "r1")))
        assertTrue(rules is ApiResult.Success)
        assertEquals(1, (rules as ApiResult.Success).value.size)
        val rr = server.takeRequest()
        assertEquals("PUT", rr.method)
        assertTrue(rr.body.readUtf8().contains("\"rules\""))
        enqueue(200, """{"success":true,"message":"测试通知发送成功"}""")
        val test = api.testChannel("srv-a", "telegram", linkedMapOf("TG_CHAT_ID" to "123", "CLEAR_SECRET_FIELDS" to listOf("TG_BOT_TOKEN")))
        assertTrue(test is ApiResult.Success)
        val tc = server.takeRequest()
        assertEquals("/base/api/test-notification", tc.path)
        val tcBody = tc.body.readUtf8()
        assertTrue(tcBody.contains("\"type\":\"telegram\"") && tcBody.contains("CLEAR_SECRET_FIELDS"))
        enqueue(200, """{"logs":[{"key":"k2","timestamp":"2027-01-01T01:00:00Z","subId":"s1","channel":"bark","status":"success"}],"cursor":"c3","hasMore":false}""")
        val logs = api.notifyLogs("srv-a", "s1", "bark", "success", 20, "c2")
        assertTrue(logs is ApiResult.Success)
        val lr = server.takeRequest()
        assertTrue(lr.path!!.contains("cursor=c2") && lr.path!!.contains("limit=20") && lr.path!!.contains("channel=bark"))
    }

    @Test fun faultAndStatusMappingMatrix() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(404, """{"success":false,"message":"missing"}""")
        assertTrue(api.list("srv-a") is ApiResult.Invalid)
        enqueue(410, """{"success":false}""")
        assertEquals("资源已过期或不可用", (api.list("srv-a") as ApiResult.Invalid).message)
        enqueue(403, """{"success":false}""")
        assertTrue(api.list("srv-a") is ApiResult.Forbidden)
        enqueue(401, """{"success":false}""")
        assertTrue(api.list("srv-a") is ApiResult.Unauthenticated)
        enqueue(429, """{"success":false,"message":"慢一点"}""")
        val limited = api.list("srv-a") as ApiResult.Failure
        assertEquals(429, limited.status)
        assertEquals("慢一点", limited.message)
        enqueue(503, """{"success":false}""")
        val unavailable = api.list("srv-a") as ApiResult.Failure
        assertEquals(503, unavailable.status)
        enqueue(500, """oops""")
        assertEquals(500, (api.list("srv-a") as ApiResult.Failure).status)
        enqueue(200, """not json""")
        assertTrue(api.list("srv-a") is ApiResult.ProtocolError)
        enqueue(302, "")
        // Location header absent still maps to protocol error for redirects
        assertTrue(api.list("srv-a") is ApiResult.ProtocolError)

        // Writes treat 503/500 as unknown outcomes and 429 as retryable failure.
        enqueue(503, """{"success":false}""")
        assertTrue(api.toggleStatus("srv-a", "s1", false) is ApiResult.UnknownWrite)
        enqueue(500, """{"success":false}""")
        assertTrue(api.createCategory("srv-a", "x") is ApiResult.UnknownWrite)
        enqueue(429, """{"success":false,"message":"later"}""")
        assertTrue(api.createCategory("srv-a", "x") is ApiResult.Failure)
    }

    @Test fun categoryPaymentToggleNotifyAndReminderEndpointsContract() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"success":true}""")
        assertTrue(api.toggleStatus("srv-a", "s1", false) is ApiResult.Success)
        var req = server.takeRequest(); assertEquals("/base/api/subscriptions/s1/toggle-status", req.path); assertTrue(req.body.readUtf8().contains("\"isActive\":false"))
        enqueue(200, """{"success":true}""")
        assertTrue(api.createCategory("srv-a", "影音") is ApiResult.Success)
        req = server.takeRequest(); assertEquals("/base/api/categories", req.path); assertTrue(req.body.readUtf8().contains("影音"))
        enqueue(200, """{"success":true}""")
        assertTrue(api.updatePayment("srv-a", "s1", "p1", buildJsonObject { put("amount", 12.0); put("note", "n") }) is ApiResult.Success)
        req = server.takeRequest(); assertEquals("/base/api/subscriptions/s1/payments/p1", req.path); assertEquals("PUT", req.method)
        enqueue(200, """{"success":true}""")
        assertTrue(api.deletePayment("srv-a", "s1", "p1") is ApiResult.Success)
        req = server.takeRequest(); assertEquals("/base/api/subscriptions/s1/payments/p1", req.path); assertEquals("DELETE", req.method)
        enqueue(200, """{"success":true,"message":"sent"}""")
        val tested = api.testNotify("srv-a", "s1")
        assertTrue(tested is ApiResult.Success)
        req = server.takeRequest(); assertEquals("/base/api/subscriptions/s1/test-notify", req.path)
        enqueue(200, """{"success":true,"rules":[{"id":"r1","type":"before_expiry","value":3,"unit":"days","isEnabled":true}]}""")
        val rules = api.getReminders("srv-a", "s1") as ApiResult.Success
        assertEquals(1, rules.value.size); req = server.takeRequest(); assertEquals("/base/api/subscriptions/s1/reminders", req.path)
        enqueue(200, """{"success":true,"rule":{"id":"r1","type":"before_expiry","value":5,"unit":"days","isEnabled":true}}""")
        val updatedRule = api.updateReminderRule("srv-a", "s1", "r1", buildJsonObject { put("value", 5) }) as ApiResult.Success
        assertEquals(5, updatedRule.value.value); req = server.takeRequest(); assertEquals("/base/api/subscriptions/s1/reminders/r1", req.path)
        enqueue(200, """{"success":true}""")
        assertTrue(api.deleteReminderRule("srv-a", "s1", "r1") is ApiResult.Success)
        req = server.takeRequest(); assertEquals("/base/api/subscriptions/s1/reminders/r1", req.path); assertEquals("DELETE", req.method)
    }

    @Test fun historyPaginationCursorAndMalformedItemsAreTolerated() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        enqueue(200, """{"items":[{"id":"h1","name":"One","lifecycleState":"trashed","expiryDay":"2027-01-01","revision":2},{"bad":true}],"nextCursor":"cur-2","serverNow":"2027-01-01T00:00:00Z","retentionDays":7,"timezone":"Asia/Shanghai"}""")
        val first = api.history("srv-a", "trashed", null, "One", 20) as ApiResult.Success
        assertTrue(first.value.items.any { it.id == "h1" && it.name == "One" })
        assertEquals("cur-2", first.value.nextCursor)
        var req = server.takeRequest()
        assertTrue(req.path!!.contains("/api/subscription-history"))
        assertTrue(req.path!!.contains("state=trashed") && req.path!!.contains("limit=20") && req.path!!.contains("q=One"))
        enqueue(200, """{"items":[{"id":"h2","name":"Two","lifecycleState":"archived","revision":3}],"nextCursor":null,"retentionDays":30}""")
        val second = api.history("srv-a", "archived", "cur-2", null, 20) as ApiResult.Success
        assertEquals("h2", second.value.items.single().id)
        assertTrue(second.value.nextCursor == null)
        req = server.takeRequest()
        assertTrue(req.path!!.contains("cursor=cur-2") && req.path!!.contains("state=archived"))
        enqueue(200, """{"success":true,"subscription":{"id":"h2","name":"Two","lifecycleState":"normal","revision":4}}""")
        val restored = api.restore("srv-a", "h2", 3, "mut-restore") as ApiResult.Success
        assertEquals(4, restored.value.revision)
        req = server.takeRequest()
        assertEquals("/base/api/subscriptions/h2/restore", req.path)
        val body = req.body.readUtf8()
        assertTrue(body.contains("\"expectedRevision\":3") && body.contains("\"mutationId\":\"mut-restore\""))
    }

    @Test fun getRemindersRejectsAll5MalformedContractCases() = runTest {
        sessions.saveSession("srv-a", AuthSession("tok", "2099-01-01T00:00:00Z", 999999))
        val errors = listOf(
            """{"success":false,"rules":[]}""",
            """{"success":true}""",
            """{"rules":null}""",
            """{"rules":[{"id":"r1","type":"before_expiry","value":6,"unit":"hours","matchMode":"exact","isEnabled":false},null]}""",
            """{"rules":[{"id":"r1","type":"before_expiry","value":6,"unit":"hours","matchMode":"exact","isEnabled":false},{"id":"r1","type":"before_expiry","value":6,"unit":"hours","matchMode":"exact","isEnabled":false}]}""",
        )
        errors.forEach { body ->
            enqueue(200, body)
            val res = api.getReminders("srv-a", "s1")
            assertTrue("Expected failure for $body but got $res", res !is ApiResult.Success)
        }
        enqueue(200, """{"success":true,"rules":[]}""")
        val emptyOk = api.getReminders("srv-a", "s1")
        assertTrue(emptyOk is ApiResult.Success && emptyOk.value.isEmpty())
        enqueue(200, """{"success":true}""")
        val badReplace = api.replaceReminders("srv-a", "s1", emptyList())
        assertTrue("replaceReminders must not fake success when rules missing", badReplace !is ApiResult.Success)
    }

    @Test fun safeConfigParsesTopLevelEnvelopeAndPartialTemplates() {
        val json = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }
        val topLevel = """{"TIMEZONE":"Asia/Shanghai","REMINDER_RULE_TEMPLATES":[{"id":"six","name":"提前六小时","rules":[{"type":"before_expiry","unit":"hours","value":6,"matchMode":"exact","isEnabled":true}]}]}"""
        val env = """{"success":true,"config":{"TIMEZONE":"Asia/Shanghai","REMINDER_RULE_TEMPLATES":[{"id":"mix","name":"混合","rules":[{"type":"on_expiry","unit":"days","value":0},{"type":"after_expiry","repeatInterval":24}]}]}}"""
        val partial = """{"TIMEZONE":"Asia/Shanghai","REMINDER_RULE_TEMPLATES":[{"id":"six","name":"提前六小时","rules":[{"type":"before_expiry","unit":"hours","value":6}]},null]}"""
        assertEquals(1, dev.sqdevs.substracker.domain.model.SafeConfig(json.decodeFromString(topLevel)).reminderRuleTemplates.size)
        assertEquals(2, dev.sqdevs.substracker.domain.model.SafeConfig(json.decodeFromString(env)).reminderRuleTemplates.first().rules.size)
        assertEquals(1, dev.sqdevs.substracker.domain.model.SafeConfig(json.decodeFromString(partial)).reminderRuleTemplates.size)
    }
}
