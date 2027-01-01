package dev.sqdevs.substracker_app.journeys

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker.migration.LegacyMigrationReader
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class LegacyMigrationTest {
    @Test fun readsLegacyFlutterPrefsReadOnlyAndNeverExposesCredentials() {
        runBlocking {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val other = context.getSharedPreferences("substracker_prefs", Context.MODE_PRIVATE)
        prefs.edit().clear().commit()
        other.edit().clear().commit()
        val navRaw = """{"version":1,"order":["subscriptions","dashboard","logs","settings"]}"""
        prefs.edit()
            .putString("flutter.subs_server_profiles_v1", """[{"id":"srv-legacy","name":"旧实例","baseUrl":"https://legacy.example.test/base/","username":"legacy","lastSyncedAt":"2026-12-31T00:00:00Z"},{"id":"","name":"bad"},{"id":"no-url","name":"bad","baseUrl":""}]""")
            .putString("flutter.subs_active_server_id_v1", "srv-legacy")
            .putString("flutter.subs_theme_preset", "miku")
            .putString("flutter.subs_theme_mode", "dark")
            .putBoolean("flutter.subs_theme_glass", false)
            .putBoolean("flutter.subs_biometric_lock_enabled", true)
            .putString("flutter.subs_navigation_v1", navRaw)
            .putString("flutter.cache_bootstrap_srv-legacy", """{"timezone":"Asia/Shanghai","subscriptions":[{"id":"sub-legacy","name":"旧订阅","subscriptionMode":"cycle","expiryDate":"2027-02-01","iconState":{"revision":1,"icon":{"v":1,"mode":"auto"}}},{"id":"sub-local","name":"本地图标","subscriptionMode":"cycle","expiryDate":"2027-03-01"}]}""")
            .putLong("flutter.cache_bootstrap_ts_srv-legacy", 1700000000000L)
            .putString("flutter.cache_bootstrap_bad", "{not-json")
            .putString("flutter.cache_dashboard_v2_srv-legacy", """{"monthlyExpense":{"amount":12.0}}""")
            .putLong("flutter.cache_dashboard_ts_v2_srv-legacy", 1700000001000L)
            .putString("flutter.substracker.icon_sync.v1.9:srv-legacy", """{"confirmed":{"sub-legacy":{"revision":5,"icon":{"v":1,"mode":"symbol","value":"cloud","color":"blue"}}},"pending":{"sub-pending":{"subscriptionId":"sub-pending","expectedRevision":2,"mutationId":"mut-legacy-1","icon":{"v":1,"mode":"character","value":"云","color":"purple"},"createdAtMs":1700000002000}},"local":{"sub-local":{"v":1,"mode":"auto","color":"teal"}}}""")
            .putString("flutter.subs_reminder_ledger_v1_srv-legacy", """[{"id":7,"scheduledAtUtc":"2027-01-01T02:00:00Z","status":"consumed","onceKey":"srv|sub-legacy|rule-1|2027-02-01|Asia/Shanghai|2027-01-01|before_expiry:3:days:exact:once"}]""")
            .putString("flutter.subs_scheduled_notif_ids_srv-legacy", """[11,12]""")
            .putString("flutter.substracker_widget_snapshot", """{"schemaVersion":1,"updatedAt":"2027-01-01T00:00:00Z","timezone":"Asia/Shanghai","currencySymbol":"¥","monthlyRecurring":68.0,"monthlyPaid":12.0,"activeCount":1,"expiringSoonCount":1,"upcomingItems":[{"id":"sub-legacy","name":"旧订阅","daysRemaining":3,"expiryDate":"2027-02-01","amountText":"¥68","currency":"CNY","isOverdue":false,"deepLink":"substracker://sub/sub-legacy"}],"serverId":"srv-legacy","serverName":"旧实例","isPrivate":false}""")
            .putBoolean("flutter.subs_local_notifications_enabled", false)
            .putString("flutter.subs_update_ignored_version", "2.0.0")
            .putLong("flutter.subs_update_last_checked_ms", 1700000003000L)
            .putString("flutter.subs_last_reminder_sync_at", "2027-01-01T00:00:00Z")
            .putInt("flutter.subs_last_reminder_sync_count", 4)
            .putString("flutter.subs_mcp_token", "SHOULD_NOT_BE_READ")
            .commit()
        val snapshot = LegacyMigrationReader(context).inspect()
        assertEquals(1, snapshot.profiles.size)
        assertEquals("srv-legacy", snapshot.profiles[0].id)
        assertEquals("旧实例", snapshot.profiles[0].name)
        assertEquals("https://legacy.example.test/base", snapshot.profiles[0].baseUrl)
        assertEquals("srv-legacy", snapshot.activeServerId)
        assertEquals("miku", snapshot.themePreset)
        assertEquals("dark", snapshot.themeMode)
        assertEquals(false, snapshot.glassEnabled)
        assertEquals(true, snapshot.biometricLockEnabled)
        assertEquals(navRaw, snapshot.navigationRaw)
        assertEquals(setOf("srv-legacy"), snapshot.cachedBootstrapByServer.keys)
        assertFalse(snapshot.secureCredentialsReadable)
        assertTrue(snapshot.warnings.isEmpty())
        assertNull(snapshot.savedPresetRaw)
        // Cached bootstrap receives confirmed/local/pending icon state without changing server revision blindly.
        val adjusted = snapshot.cachedBootstrapByServer.getValue("srv-legacy")
        assertTrue(adjusted.contains("\"symbol\""))
        assertTrue(adjusted.contains("cloud"))
        assertTrue(adjusted.contains("\"teal\""))
        assertEquals(1700000000000L, snapshot.bootstrapTimestampsByServer["srv-legacy"])
        assertEquals("srv-legacy", snapshot.cachedDashboardByServer.keys.single())
        assertEquals(1700000001000L, snapshot.dashboardTimestampsByServer["srv-legacy"])
        val pending = snapshot.pendingIconsByServer.getValue("srv-legacy").single()
        assertEquals("sub-pending", pending.subscriptionId)
        assertEquals("mut-legacy-1", pending.mutationId)
        assertEquals(2, pending.expectedRevision)
        assertEquals("云", pending.icon.value)
        assertEquals("purple", pending.icon.color)
        val ledger = snapshot.reminderLedgerByServer.getValue("srv-legacy").single()
        assertEquals("consumed", ledger.status)
        assertEquals("sub-legacy", ledger.onceKey!!.split('|')[1])
        assertEquals(listOf(11, 12), snapshot.scheduledNotificationIdsByServer["srv-legacy"])
        assertEquals(false, snapshot.localNotificationsEnabled)
        assertEquals("2.0.0", snapshot.updateIgnoredVersion)
        assertEquals(1700000003000L, snapshot.updateLastCheckedMs)
        assertEquals("2027-01-01T00:00:00Z", snapshot.reminderSyncAt)
        assertEquals(4, snapshot.reminderSyncCount)
        assertNotNull(snapshot.widgetSnapshotRaw)
        val widget = dev.sqdevs.substracker.domain.logic.WidgetSnapshot.decode(snapshot.widgetSnapshotRaw)
        assertNotNull(widget)
        assertEquals("旧订阅", widget!!.upcomingItems.single().name)
        // Reader is read-only: the legacy keys remain untouched for rollback/audit.
        assertEquals("srv-legacy", prefs.getString("flutter.subs_active_server_id_v1", null))
        prefs.edit().clear().commit()
        other.edit().clear().commit()
        }
    }
}
