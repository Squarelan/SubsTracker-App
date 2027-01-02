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
import dev.sqdevs.substracker.domain.model.AuthSession
import dev.sqdevs.substracker.domain.model.BootstrapData
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.data.db.CacheEntity
import dev.sqdevs.substracker.data.db.ReminderLedgerEntity
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.LocalDate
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

    private data class ReminderSeed(val serverId: String, val subId: String, val ruleId: String)

    private fun seedReminderInstance(
        serverId: String, subActive: Boolean = true, ruleEnabled: Boolean = true,
    ): ReminderSeed {
        val app = context.applicationContext as SubsTrackerApplication
        val subId = "sub-$serverId"
        val ruleId = "rule-1"
        val past = LocalDate.now().minusDays(2).toString()
        val sub = Subscription(
            id = subId, name = "Netflix 家庭组", subscriptionMode = "once", customType = "流媒体", category = "影音",
            expiryDate = past, expiryDay = past, amount = 68.0, currency = "CNY", revision = 3,
            isActive = subActive,
            reminderRules = listOf(ReminderRule(id = ruleId, type = "after_expiry", value = 0, unit = "hours", repeatInterval = 2, isEnabled = ruleEnabled)),
        )
        val bootstrap = BootstrapData(
            version = "1.2.3", serverTime = "2027-01-02T00:00:00Z", timezone = "Asia/Shanghai",
            config = buildJsonObject { put("TIMEZONE", "Asia/Shanghai"); put("NOTIFY_HOURS", JsonArray(emptyList())) },
            categories = listOf("影音"), subscriptions = listOf(sub),
        )
        val json = Json { encodeDefaults = true }.encodeToString(BootstrapData.serializer(), bootstrap)
        runBlocking {
            app.graph.profiles.upsertProfile(ServerProfile(serverId, "Reminder QA", "https://reminder.example.test", "admin"))
            app.graph.profiles.setActive(serverId)
            app.graph.sessions.saveSession(serverId, AuthSession("token-$serverId", "2099-01-01T00:00:00Z", 999999))
            app.graph.dao.putCache(CacheEntity(serverId, "bootstrap", json, System.currentTimeMillis()))
        }
        return ReminderSeed(serverId, subId, ruleId)
    }

    private fun setPlanGeneration(generation: String) {
        context.getSharedPreferences("native_reminder_plan", Context.MODE_PRIVATE)
            .edit().putString("plan_generation", generation).commit()
    }

    private fun reminderIntent(
        seed: ReminderSeed, ledgerKey: String, generation: String,
        scheduledAtMillis: Long = System.currentTimeMillis(), intervalStateKey: String? = null,
        title: String = "续订测试提醒", requestCode: Int = 4242,
    ): Intent = Intent(context, ReminderAlarmReceiver::class.java).apply {
        action = "dev.sqdevs.substracker.REMINDER.${seed.serverId}.${seed.subId}.${seed.ruleId}.$scheduledAtMillis"
        putExtra("title", title)
        putExtra("body", "Netflix 家庭组已逾期")
        putExtra("deepLink", "substracker://sub/${seed.subId}?serverId=${seed.serverId}")
        putExtra("serverId", seed.serverId)
        putExtra("subscriptionId", seed.subId)
        putExtra("ruleId", seed.ruleId)
        putExtra("ledgerKey", ledgerKey)
        putExtra("planGeneration", generation)
        putExtra("scheduledAtMillis", scheduledAtMillis)
        if (intervalStateKey != null) putExtra("intervalStateKey", intervalStateKey)
        putExtra("requestCode", requestCode)
    }

    private fun waitLedger(key: String, timeoutMs: Long = 4000): Long? {
        val app = context.applicationContext as SubsTrackerApplication
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            val entry = runBlocking { app.graph.dao.reminderLedgerEntry(key) }
            if ((entry?.firedAt ?: 0L) > 0L) return entry?.firedAt
            Thread.sleep(60)
        }
        return null
    }

    @Test fun reminderReceiverPostsAndDeduplicatesSameLedgerKey() {
        val app = context.applicationContext as SubsTrackerApplication
        val seed = seedReminderInstance("srv-dedupe")
        setPlanGeneration("gen-dedupe-1")
        val ledgerKey = "occ:${seed.serverId}|${seed.subId}|${seed.ruleId}|r3|${System.currentTimeMillis()}"
        val scheduled = System.currentTimeMillis()
        val intent = reminderIntent(seed, ledgerKey, "gen-dedupe-1", scheduled)
        context.sendBroadcast(intent)
        val id = (seed.subId.hashCode() xor seed.serverId.hashCode()) and 0x7fffffff
        val posted = awaitNotification(id)
        assertNotNull("reminder notification not posted", posted)
        assertEquals("续订测试提醒", posted!!.extras.getString(Notification.EXTRA_TITLE))
        assertTrue(posted.extras.getString(Notification.EXTRA_TEXT)!!.contains("Netflix 家庭组"))
        val firstFiredAt = waitLedger(ledgerKey)
        assertNotNull("ledger firedAt not persisted", firstFiredAt)
        // Replaying the same occurrence must not re-trigger or change firedAt.
        context.sendBroadcast(intent)
        Thread.sleep(400)
        val second = runBlocking { app.graph.dao.reminderLedgerEntry(ledgerKey) }
        assertEquals(firstFiredAt, second?.firedAt)
    }

    @Test fun intervalOccurrencesAreDedupedPerScheduledTimeAndUpdateIntervalProgress() {
        val app = context.applicationContext as SubsTrackerApplication
        val seed = seedReminderInstance("srv-interval")
        setPlanGeneration("gen-interval-1")
        val intervalKey = "${seed.serverId}|${seed.subId}|${seed.ruleId}|${LocalDate.now().minusDays(2)}|r3"
        val intervalStateKey = "interval:$intervalKey"
        val base = System.currentTimeMillis() - 4 * 3_600_000L
        val times = listOf(base, base + 2 * 3_600_000L, base + 4 * 3_600_000L)
        val keys = times.map { t -> "occ:${seed.serverId}|${seed.subId}|${seed.ruleId}|r3|${t / 1000}" }
        // 3 occurrences x 2 duplicate broadcasts each => exactly three delivered rows.
        times.forEachIndexed { i, t ->
            val it = reminderIntent(seed, keys[i], "gen-interval-1", t, intervalStateKey, requestCode = 4260 + i)
            context.sendBroadcast(it)
            context.sendBroadcast(it)
        }
        val deadline = System.currentTimeMillis() + 6000
        while (System.currentTimeMillis() < deadline) {
            val fired = runBlocking { keys.map { app.graph.dao.reminderLedgerEntry(it)?.firedAt } }
            if (fired.all { it != null && it > 0L }) break
            Thread.sleep(100)
        }
        val all = runBlocking { app.graph.dao.reminderLedger(seed.serverId) }
        val occRows = all.filter { it.key.startsWith("occ:") }
        assertEquals("only three occurrences should be delivered", 3, occRows.size)
        assertTrue(occRows.all { (it.firedAt ?: 0L) > 0L })
        val intervalRow = runBlocking { app.graph.dao.reminderLedgerEntry(intervalStateKey) }
        assertNotNull("interval progress row must exist", intervalRow)
        assertEquals("interval progress tracks the latest planned occurrence", times.last(), intervalRow?.firedAt)
        val before = occRows.map { it.key to it.firedAt }.toMap()
        keys.forEach { key -> context.sendBroadcast(reminderIntent(seed, key, "gen-interval-1", times.first(), intervalStateKey, requestCode = 4270)) }
        Thread.sleep(400)
        val after = runBlocking { app.graph.dao.reminderLedger(seed.serverId) }.filter { it.key.startsWith("occ:") }.associate { it.key to it.firedAt }
        assertEquals(before, after)
    }

    @Test fun reminderReceiverDropsStaleGenerationDisabledRuleInactiveSubscriptionAndOldInstance() {
        val app = context.applicationContext as SubsTrackerApplication
        val seed = seedReminderInstance("srv-stale")
        setPlanGeneration("gen-current")
        val id = (seed.subId.hashCode() xor seed.serverId.hashCode()) and 0x7fffffff
        val manager = context.getSystemService(NotificationManager::class.java)!!
        manager.cancelAll()

        // 1) stale plan generation (old alarm broadcast arriving late)
        val staleKey = "occ:stale-gen-${System.currentTimeMillis()}"
        context.sendBroadcast(reminderIntent(seed, staleKey, "gen-old"))
        Thread.sleep(350)
        assertNull(runBlocking { app.graph.dao.reminderLedgerEntry(staleKey)?.firedAt })

        // 2) disabled rule
        seedReminderInstance("srv-stale", subActive = true, ruleEnabled = false)
        setPlanGeneration("gen-current")
        val disabledKey = "occ:disabled-${System.currentTimeMillis()}"
        context.sendBroadcast(reminderIntent(seed, disabledKey, "gen-current"))
        Thread.sleep(350)
        assertNull(runBlocking { app.graph.dao.reminderLedgerEntry(disabledKey)?.firedAt })

        // 3) inactive subscription
        seedReminderInstance("srv-stale", subActive = false, ruleEnabled = true)
        setPlanGeneration("gen-current")
        val inactiveKey = "occ:inactive-${System.currentTimeMillis()}"
        context.sendBroadcast(reminderIntent(seed, inactiveKey, "gen-current"))
        Thread.sleep(350)
        assertNull(runBlocking { app.graph.dao.reminderLedgerEntry(inactiveKey)?.firedAt })

        // 4) occurrence for a different instance than active
        seedReminderInstance("srv-stale", subActive = true, ruleEnabled = true)
        runBlocking {
            app.graph.profiles.upsertProfile(ServerProfile("srv-other", "Other", "https://other.example.test", "admin"))
            app.graph.profiles.setActive("srv-other")
        }
        setPlanGeneration("gen-current")
        val oldInstanceKey = "occ:old-instance-${System.currentTimeMillis()}"
        context.sendBroadcast(reminderIntent(seed, oldInstanceKey, "gen-current"))
        Thread.sleep(350)
        assertNull(runBlocking { app.graph.dao.reminderLedgerEntry(oldInstanceKey)?.firedAt })
        assertNull("no stale notification should be posted", manager.activeNotifications.firstOrNull { it.id == id })
    }

    @Test fun reminderClaimIsAtomicRetryableAndReleasesOnFailure() {
        val app = context.applicationContext as SubsTrackerApplication
        val key = "occ:claim-test-${System.currentTimeMillis()}"
        val now = System.currentTimeMillis()
        runBlocking {
            app.graph.dao.putReminderLedger(ReminderLedgerEntity(
                key = key, serverId = "srv-claim", subscriptionId = "sub-claim", ruleId = "rule-1",
                scheduledAt = now, requestedAt = now, firedAt = null, planVersion = 1,
            ))
            assertEquals(1, app.graph.dao.claimReminderLedger(key, now, now - 60_000))
            assertEquals("second concurrent claim must fail", 0, app.graph.dao.claimReminderLedger(key, now + 1, now - 60_000))
            // Simulate failed notification: release claim, retry can claim again.
            app.graph.dao.releaseReminderLedger(key)
            assertEquals(1, app.graph.dao.claimReminderLedger(key, now + 2, now - 60_000))
            // Stale in-flight claim can be reclaimed after the stale window.
            assertEquals(1, app.graph.dao.claimReminderLedger(key, now + 120_000, now + 60_000))
            assertEquals(1, app.graph.dao.completeReminderLedger(key, now + 120_001))
            assertEquals("completed occurrence cannot be claimed again", 0, app.graph.dao.claimReminderLedger(key, now + 300_000, now + 200_000))
        }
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
