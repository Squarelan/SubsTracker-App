package dev.sqdevs.substracker_app.journeys

import android.graphics.Bitmap
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.sqdevs.substracker.data.store.DataStoreSettingsStore
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker_app.MainActivity
import dev.sqdevs.substracker_app.SubsTrackerApplication
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream

/** Shared real-Activity bootstrap helper for iOS 1:1 parity instrumentation tests. */
object ParityTestSupport {
    fun seedAndStartServer(
        serverA: ParityFixtureServer,
        serverB: ParityFixtureServer? = null,
        themeMode: String = "light",
        withModes: Boolean = false,
        lockEnabled: Boolean = false,
        unauth: Boolean = false,
    ): String {
        val ctx = InstrumentationRegistry.getInstrumentation().targetContext
        val app = ctx.applicationContext as SubsTrackerApplication
        val store = DataStoreSettingsStore(ctx)
        serverA.reset(withModes = withModes)
        val urlA = serverA.start()
        val urlB = serverB?.let {
            it.reset(withModes = withModes)
            it.start()
        }
        runBlocking {
            withContext(Dispatchers.IO) { app.graph.database.clearAllTables() }
            store.clearAll()
            app.graph.profiles.profiles().forEach { app.graph.sessions.clearSession(it.id) }
            if (!unauth) {
                app.graph.profiles.upsertProfile(ServerProfile("srv-a", "实例 A（家庭）", urlA, "demo"))
                app.graph.sessions.saveSession("srv-a", AuthSession("tok-a", "2099-01-01T00:00:00Z", 999999))
                if (urlB != null) {
                    app.graph.profiles.upsertProfile(ServerProfile("srv-b", "实例 B（工作）", urlB, "work"))
                    app.graph.sessions.saveSession("srv-b", AuthSession("tok-b", "2099-01-01T00:00:00Z", 999999))
                }
                app.graph.profiles.setActive("srv-a")
            }
            store.saveString("subs_theme_preset", "vercel-black")
            store.saveBoolean("subs_theme_glass", true)
            store.saveBoolean("subs_biometric_lock_enabled", lockEnabled)
            store.saveString("subs_navigation_v1", NavigationPreferences.DEFAULT.encode())
            store.saveString("subs_theme_mode", themeMode)
        }
        return urlA
    }

    fun launchMainAndWait(waitText: String, timeoutMs: Long = 15_000): ActivityScenario<MainActivity> {
        val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
        val scenario = ActivityScenario.launch(MainActivity::class.java)
        device.wait(Until.hasObject(By.textContains(waitText)), timeoutMs)
        device.waitForIdle(2_000)
        Thread.sleep(600)
        return scenario
    }

    fun findTab(device: UiDevice, label: String): UiObject2? =
        device.findObject(By.text(label)) ?: device.findObject(By.desc(label))

    fun scrollToAndFind(device: UiDevice, text: String, maxSwipes: Int = 3): UiObject2? {
        device.findObject(By.text(text))?.let { return it }
        val w = device.displayWidth
        val h = device.displayHeight
        repeat(maxSwipes) {
            device.swipe(w / 2, (h * 3) / 4, w / 2, h / 3, 18)
            device.waitForIdle(800)
            device.wait(Until.findObject(By.text(text)), 1_200)?.let { return it }
        }
        return device.findObject(By.text(text))
    }

    fun capturePng(outFile: File): Boolean {
        val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
        outFile.parentFile?.mkdirs()
        val bmp = device.takeScreenshot() ?: return false
        return try {
            FileOutputStream(outFile).use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
            true
        } finally {
            bmp.recycle()
        }
    }

    fun setTheme(themeMode: String) {
        val ctx = InstrumentationRegistry.getInstrumentation().targetContext
        val store = DataStoreSettingsStore(ctx)
        runBlocking { store.saveString("subs_theme_mode", themeMode) }
    }
}
