package dev.sqdevs.substracker_app.journeys

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import dev.sqdevs.substracker_app.BuildConfig
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Real MainActivity screenshot capture suite for iOS 1:1 parity review.
 * Saves PNGs + manifest.json + request counts to `files/ios-parity-capture/<scope>/`.
 */
@RunWith(AndroidJUnit4::class)
class ParityCaptureTest {
    @Test fun captureParityScreens() {
        // Return cleanly without emitting <skipped> when running inside native QA CI matrix.
        if (!BuildConfig.IOS_PARITY) return

        val args = InstrumentationRegistry.getArguments()
        val scope = args.getString("parity_scope") ?: "phone"
        val ctx = InstrumentationRegistry.getInstrumentation().targetContext
        val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
        val outDir = File(ctx.filesDir, "ios-parity-capture/$scope").apply { deleteRecursively(); mkdirs() }
        val captured = JSONArray()

        fun snap(id: String) {
            Thread.sleep(450)
            device.waitForIdle(1500)
            val ok = ParityTestSupport.capturePng(File(outDir, "$id.png"))
            assertTrue("Failed to capture $id", ok)
            captured.put(id)
        }

        val serverA = ParityFixtureServer("srv-a")
        try {
            if (scope == "phone") {
                // Unauth login light
                ParityTestSupport.seedAndStartServer(serverA, themeMode = "light", withModes = true, unauth = true)
                ParityTestSupport.launchMainAndWait("连接 SubsTracker").use {
                    assertNotNull("Expected login screen", device.wait(Until.findObject(By.textContains("服务器地址")), 8_000))
                    snap("M33-login-light")
                }

                // Auth light flow
                ParityTestSupport.seedAndStartServer(serverA, themeMode = "light", withModes = true)
                ParityTestSupport.launchMainAndWait("A-iCloud+ 家庭").use {
                    assertNotNull("Expected list item", device.wait(Until.findObject(By.textContains("A-iCloud+ 家庭")), 10_000))
                    snap("M37-list-light")

                    device.findObject(By.desc("筛选"))?.click()
                    assertNotNull("Expected filter sheet", device.wait(Until.findObject(By.text("筛选与排序")), 6_000))
                    snap("M41-filter-sheet")
                    device.pressBack()
                    device.wait(Until.hasObject(By.textContains("A-iCloud+ 家庭")), 6_000)

                    device.findObject(By.textContains("A-iCloud+ 家庭"))?.click()
                    assertNotNull("Expected detail", device.wait(Until.findObject(By.text("立即续订")), 8_000))
                    snap("M43-detail-light")

                    device.findObject(By.text("立即续订"))?.click()
                    assertNotNull("Expected renew sheet", device.wait(Until.findObject(By.text("确认续订")), 6_000))
                    snap("M51-renew-sheet")
                    device.pressBack()
                    device.wait(Until.hasObject(By.text("立即续订")), 6_000)

                    device.findObject(By.desc("管理提醒规则"))?.click()
                    assertNotNull("Expected reminder sheet", device.wait(Until.findObject(By.textContains("提醒规则")), 6_000))
                    snap("M69-reminders-sheet")
                    device.pressBack()
                    device.wait(Until.hasObject(By.text("立即续订")), 6_000)

                    device.pressBack()
                    assertNotNull("Expected list after back", device.wait(Until.findObject(By.textContains("A-GitHub Pro")), 6_000))

                    device.findObject(By.desc("新建订阅"))?.click()
                    assertNotNull("Expected create form", device.wait(Until.findObject(By.text("名称与图标")), 6_000))
                    snap("M66-create-form")
                    device.pressBack()
                    Thread.sleep(300)
                    device.findObject(By.text("放弃更改"))?.click()
                    device.wait(Until.hasObject(By.textContains("A-iCloud+ 家庭")), 6_000)

                    ParityTestSupport.findTab(device, "仪表盘")?.click()
                    assertNotNull("Expected dashboard", device.wait(Until.findObject(By.textContains("费用概览")), 8_000))
                    snap("M76-dashboard-light")

                    ParityTestSupport.findTab(device, "日志")?.click()
                    assertNotNull("Expected notify logs", device.wait(Until.findObject(By.text("通知日志")), 8_000))
                    snap("M79-logs-notify-light")

                    device.findObject(By.text("调度日志"))?.click()
                    device.wait(Until.hasObject(By.textContains("扫描")), 8_000)
                    snap("M81-logs-scheduler-light")

                    ParityTestSupport.findTab(device, "设置")?.click()
                    assertNotNull("Expected settings", device.wait(Until.findObject(By.text("账号与实例")), 8_000))
                    snap("M85-settings-light")

                    ParityTestSupport.scrollToAndFind(device, "通知渠道")?.click()
                    assertNotNull("Expected channels", device.wait(Until.findObject(By.text("Bark")), 8_000))
                    snap("M87-channels-light")

                    val barkItem = ParityTestSupport.scrollToAndFind(device, "Bark")
                        ?: device.findObject(By.textContains("Bark iOS"))
                    assertNotNull("Expected Bark row to click", barkItem)
                    barkItem?.click()
                    assertNotNull("Expected Bark detail", device.wait(Until.findObject(By.text("渠道字段")), 8_000))
                    snap("M88-bark-channel-light")
                }

                // Auth dark flow
                ParityTestSupport.seedAndStartServer(serverA, themeMode = "dark", withModes = true)
                ParityTestSupport.launchMainAndWait("A-iCloud+ 家庭").use {
                    assertNotNull("Expected dark list", device.wait(Until.findObject(By.textContains("A-iCloud+ 家庭")), 10_000))
                    snap("M47-list-dark")

                    device.findObject(By.textContains("A-iCloud+ 家庭"))?.click()
                    assertNotNull("Expected dark detail", device.wait(Until.findObject(By.text("立即续订")), 8_000))
                    snap("M48-detail-dark")

                    ParityTestSupport.findTab(device, "仪表盘")?.click()
                    assertNotNull("Expected dark dashboard", device.wait(Until.findObject(By.textContains("费用概览")), 8_000))
                    snap("M76-dashboard-dark")

                    ParityTestSupport.findTab(device, "设置")?.click()
                    assertNotNull("Expected dark settings", device.wait(Until.findObject(By.text("账号与实例")), 8_000))
                    snap("M85-settings-dark")
                }
            } else {
                // Pad unauth login light
                ParityTestSupport.seedAndStartServer(serverA, themeMode = "light", withModes = true, unauth = true)
                ParityTestSupport.launchMainAndWait("连接 SubsTracker").use {
                    assertNotNull("Expected pad login", device.wait(Until.findObject(By.textContains("服务器地址")), 8_000))
                    snap("P06-pad-login")
                }

                // Pad auth light
                ParityTestSupport.seedAndStartServer(serverA, themeMode = "light", withModes = true)
                ParityTestSupport.launchMainAndWait("A-iCloud+ 家庭").use {
                    assertNotNull("Expected pad list", device.wait(Until.findObject(By.textContains("A-iCloud+ 家庭")), 10_000))
                    snap("P01-pad-split-light")

                    device.findObject(By.textContains("A-iCloud+ 家庭"))?.click()
                    assertNotNull("Expected first selected detail", device.wait(Until.findObject(By.text("立即续订")), 8_000))
                    snap("P01b-pad-first-selected")

                    device.findObject(By.textContains("A-GitHub Pro"))?.click()
                    assertNotNull("Expected second selected detail", device.wait(Until.findObject(By.textContains("2027-01-02")), 8_000))
                    snap("P02-pad-second-selected")

                    ParityTestSupport.findTab(device, "仪表盘")?.click()
                    assertNotNull("Expected pad dashboard", device.wait(Until.findObject(By.textContains("费用概览")), 8_000))
                    snap("P07-pad-dashboard-light")

                    ParityTestSupport.findTab(device, "日志")?.click()
                    assertNotNull("Expected pad logs", device.wait(Until.findObject(By.text("通知日志")), 8_000))
                    snap("P09-pad-logs-light")

                    ParityTestSupport.findTab(device, "设置")?.click()
                    assertNotNull("Expected pad settings", device.wait(Until.findObject(By.text("账号与实例")), 8_000))
                    snap("P20-pad-settings-light")

                    ParityTestSupport.scrollToAndFind(device, "通知渠道")?.click()
                    assertNotNull("Expected pad channels", device.wait(Until.findObject(By.text("Bark")), 8_000))
                    val padBark = ParityTestSupport.scrollToAndFind(device, "Bark")
                        ?: device.findObject(By.textContains("Bark iOS"))
                    assertNotNull("Expected pad Bark row to click", padBark)
                    padBark?.click()
                    assertNotNull("Expected pad Bark detail", device.wait(Until.findObject(By.text("渠道字段")), 8_000))
                    snap("P21-pad-channels-light")
                }

                // Pad auth dark
                ParityTestSupport.seedAndStartServer(serverA, themeMode = "dark", withModes = true)
                ParityTestSupport.launchMainAndWait("A-iCloud+ 家庭").use {
                    assertNotNull("Expected dark pad list", device.wait(Until.findObject(By.textContains("A-iCloud+ 家庭")), 10_000))
                    snap("P01-pad-split-dark")

                    device.findObject(By.textContains("A-iCloud+ 家庭"))?.click()
                    assertNotNull("Expected dark pad detail", device.wait(Until.findObject(By.text("立即续订")), 8_000))
                    snap("P01b-pad-detail-dark")

                    ParityTestSupport.findTab(device, "仪表盘")?.click()
                    assertNotNull("Expected dark pad dashboard", device.wait(Until.findObject(By.textContains("费用概览")), 8_000))
                    snap("P07-pad-dashboard-dark")
                }
            }
            val manifest = JSONObject().apply {
                put("scope", scope)
                put("packageName", ctx.packageName)
                put("captures", captured)
                put("requestCount", serverA.recordedCalls().size)
                put("writeCount", serverA.writeCalls().size)
            }
            File(outDir, "manifest.json").writeText(manifest.toString(2))
        } finally {
            serverA.close()
        }
    }
}
