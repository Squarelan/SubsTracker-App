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
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

private class ContractSessionStore(initial: AuthSession? = null) : SessionStore {
    var session: AuthSession? = initial
    override suspend fun readSession(serverId: String) = session
    override suspend fun saveSession(serverId: String, session: AuthSession): Boolean { this.session = session; return true }
    override suspend fun clearSession(serverId: String) { session = null }
}

private class ContractDao : SubsDao {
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

/**
 * Single-variable cross-checks for the Preview 3 device report's login/refresh anomaly:
 *  - expiresAt format (Z vs +08:00 offset vs absent/expiresInSeconds) is varied alone;
 *  - HTTP connection persistence (keep-alive vs Connection: close) is varied alone.
 * Session logic is only changed if one of these reproduces an immediate refresh or failed bootstrap.
 */
class LoginRefreshContractTest {
    private lateinit var server: MockWebServer
    private lateinit var dao: ContractDao
    private lateinit var sessions: ContractSessionStore
    private lateinit var api: HttpApi
    private val paths = mutableListOf<String>()

    @Before fun setUp() {
        server = MockWebServer()
        dao = ContractDao()
        sessions = ContractSessionStore()
        api = HttpApi(null, dao, sessions)
        dao.profiles["srv-a"] = ProfileEntity("srv-a", "A", server.url("/base/").toString().trimEnd('/'), "admin")
    }

    @After fun tearDown() { server.shutdown() }

    private fun dispatcher(
        loginBody: String,
        loginHeaders: Map<String, String> = emptyMap(),
    ) = object : Dispatcher() {
        override fun dispatch(request: RecordedRequest): MockResponse {
            val path = request.path ?: ""
            paths += path
            return when {
                path.endsWith("/api/login") -> MockResponse()
                    .setResponseCode(200)
                    .setHeader("Content-Type", "application/json")
                    .apply { loginHeaders.forEach { (k, v) -> setHeader(k, v) } }
                    .setBody(loginBody)
                path.endsWith("/api/auth/refresh") -> MockResponse()
                    .setResponseCode(200).setHeader("Content-Type", "application/json")
                    .setBody("""{"success":true,"token":"tok-refreshed","expiresInSeconds":3600}""")
                path.endsWith("/api/mobile/bootstrap") -> MockResponse()
                    .setResponseCode(200).setHeader("Content-Type", "application/json")
                    .setBody("""{"success":true,"data":{"version":"1.2.3","serverTime":"2027-01-01T00:00:00Z","timezone":"Asia/Shanghai","config":{},"categories":["影音"],"subscriptions":[{"id":"s1","name":"Test","subscriptionMode":"cycle","expiryDay":"2027-01-02","amount":10,"currency":"CNY"}]}}""")
                else -> MockResponse().setResponseCode(404).setHeader("Content-Type", "application/json").setBody("""{"success":false}""")
            }
        }
    }

    private suspend fun loginRefreshFlow(loginBody: String, connectionClose: Boolean = false): List<String> {
        paths.clear()
        val headers = if (connectionClose) mapOf("Connection" to "close") else emptyMap()
        server.dispatcher = dispatcher(loginBody, headers)
        val login = api.login(server.url("/base/").toString(), "admin", "secret")
        assertTrue("login failed: $login", login is ApiResult.Success)
        sessions.session = (login as ApiResult.Success).value
        val bootstrap = api.fetchBootstrap("srv-a")
        assertTrue("bootstrap failed: $bootstrap", bootstrap is ApiResult.Success)
        return paths.toList()
    }

    @Test fun offsetExpiresAtAloneDoesNotTriggerRefresh() = runTest {
        val paths = loginRefreshFlow("""{"success":true,"token":"tok-offset","expiresAt":"2099-01-01T00:00:00+08:00","expiresInSeconds":2592000}""")
        assertEquals(listOf("/base/api/login", "/base/api/mobile/bootstrap"), paths)
    }

    @Test fun zuluExpiresAtAloneDoesNotTriggerRefresh() = runTest {
        val paths = loginRefreshFlow("""{"success":true,"token":"tok-zulu","expiresAt":"2099-01-01T00:00:00Z","expiresInSeconds":2592000}""")
        assertEquals(listOf("/base/api/login", "/base/api/mobile/bootstrap"), paths)
    }

    @Test fun expiresInSecondsOnlyAloneDoesNotTriggerRefresh() = runTest {
        val paths = loginRefreshFlow("""{"success":true,"token":"tok-ttl","expiresInSeconds":2592000}""")
        assertEquals(listOf("/base/api/login", "/base/api/mobile/bootstrap"), paths)
    }

    @Test fun expiredOffsetExpiresAtTriggersExactlyOneRefreshThenBootstrap() = runTest {
        paths.clear()
        server.dispatcher = dispatcher("""{"success":true,"token":"tok-expired","expiresAt":"2020-01-01T00:00:00+08:00"}""")
        val login = api.login(server.url("/base/").toString(), "admin", "secret")
        assertTrue(login is ApiResult.Success)
        sessions.session = (login as ApiResult.Success).value
        val bootstrap = api.fetchBootstrap("srv-a")
        assertTrue("bootstrap failed after refresh: $bootstrap", bootstrap is ApiResult.Success)
        assertEquals(listOf("/base/api/login", "/base/api/auth/refresh", "/base/api/mobile/bootstrap"), paths)
        assertEquals("tok-refreshed", sessions.session?.token)
    }

    @Test fun connectionCloseAloneDoesNotBreakBootstrap() = runTest {
        val paths = loginRefreshFlow("""{"success":true,"token":"tok-close","expiresAt":"2099-01-01T00:00:00Z","expiresInSeconds":2592000}""", connectionClose = true)
        assertEquals(listOf("/base/api/login", "/base/api/mobile/bootstrap"), paths)
    }

    @Test fun bothOffsetExpiresAtAndConnectionCloseDoesNotTriggerRefresh() = runTest {
        val paths = loginRefreshFlow("""{"success":true,"token":"tok-both","expiresAt":"2099-01-01T00:00:00+08:00","expiresInSeconds":2592000}""", connectionClose = true)
        assertEquals(listOf("/base/api/login", "/base/api/mobile/bootstrap"), paths)
    }
}
