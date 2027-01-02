package dev.sqdevs.substracker_app.journeys

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.store.DataStoreSettingsStore
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker_app.AppViewModel
import dev.sqdevs.substracker_app.SubsTrackerApplication
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.time.Instant
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

@RunWith(AndroidJUnit4::class)
class SessionIsolationTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val app get() = context.applicationContext as SubsTrackerApplication

    private fun resetStorage() {
        runBlocking {
            withContext(Dispatchers.IO) { app.graph.database.clearAllTables() }
            app.graph.profiles.profiles().forEach { app.graph.sessions.clearSession(it.id) }
            DataStoreSettingsStore(context).clearAll()
        }
    }

    private fun bootstrapJson(version: String, subName: String): String {
        val data = BootstrapData(
            version = version, serverTime = "2027-01-02T00:00:00Z", timezone = "Asia/Shanghai",
            config = buildJsonObject { put("TIMEZONE", "Asia/Shanghai"); put("NOTIFY_HOURS", JsonArray(emptyList())) },
            categories = listOf("影音"),
            subscriptions = listOf(dev.sqdevs.substracker.domain.model.Subscription(
                id = "sub-1", name = subName, subscriptionMode = "cycle", expiryDate = "2027-02-01", expiryDay = "2027-02-01",
                amount = 10.0, currency = "CNY", revision = 1,
            )),
        )
        return Json { encodeDefaults = true }.encodeToString(BootstrapData.serializer(), data)
    }

    private fun dispatcherFor(
        version: String, subName: String,
        loginCount: AtomicInteger? = null,
        bootstrapGate: (() -> Unit)? = null,
        bootstrapMode: () -> Int = { 200 },
    ) = object : Dispatcher() {
        override fun dispatch(request: RecordedRequest): MockResponse {
            val path = request.path ?: ""
            return when {
                path.endsWith("/api/login") -> {
                    val n = loginCount?.incrementAndGet() ?: 1
                    MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json")
                        .setBody("""{"success":true,"token":"tok-$n","expiresInSeconds":2592000}""")
                }
                path.endsWith("/api/auth/refresh") -> MockResponse().setResponseCode(401).setBody("""{"success":false}""")
                path.endsWith("/api/mobile/bootstrap") -> {
                    bootstrapGate?.invoke()
                    if (bootstrapMode() != 200) MockResponse().setResponseCode(401).setBody("""{"success":false}""")
                    else MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json")
                        .setBody("""{"success":true,"data":${bootstrapJson(version, subName)}}""")
                }
                path.endsWith("/api/dashboard/stats") -> MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json")
                    .setBody("""{"success":true,"data":{"monthlyExpense":{"amount":10,"trend":0,"trendDirection":"up"},"yearlyExpense":{"amount":10,"monthlyAverage":1},"recurringExpense":{"monthly":10,"yearly":10,"pricedCount":1},"activeSubscriptions":{"active":1,"total":1,"expiringSoon":0},"expenseByType":[],"expenseByCategory":[],"upcomingRenewals":[],"recentPayments":[],"timezone":"Asia/Shanghai"}}""")
                path.endsWith("/api/version") -> MockResponse().setResponseCode(200).setBody("""{"success":true,"version":"$version"}""")
                else -> MockResponse().setResponseCode(200).setBody("""{"success":true}""")
            }
        }
    }

    private fun seedProfile(id: String, url: String, token: String, version: String, subName: String) {
        val json = bootstrapJson(version, subName)
        runBlocking {
            app.graph.profiles.upsertProfile(ServerProfile(id, id, url, "admin"))
            app.graph.sessions.saveSession(id, AuthSession(token, Instant.now().plusSeconds(30L * 86400).toString(), 2592000))
            app.graph.dao.putCache(CacheEntity(id, "bootstrap", json, System.currentTimeMillis()))
        }
    }

    private fun waitUntil(timeoutMs: Long = 8000, cond: () -> Boolean): Boolean {
        val end = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < end) {
            if (cond()) return true
            Thread.sleep(50)
        }
        return cond()
    }

    private fun newVm(): AppViewModel {
        lateinit var vm: AppViewModel
        instrumentation.runOnMainSync { vm = AppViewModel(app) }
        return vm
    }

    private fun awaitReady(vm: AppViewModel, serverId: String) {
        assertTrue("VM did not become READY for $serverId, state=${vm.state.value.phase}/${vm.state.value.activeServerId}",
            waitUntil { vm.state.value.phase.name == "READY" && vm.state.value.activeServerId == serverId && vm.state.value.bootstrap != null })
    }

    @Test fun lateLoginAfterSwitchingToBIsIgnored() {
        resetStorage()
        val serverA = MockWebServer(); val serverB = MockWebServer()
        serverA.start(); serverB.start()
        try {
            val loginEntered = CountDownLatch(1)
            val releaseLogin = CountDownLatch(1)
            serverA.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    return if ((request.path ?: "").endsWith("/api/login")) {
                        loginEntered.countDown()
                        releaseLogin.await(5, TimeUnit.SECONDS)
                        MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json")
                            .setBody("""{"success":true,"token":"tok-late","expiresInSeconds":2592000}""")
                    } else dispatcherFor("1.0-A", "A 订阅").dispatch(request)
                }
            }
            serverB.dispatcher = dispatcherFor("2.0-B", "B 订阅")
            val urlA = serverA.url("/").toString().trimEnd('/')
            val urlB = serverB.url("/").toString().trimEnd('/')
            seedProfile("srv-a", urlA, "tok-a", "1.0-A", "A 订阅")
            seedProfile("srv-b", urlB, "tok-b", "2.0-B", "B 订阅")
            runBlocking { app.graph.profiles.setActive("srv-a") }

            val vm = newVm()
            awaitReady(vm, "srv-a")
            val profilesBefore = vm.state.value.profiles.map { it.id }.toSet()
            instrumentation.runOnMainSync { vm.login("New A", urlA, "another-user", "pw") }
            assertTrue("late login request did not start", loginEntered.await(4, TimeUnit.SECONDS))
            // User switches to B while A's login is still suspended.
            instrumentation.runOnMainSync { vm.switchServer("srv-b") }
            assertTrue(waitUntil { vm.state.value.activeServerId == "srv-b" })
            releaseLogin.countDown()
            Thread.sleep(600)
            instrumentation.runOnMainSync { }
            assertEquals("late login must not switch active instance", "srv-b", vm.state.value.activeServerId)
            assertEquals(profilesBefore, vm.state.value.profiles.map { it.id }.toSet())
            assertEquals("tok-a", runBlocking { app.graph.sessions.readSession("srv-a")?.token })
            assertEquals("tok-b", runBlocking { app.graph.sessions.readSession("srv-b")?.token })
        } finally { serverA.shutdown(); serverB.shutdown() }
    }

    @Test fun slowRefreshFromOldInstanceCannotOverwriteAfterSwitchToB() {
        resetStorage()
        val serverA = MockWebServer(); val serverB = MockWebServer()
        serverA.start(); serverB.start()
        try {
            val refreshEntered = CountDownLatch(1)
            val releaseRefresh = CountDownLatch(1)
            val blockNextBootstrap = AtomicBoolean(false)
            serverA.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    if ((request.path ?: "").endsWith("/api/mobile/bootstrap") && blockNextBootstrap.getAndSet(false)) {
                        refreshEntered.countDown()
                        releaseRefresh.await(5, TimeUnit.SECONDS)
                    }
                    return dispatcherFor("1.0-A", "A 慢缓存").dispatch(request)
                }
            }
            serverB.dispatcher = dispatcherFor("2.0-B", "B 实例")
            seedProfile("srv-a", serverA.url("/").toString().trimEnd('/'), "tok-a", "1.0-A", "A 慢缓存")
            seedProfile("srv-b", serverB.url("/").toString().trimEnd('/'), "tok-b", "2.0-B", "B 实例")
            runBlocking { app.graph.profiles.setActive("srv-a") }

            val vm = newVm()
            awaitReady(vm, "srv-a")
            blockNextBootstrap.set(true)
            instrumentation.runOnMainSync { vm.refreshAll() }
            assertTrue("slow refresh did not enter", refreshEntered.await(4, TimeUnit.SECONDS))
            instrumentation.runOnMainSync { vm.switchServer("srv-b") }
            assertTrue(waitUntil { vm.state.value.activeServerId == "srv-b" && vm.state.value.bootstrap?.version == "2.0-B" })
            releaseRefresh.countDown()
            Thread.sleep(700)
            instrumentation.runOnMainSync { }
            assertEquals("srv-b", vm.state.value.activeServerId)
            assertEquals("2.0-B", vm.state.value.bootstrap?.version)
            assertTrue(vm.state.value.bootstrap!!.subscriptions.any { it.name == "B 实例" })
        } finally { serverA.shutdown(); serverB.shutdown() }
    }

    @Test fun loginPersistsColdReopenThen401ReloginCountsExactlyTwoLogins() {
        resetStorage()
        val server = MockWebServer(); server.start()
        try {
            val loginCount = AtomicInteger(0)
            val bootstrapStatus = AtomicInteger(200)
            server.dispatcher = dispatcherFor("1.2.3", "登录订阅", loginCount = loginCount, bootstrapMode = { bootstrapStatus.get() })
            val url = server.url("/").toString().trimEnd('/')
            val vm = newVm()
            assertTrue(waitUntil { vm.state.value.phase.name == "NEED_LOGIN" && vm.state.value.loginVisible })
            instrumentation.runOnMainSync { vm.login("Home", url, "admin", "secret") }
            assertTrue("login did not reach READY, state=${vm.state.value.phase}/${vm.state.value.loginError}",
                waitUntil { vm.state.value.phase.name == "READY" && vm.state.value.activeServerId != null && vm.state.value.bootstrap != null })
            val profileId = vm.state.value.activeServerId!!
            assertEquals(1, loginCount.get())
            val stored = runBlocking { app.graph.sessions.readSession(profileId) }
            assertNotNull("session must be encrypted+verified on disk", stored)
            assertEquals("tok-1", stored?.token)

            // Cold reopen with a fresh ViewModel must not re-login.
            val vm2 = newVm()
            assertTrue(waitUntil { vm2.state.value.hasSession && vm2.state.value.activeServerId == profileId })
            Thread.sleep(500)
            assertEquals("cold reopen must not re-login", 1, loginCount.get())

            // Expired session: bootstrap 401 clears session and asks for password again.
            bootstrapStatus.set(401)
            instrumentation.runOnMainSync { vm2.refreshAll() }
            assertTrue(waitUntil { vm2.state.value.loginVisible && !vm2.state.value.hasSession })
            assertNull(runBlocking { app.graph.sessions.readSession(profileId) })

            // Same identity with new password authenticates once, keeping the same profile id.
            bootstrapStatus.set(200)
            instrumentation.runOnMainSync { vm2.login("Home", url, "admin", "new-secret") }
            awaitReady(vm2, profileId)
            assertEquals("only the explicit relogin increments /api/login", 2, loginCount.get())
            assertEquals("tok-2", runBlocking { app.graph.sessions.readSession(profileId)?.token })
            assertEquals(listOf(profileId), vm2.state.value.profiles.map { it.id })
        } finally { server.shutdown() }
    }
}
