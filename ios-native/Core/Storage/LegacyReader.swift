import Foundation

/// Read-only legacy Flutter storage key definitions (actual upgrade execution lands in P7).
public enum LegacyReader {
    public static let sharedPreferencesKeys: [String] = [
        "subs_server_profiles_v1",
        "subs_active_server_id_v1",
        "subs_biometric_lock_enabled",
        "subs_local_notifications_enabled",
        "subs_theme_preset",
        "subs_theme_mode",
        "subs_theme_glass",
        "subs_navigation_v1",
        "subs_navigation_saved_preset_v1"
    ]

    public static let keychainTokenPrefix = "token_"
    public static let keychainExpiresPrefix = "expires_"
}
