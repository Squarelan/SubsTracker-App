package dev.sqdevs.substracker_app.journeys

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.FrameLayout
import android.widget.TextView
import androidx.test.platform.app.InstrumentationRegistry
import dev.sqdevs.substracker.domain.logic.WidgetSnapshot
import dev.sqdevs.substracker.domain.model.ServerProfile
import dev.sqdevs.substracker.domain.logic.WidgetUpcomingItem
import dev.sqdevs.substracker_app.NativeWidgetStore
import dev.sqdevs.substracker_app.R
import dev.sqdevs.substracker_app.SubsTrackerApplication
import dev.sqdevs.substracker_app.WidgetViews
import dev.sqdevs.substracker_app.platform.AndroidSchedulerGateway
import dev.sqdevs.substracker_app.platform.ReminderAlarmReceiver
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class SystemIntegrationTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context: Context = instrumentation.targetContext

    @Before fun grantNotificationPermission() {
        if (Build.VERSION.SDK_INT >= 33) {
            runCatching {
                instrumentation.uiAutomation.grantRuntimePermission(
                    context.packageName, Manifest.permission.POST_NOTIFICATIONS,
                )
            }
        }
    }

    @Test fun widgetViewsBindPublicDataAndRedactPrivateSnapshot() {
        val publicSnapshot = WidgetSnapshot(
            updatedAt = "2027-01-01T00:00:00Z", currencySymbol = "¥", monthlyRecurring = 128.0,
            activeCount = 8, expiringSoonCount = 1,
            upcomingItems = listOf(
                WidgetUpcomingItem(id = "s1", name = "Netflix 家庭组", daysRemaining = 3, amountText = "¥68.00", deepLink = "substracker://sub/s1"),
                WidgetUpcomingItem(id = "s2", name = "GitHub", daysRemaining = 1, amountText = "¥28.00", deepLink = "substracker://sub/s2"),
            ),
        )
        NativeWidgetStore.save(context, publicSnapshot)
        val loaded = NativeWidgetStore.load(context)
        assertNotNull(loaded)
        val small = WidgetViews.small(context, loaded, 7).apply(context, FrameLayout(context))
        assertEquals("¥128", small.findViewById<TextView>(R.id.widget_small_amount).text.toString())
        assertEquals("活跃 8 · 临期 1", small.findViewById<TextView>(R.id.widget_small_counts).text.toString())
        assertEquals("Netflix 家庭组 · 3天", small.findViewById<TextView>(R.id.widget_small_next).text.toString())
        val medium = WidgetViews.medium(context, loaded, 7).apply(context, FrameLayout(context))
        assertEquals("月均 ¥128 · 临期 1", medium.findViewById<TextView>(R.id.widget_medium_summary).text.toString())
        assertEquals("Netflix 家庭组  ¥68.00", medium.findViewById<TextView>(R.id.widget_row_1_name).text.toString())
        assertEquals("3天", medium.findViewById<TextView>(R.id.widget_row_1_badge).text.toString())

        // Private snapshot must lose names/amount/items at store level, and render masked in both widgets.
        val privateSnapshot = publicSnapshot.copy(isPrivate = true)
        NativeWidgetStore.save(context, privateSnapshot)
        val stored = NativeWidgetStore.load(context)!!
        assertTrue(stored.isPrivate)
        assertNull(stored.serverId)
        assertTrue(stored.upcomingItems.isEmpty())
        assertEquals(0, stored.activeCount)
        val smallPrivate = WidgetViews.small(context, stored, 7).apply(context, FrameLayout(context))
        assertEquals("***", smallPrivate.findViewById<TextView>(R.id.widget_small_amount).text.toString())
        assertEquals("已锁定", smallPrivate.findViewById<TextView>(R.id.widget_small_counts).text.toString())
        val mediumPrivate = WidgetViews.medium(context, stored, 7).apply(context, FrameLayout(context))
        assertEquals("已锁定 · 打开应用查看", mediumPrivate.findViewById<TextView>(R.id.widget_medium_summary).text.toString())
        assertEquals("已锁定订阅", mediumPrivate.findViewById<TextView>(R.id.widget_medium_empty).text.toString())
    }

    @Test fun notificationChannelAndTestNotificationAreActive() {
        AndroidSchedulerGateway.ensureChannel(context)
        val manager = context.getSystemService(NotificationManager::class.java)!!
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = manager.getNotificationChannel(AndroidSchedulerGateway.CHANNEL_ID)
            assertNotNull(channel)
            assertEquals("订阅提醒", channel.name.toString())
            assertEquals(NotificationManager.IMPORTANCE_HIGH, channel.importance)
        }
        AndroidSchedulerGateway(context).sendTestNotification()
        val posted = awaitNotification(9001)
        assertNotNull("test notification not posted", posted)
        assertEquals("SubsTracker 测试通知", posted!!.extras.getString(Notification.EXTRA_TITLE))
        assertEquals(AndroidSchedulerGateway.CHANNEL_ID, posted.channelId)
        if (Build.VERSION.SDK_INT >= 26) {
            val channel = context.getSystemService(NotificationManager::class.java)?.getNotificationChannel(posted.channelId)
            assertEquals(NotificationManager.IMPORTANCE_HIGH, channel?.importance)
        }
    }

    @Test fun reminderReceiverPostsAndDeduplicatesSameLedgerKey() {
        val subId = "sub-integration"
        val serverId = "srv-integration"
        val ledgerKey = "once:integration-test-key-${System.currentTimeMillis()}"
        val app = context.applicationContext as SubsTrackerApplication
        // A04: the occurrence only fires for the currently active instance.
        runBlocking {
            app.graph.profiles.upsertProfile(ServerProfile(serverId, "Integration", "https://integration.example.test", "admin"))
            app.graph.profiles.setActive(serverId)
        }
        val intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
            action = "dev.sqdevs.substracker.INTEGRATION.${System.currentTimeMillis()}"
            putExtra("title", "续订测试提醒")
            putExtra("body", "Netflix 家庭组将在 3 天后到期")
            putExtra("deepLink", "substracker://sub/$subId?serverId=$serverId")
            putExtra("serverId", serverId)
            putExtra("subscriptionId", subId)
            putExtra("ruleId", "rule-1")
            putExtra("ledgerKey", ledgerKey)
            putExtra("requestCode", 4242)
        }
        context.sendBroadcast(intent)
        val id = (subId.hashCode() xor serverId.hashCode()) and 0x7fffffff
        val posted = awaitNotification(id)
        assertNotNull("reminder notification not posted", posted)
        assertEquals("续订测试提醒", posted!!.extras.getString(Notification.EXTRA_TITLE))
        assertTrue(posted.extras.getString(Notification.EXTRA_TEXT)!!.contains("Netflix 家庭组"))
        var firedAt: Long? = null
        val deadline = System.currentTimeMillis() + 3000
        while (System.currentTimeMillis() < deadline) {
            firedAt = runBlocking { app.graph.dao.reminderLedgerEntry(ledgerKey)?.firedAt }
            if (firedAt != null) break
            Thread.sleep(100)
        }
        assertNotNull("ledger firedAt not persisted", firedAt)
        val firstFiredAt = firedAt!!
        // Replaying the same occurrence must not re-trigger: ledger firedAt stays unchanged.
        context.sendBroadcast(intent)
        Thread.sleep(500)
        val second = runBlocking { app.graph.dao.reminderLedgerEntry(ledgerKey) }
        assertEquals(firstFiredAt, second?.firedAt)
    }

    @Test fun reminderReceiverDropsOccurrenceAfterSwitchingInstance() {
        val app = context.applicationContext as SubsTrackerApplication
        runBlocking {
            app.graph.profiles.upsertProfile(ServerProfile("srv-active", "Active", "https://active.example.test", "admin"))
            app.graph.profiles.setActive("srv-active")
        }
        val ledgerKey = "once:inactive-${System.currentTimeMillis()}"
        val subId = "sub-inactive"
        val serverId = "srv-inactive"
        val intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
            action = "dev.sqdevs.substracker.INACTIVE.${System.currentTimeMillis()}"
            putExtra("title", "旧实例提醒")
            putExtra("body", "不应发送")
            putExtra("deepLink", "substracker://sub/$subId?serverId=$serverId")
            putExtra("serverId", serverId)
            putExtra("subscriptionId", subId)
            putExtra("ruleId", "rule-1")
            putExtra("ledgerKey", ledgerKey)
            putExtra("requestCode", 4243)
        }
        context.sendBroadcast(intent)
        Thread.sleep(800)
        val id = (subId.hashCode() xor serverId.hashCode()) and 0x7fffffff
        val manager = context.getSystemService(NotificationManager::class.java)!!
        assertNull("stale instance occurrence must not post", manager.activeNotifications.firstOrNull { it.id == id })
        val ledger = runBlocking { app.graph.dao.reminderLedgerEntry(ledgerKey) }
        assertNull("dropped occurrence must not mark ledger fired", ledger?.firedAt)
    }

    private fun awaitNotification(id: Int): Notification? {
        val manager = context.getSystemService(NotificationManager::class.java)!!
        val deadline = System.currentTimeMillis() + 5000
        while (System.currentTimeMillis() < deadline) {
            val active = manager.activeNotifications.firstOrNull { it.id == id }
            if (active != null) return active.notification
            Thread.sleep(100)
        }
        return null
    }
}
