package dev.sqdevs.substracker_app.journeys

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import dev.sqdevs.substracker.migration.LegacyMigrationReader
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
            .putString("flutter.cache_bootstrap_srv-legacy", """{"timezone":"Asia/Shanghai","subscriptions":[]}""")
            .putString("flutter.cache_bootstrap_bad", "{not-json")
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
        // Reader is read-only: the legacy keys remain untouched for rollback/audit.
        assertEquals("srv-legacy", prefs.getString("flutter.subs_active_server_id_v1", null))
        prefs.edit().clear().commit()
        other.edit().clear().commit()
        }
    }
}
