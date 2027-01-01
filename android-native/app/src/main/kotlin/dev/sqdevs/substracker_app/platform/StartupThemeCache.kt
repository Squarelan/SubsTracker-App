package dev.sqdevs.substracker_app.platform

import android.content.Context

/**
 * Sync mirror of the persisted app theme so the very first Compose frame (startup brand / lock
 * shield) already uses the app-selected light/dark asset even when it differs from system night.
 */
object StartupThemeCache {
    private const val PREFS = "substracker_startup_theme_v1"
    private const val KEY_MODE = "theme_mode"
    private const val KEY_PRESET = "theme_preset"

    fun save(context: Context, mode: String?, preset: String? = null) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        if (mode != null) editor.putString(KEY_MODE, mode)
        if (preset != null) editor.putString(KEY_PRESET, preset)
        editor.apply()
    }

    fun readMode(context: Context): String? = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_MODE, null)
    fun readPreset(context: Context): String? = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_PRESET, null)
}
