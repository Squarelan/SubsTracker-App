package dev.sqdevs.substracker_app.journeys

import android.graphics.Bitmap
import android.os.Build
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.store.DataStoreSettingsStore
import dev.sqdevs.substracker.design.glass.detectGlassEnvironment
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker_app.MainActivity
import dev.sqdevs.substracker_app.SubsTrackerApplication
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONObject
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File
import java.io.FileOutputStream
import java.time.LocalDate

/**
 * Real MainActivity path (not only isolated composables) for light/dark glass A/B and login brand.
 * On emulators the recorded environment is BASIC/fallback and is explicitly NOT reported as AGSL.
 */
@RunWith(AndroidJUnit4::class)
class MainActivityGlassCaptureTest {
    @Test fun captureRealMainActivityGlassAndLoginLightDark() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val device = UiDevice.getInstance(instrumentation)
        val app = context.applicationContext as SubsTrackerApplication
        val store = DataStoreSettingsStore(context)
        val outDir = File(context.filesDir, "capture-main").apply { deleteRecursively(); mkdirs() }
        val server = MockWebServer()
        server.start()
        val zone = "Asia/Shanghai"
        val future = LocalDate.now().plusDays(30).toString()
        val subscriptions = listOf(
            Subscription("p4-s1", "Netflix 家庭组", "cycle", "流媒体", "影音", expiryDate = future, expiryDay = future, amount = 68.0, currency = "CNY", revision = 2),
            Subscription("p4-s2", "GitHub Pro", "cycle", "开发工具", "工作", expiryDate = LocalDate.now().plusDays(7).toString(), expiryDay = LocalDate.now().plusDays(7).toString(), amount = 28.0, currency = "USD", revision = 1),
            Subscription("p4-s3", "Lifetime Vault", "lifetime", "工具", "工作", expiryDate = null, expiryDay = null, amount = 299.0, currency = "CNY", revision = 1),
        )
        val bootstrap = BootstrapData(
            version = "1.2.3", serverTime = "2027-01-02T00:00:00Z", timezone = zone,
            config = buildJsonObject { put("TIMEZONE", zone); put("NOTIFY_HOURS", kotlinx.serialization.json.JsonArray(emptyList())) },
            categories = listOf("影音", "工作"), subscriptions = subscriptions,
        )
        val bootstrapJson = Json { encodeDefaults = true }.encodeToString(BootstrapData.serializer(), bootstrap)
        val bootstrapDataObj = Json.parseToJsonElement(bootstrapJson) as JsonObject
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path ?: ""
                val body = when {
                    path.endsWith("/api/mobile/bootstrap") -> """{"success":true,"data":$bootstrapJson}"""
                    path.endsWith("/api/dashboard/stats") -> """{"success":true,"data":{"monthlyExpense":{"amount":318,"trend":12.5,"trendDirection":"up"},"yearlyExpense":{"amount":1520,"monthlyAverage":126.7},"recurringExpense":{"monthly":128,"yearly":1536,"pricedCount":2},"activeSubscriptions":{"active":2,"total":3,"expiringSoon":1},"expenseByType":[],"expenseByCategory":[],"upcomingRenewals":[],"recentPayments":[],"timezone":"Asia/Shanghai"}}"""
                    path.endsWith("/api/version") -> """{"success":true,"version":"1.2.3"}"""
                    else -> """{"success":true}"""
                }
                return MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json").setBody(body)
            }
        }
        runBlocking {
            withContext(Dispatchers.IO) { app.graph.database.clearAllTables() }
            store.clearAll()
            app.graph.profiles.upsertProfile(ServerProfile("p4-glass", "Glass QA", server.url("/").toString().trimEnd('/'), "admin"))
            app.graph.profiles.setActive("p4-glass")
            app.graph.sessions.saveSession("p4-glass", AuthSession("p4-token", "2099-01-01T00:00:00Z", 999999))
            app.graph.dao.putCache(CacheEntity("p4-glass", "bootstrap", bootstrapJson, System.currentTimeMillis()))
            store.saveString("subs_theme_preset", "vercel-black")
            store.saveBoolean("subs_theme_glass", true)
            store.saveBoolean("subs_biometric_lock_enabled", false)
            store.saveString("subs_navigation_v1", NavigationPreferences.DEFAULT.encode())
            store.saveString("subs_theme_mode", "light")
        }
        captureActivity(device, context, "light", "Glass QA", File(outDir, "light.png"))
        runBlocking { store.saveString("subs_theme_mode", "dark") }
        captureActivity(device, context, "dark", "Glass QA", File(outDir, "dark.png"))

        // Login screen in the real Activity for light/dark brand verification.
        runBlocking {
            app.graph.sessions.clearSession("p4-glass")
            app.graph.profiles.removeProfile("p4-glass")
            store.saveString("subs_theme_mode", "light")
        }
        captureActivity(device, context, "login-light", "连接 SubsTracker", File(outDir, "login-light.png"))
        runBlocking { store.saveString("subs_theme_mode", "dark") }
        captureActivity(device, context, "login-dark", "连接 SubsTracker", File(outDir, "login-dark.png"))

        val env = detectGlassEnvironment(context, glassEnabled = true, reduceMotion = false)
        val isEmulator = Build.FINGERPRINT.startsWith("generic") || Build.MODEL.contains("sdk_gphone", true) ||
            Build.HARDWARE.contains("ranchu") || Build.HARDWARE.contains("goldfish")
        val meta = JSONObject().apply {
            put("apiLevel", Build.VERSION.SDK_INT)
            put("model", "${Build.MANUFACTURER} ${Build.MODEL}")
            put("fingerprint", Build.FINGERPRINT)
            put("emulator", isEmulator)
            put("tier", env.tier.name)
            put("tierLabel", env.tier.label)
            put("degradationReason", env.reason ?: "none")
            put("agslPassed", !isEmulator && env.tier.name == "FULL")
            put("captures", org.json.JSONArray(listOf("light.png", "dark.png", "login-light.png", "login-dark.png")))
        }
        File(outDir, "metadata.json").writeText(meta.toString(2))
        server.shutdown()
    }

    private fun captureActivity(device: UiDevice, context: android.content.Context, name: String, waitText: String, out: File) {
        val scenario = ActivityScenario.launch(MainActivity::class.java)
        try {
            val found = device.wait(Until.hasObject(By.textContains(waitText)), 15000)
            check(found) { "MainActivity did not show '$waitText' for $name" }
            // Wait for the first frame of the target page, then require two identical app-owned frames.
            var previous: Bitmap? = null
            var saved = false
            for (attempt in 1..10) {
                device.waitForIdle()
                Thread.sleep(if (attempt == 1) 450 else 220)
                val pkg = device.currentPackageName
                val bmp = device.takeScreenshot() ?: error("screenshot null for $name")
                if (pkg != context.packageName) {
                    previous?.recycle(); previous = bmp
                    Thread.sleep(400)
                    continue
                }
                if (previous != null && previous!!.sameAs(bmp)) {
                    previous?.recycle()
                    FileOutputStream(out).use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
                    bmp.recycle()
                    saved = true
                    break
                }
                previous?.recycle(); previous = bmp
                Thread.sleep(180)
            }
            if (!saved) {
                val last = previous ?: error("no frame for $name")
                FileOutputStream(out).use { last.compress(Bitmap.CompressFormat.PNG, 100, it) }
                last.recycle()
            }
        } finally {
            scenario.close()
        }
    }
}
