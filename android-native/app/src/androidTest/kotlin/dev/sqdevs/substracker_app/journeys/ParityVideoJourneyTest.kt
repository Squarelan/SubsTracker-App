package dev.sqdevs.substracker_app.journeys

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import dev.sqdevs.substracker_app.BuildConfig
import org.junit.Test
import org.junit.runner.RunWith

/** Paced real interactive flow intended to run under `adb shell screenrecord` with animations enabled. */
@RunWith(AndroidJUnit4::class)
class ParityVideoJourneyTest {
    @Test fun walkInteractiveParityFlow() {
        // Return cleanly without emitting <skipped> when running inside native QA CI matrix.
        if (!BuildConfig.IOS_PARITY) return
        val serverA = ParityFixtureServer("srv-a")
        try {
            ParityTestSupport.seedAndStartServer(serverA, themeMode = "light", withModes = true)
            val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
            ParityTestSupport.launchMainAndWait("A-iCloud+ 家庭").use {
                Thread.sleep(1000)
                device.findObject(By.textContains("A-iCloud+ 家庭"))?.click()
                device.wait(Until.hasObject(By.text("立即续订")), 8_000)
                Thread.sleep(1200)
                device.findObject(By.text("立即续订"))?.click()
                device.wait(Until.hasObject(By.text("确认续订")), 6_000)
                Thread.sleep(1000)
                device.pressBack()
                Thread.sleep(800)
                ParityTestSupport.findTab(device, "仪表盘")?.click()
                device.wait(Until.hasObject(By.textContains("费用概览")), 8_000)
                Thread.sleep(1200)
                ParityTestSupport.findTab(device, "日志")?.click()
                device.wait(Until.hasObject(By.text("通知日志")), 8_000)
                Thread.sleep(1200)
                ParityTestSupport.findTab(device, "设置")?.click()
                device.wait(Until.hasObject(By.text("账号与实例")), 8_000)
                Thread.sleep(1200)
            }
        } finally {
            serverA.close()
        }
    }
}
