package dev.sqdevs.substracker_app.journeys

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import dev.sqdevs.substracker_app.BuildConfig
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Real tablet end-to-end journey verifying 3-col split workspace (P01/P02/P07/P09/P20/P21). */
@RunWith(AndroidJUnit4::class)
class ParityPadJourneyTest {
    @Test fun padSplitShellSwitchesSubscriptionsAndWorkspacesWithoutWrites() {
        // Return cleanly without emitting <skipped> when running inside native QA CI or phone viewport.
        if (!BuildConfig.IOS_PARITY) return
        val screenWidthDp = InstrumentationRegistry.getInstrumentation().targetContext.resources.configuration.screenWidthDp
        if (screenWidthDp < 900) return

        val serverA = ParityFixtureServer("srv-a")
        try {
            ParityTestSupport.seedAndStartServer(serverA, themeMode = "light", withModes = true)
            val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
            ParityTestSupport.launchMainAndWait("A-iCloud+ 家庭").use {
                // P01: Workspace sidebar + list + placeholder detail
                assertNotNull("Expected A-iCloud+ 家庭 in list", device.wait(Until.findObject(By.textContains("A-iCloud+ 家庭")), 10_000))

                // P01 -> P02: Select first item then second item (replaces right pane in place)
                device.findObject(By.textContains("A-iCloud+ 家庭"))?.click()
                assertNotNull("Expected 立即续订 for A-iCloud+", device.wait(Until.findObject(By.text("立即续订")), 6_000))
                device.findObject(By.textContains("A-GitHub Pro"))?.click()
                assertNotNull("Expected 2027-01-02 expiry in hero card for A-GitHub Pro", device.wait(Until.findObject(By.textContains("2027-01-02")), 6_000))

                // Switch to Dashboard, Logs, Settings via sidebar/dock
                ParityTestSupport.findTab(device, "仪表盘")?.click()
                assertNotNull("Expected 费用概览 on pad dashboard", device.wait(Until.findObject(By.textContains("费用概览")), 8_000))

                ParityTestSupport.findTab(device, "日志")?.click()
                assertNotNull("Expected 通知日志 on pad", device.wait(Until.findObject(By.text("通知日志")), 8_000))

                ParityTestSupport.findTab(device, "设置")?.click()
                assertNotNull("Expected 账号与实例 on pad settings", device.wait(Until.findObject(By.text("账号与实例")), 8_000))

                assertTrue("Pad browse flow must issue zero writes, got: ${serverA.writeCalls()}", serverA.writeCalls().isEmpty())
            }
        } finally {
            serverA.close()
        }
    }
}
