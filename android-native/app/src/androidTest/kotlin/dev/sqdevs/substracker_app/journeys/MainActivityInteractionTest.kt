package dev.sqdevs.substracker_app.journeys

import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.store.DataStoreSettingsStore
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockMotion
import dev.sqdevs.substracker.domain.model.DockScrollMode
import dev.sqdevs.substracker.domain.model.DockSearch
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
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate

/**
 * Real MainActivity interaction journey on an isolated MockWebServer: persistent dock drag/switch,
 * list scroll compact, filter scope, calculator keypad and settings navigation. Used to verify
 * Preview5 behavior via actual touch input rather than static screenshots.
 */
@RunWith(AndroidJUnit4::class)
class MainActivityInteractionTest {
    @Test fun realMainActivityJourneyDockScrollFilterCalculatorSettings() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val device = UiDevice.getInstance(instrumentation)
        val app = context.applicationContext as SubsTrackerApplication
        val store = DataStoreSettingsStore(context)
        val server = MockWebServer()
        server.start()
        try {
            val zone = "Asia/Shanghai"
            val subs = (1..8).map { i ->
                val expiry = LocalDate.now().plusDays((i * 3).toLong()).toString()
                Subscription(
                    id = "p5-s$i", name = if (i == 1) "Netflix 家庭组" else "服务 $i",
                    subscriptionMode = "cycle", customType = "工具", category = if (i % 2 == 0) "影音" else "工作",
                    expiryDate = expiry, expiryDay = expiry, amount = 10.0 * i, currency = "CNY", revision = 1,
                )
            }
            val bootstrap = BootstrapData(
                version = "1.2.3", serverTime = "2027-01-02T00:00:00Z", timezone = zone,
                config = buildJsonObject { put("TIMEZONE", zone); put("NOTIFY_HOURS", JsonArray(emptyList())) },
                categories = listOf("影音", "工作"), subscriptions = subs,
            )
            val bootstrapJson = Json { encodeDefaults = true }.encodeToString(BootstrapData.serializer(), bootstrap)
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    val path = request.path ?: ""
                    val body = when {
                        path.endsWith("/api/mobile/bootstrap") -> """{"success":true,"data":$bootstrapJson}"""
                        path.endsWith("/api/dashboard/stats") -> """{"success":true,"data":{"monthlyExpense":{"amount":318,"trend":12.5,"trendDirection":"up"},"yearlyExpense":{"amount":1520,"monthlyAverage":126.7},"recurringExpense":{"monthly":128,"yearly":1536,"pricedCount":2},"activeSubscriptions":{"active":8,"total":8,"expiringSoon":1},"expenseByType":[],"expenseByCategory":[],"upcomingRenewals":[],"recentPayments":[],"timezone":"Asia/Shanghai"}}"""
                        path.endsWith("/api/version") -> """{"success":true,"version":"1.2.3"}"""
                        else -> """{"success":true}"""
                    }
                    return MockResponse().setResponseCode(200).setHeader("Content-Type", "application/json").setBody(body)
                }
            }
            val prefs = NavigationPreferences.DEFAULT.copy(
                floating = true, labels = DockLabels.BOTH, search = DockSearch.DETACHED,
                scroll = DockScrollMode.COMPACT, height = 64, widthPercent = 94, bottomGap = 14,
                motion = DockMotion.BOUNCY, drag = true,
            )
            runBlocking {
                withContext(Dispatchers.IO) { app.graph.database.clearAllTables() }
                store.clearAll()
                app.graph.profiles.upsertProfile(ServerProfile("p5-live", "Interaction QA", server.url("/").toString().trimEnd('/'), "admin"))
                app.graph.profiles.setActive("p5-live")
                app.graph.sessions.saveSession("p5-live", AuthSession("p5-token", "2099-01-01T00:00:00Z", 999999))
                app.graph.dao.putCache(CacheEntity("p5-live", "bootstrap", bootstrapJson, System.currentTimeMillis()))
                store.saveString("subs_theme_preset", "vercel-black")
                store.saveBoolean("subs_theme_glass", true)
                store.saveBoolean("subs_biometric_lock_enabled", false)
                store.saveString("subs_navigation_v1", prefs.encode())
                store.saveString("subs_theme_mode", "light")
            }

            val scenario = ActivityScenario.launch(MainActivity::class.java)
            try {
                check(device.wait(Until.hasObject(By.textContains("Netflix 家庭组")), 15000)) { "subscriptions list not shown" }
                device.waitForIdle()
                // Large screens use the side rail + dual pane instead of the bottom dock; verify the
                // shared tab host exists and switches there, while the drag/keypad journey runs on phones.
                val largeScreen = context.resources.configuration.screenWidthDp >= 840
                if (largeScreen) {
                    check(device.wait(Until.hasObject(By.desc("设置")), 3000)) { "side rail settings not found" }
                    device.findObject(By.desc("设置"))?.click()
                    check(device.wait(Until.hasObject(By.textContains("当前实例")), 5000)) { "tablet settings pane not shown" }
                }
                if (!largeScreen) {
                // Detached dock search key opens the active search header (v1.1.0 parity).
                val detachedSearch = device.wait(Until.findObject(By.desc("搜索订阅")), 3000)
                check(detachedSearch != null) { "detached search button not found" }
                detachedSearch.click()
                check(device.wait(Until.hasObject(By.desc("取消搜索")), 3000)) { "active search header not shown" }
                device.findObject(By.desc("取消搜索"))?.click()
                check(device.wait(Until.hasObject(By.textContains("Netflix 家庭组")), 5000)) { "list not restored after search cancel" }
                device.waitForIdle()

                // Scroll list to exercise compact dock and header collapse, then return.
                device.swipe(540, 1500, 540, 600, 30)
                device.waitForIdle(); Thread.sleep(350)
                device.swipe(540, 700, 540, 1700, 30)
                device.waitForIdle(); Thread.sleep(350)

                // Drag continuously across the dock from 订阅 to 仪表盘: one gesture, spring settle.
                val subDock = device.wait(Until.findObject(By.desc("订阅")), 3000)
                val dashDock = device.findObject(By.desc("仪表盘"))
                check(subDock != null && dashDock != null) { "dock items not found" }
                val sx = subDock.visibleCenter.x; val sy = subDock.visibleCenter.y
                val dx = dashDock.visibleCenter.x
                device.swipe(sx, sy, dx, sy, 50)
                check(device.wait(Until.hasObject(By.textContains("仪表盘")), 5000)) { "dashboard not reached after dock drag" }
                device.waitForIdle(); Thread.sleep(500)

                // Switch to Settings via dock tap and open Appearance.
                val settingsDock = device.wait(Until.findObject(By.desc("设置")), 3000)
                check(settingsDock != null) { "settings dock not found" }
                settingsDock.click()
                // Wait for a settings-only row (not the dock label), then scroll to Appearance.
                check(device.wait(Until.hasObject(By.textContains("当前实例")), 5000)) { "settings not shown" }
                device.swipe(540, 1550, 540, 800, 30)
                device.waitForIdle(); Thread.sleep(350)
                val appearance = device.wait(Until.findObject(By.textStartsWith("主题、五套配色")), 3000)
                    ?: device.findObjects(By.textContains("外观与导航")).lastOrNull { it.isClickable }
                check(appearance != null) { "appearance row not found" }
                appearance.click()
                check(device.wait(Until.hasObject(By.text("主题与模式")), 5000)) { "appearance page not shown" }
                val back = device.wait(Until.findObject(By.desc("返回")), 3000)
                check(back != null) { "appearance back not found" }
                back.click()
                device.waitForIdle(); Thread.sleep(300)

                // Return to subscriptions.
                val subsDock = device.wait(Until.findObject(By.desc("订阅")), 3000)
                check(subsDock != null) { "subscriptions dock not found" }
                subsDock.click()
                check(device.wait(Until.hasObject(By.textContains("Netflix 家庭组")), 5000)) { "subscriptions not restored" }
                device.waitForIdle()

                // Create form + calculator keypad.
                val add = device.wait(Until.findObject(By.desc("新建订阅")), 3000)
                check(add != null) { "add action not found" }
                add.click()
                check(device.wait(Until.hasObject(By.desc("保存订阅")), 5000)) { "form not shown" }
                device.waitForIdle(); Thread.sleep(500)
                var calc = device.findObject(By.desc("打开计算器"))
                repeat(6) {
                    if (calc == null) {
                        device.swipe(540, 1500, 540, 800, 25)
                        device.waitForIdle(); Thread.sleep(450)
                        calc = device.findObject(By.desc("打开计算器"))
                    }
                }
                check(calc != null) { "calculator action not found" }
                calc.click()
                check(device.wait(Until.hasObject(By.text("金额计算器")), 3000)) { "calculator dialog not shown" }
                tapKey(device, "C"); tapKey(device, "1"); tapKey(device, "2"); tapKey(device, "+"); tapKey(device, "8")
                check(device.wait(Until.hasObject(By.text("= 20.00")), 3000)) { "live calculator result missing" }
                device.findObject(By.text("使用结果"))?.click()
                device.waitForIdle(); Thread.sleep(300)
                val formBack = device.wait(Until.findObject(By.desc("返回")), 3000)
                check(formBack != null) { "form back not found" }
                formBack.click()
                // Dirty form must ask before discarding; confirm discarding calculator result.
                val discard = device.wait(Until.findObject(By.text("放弃更改")), 5000)
                check(discard != null) { "discard confirmation not shown" }
                discard.click()
                check(device.wait(Until.hasObject(By.textContains("Netflix 家庭组")), 5000)) { "list not restored after form cancel" }
                }
            } finally {
                scenario.close()
            }
        } finally {
            server.shutdown()
        }
    }

    private fun tapKey(device: UiDevice, label: String) {
        // Calculator keys are clickable nodes; pick the last matching clickable node so form
        // fields with the same single digit/character are never tapped by mistake.
        val nodes: List<UiObject2> = device.findObjects(By.text(label))
        val target = nodes.lastOrNull { it.isClickable } ?: nodes.lastOrNull()
        check(target != null) { "calculator key '$label' not found" }
        target.click()
        device.waitForIdle()
        Thread.sleep(120)
    }
}
