package dev.sqdevs.substracker_app.platform

import dev.sqdevs.substracker_app.BuildConfig

/**
 * Deep-link scheme isolation between native QA (`substracker://`) and
 * co-installable iOS parity QA (`substracker-iosref://`).
 * Domain logic always stores canonical `substracker://...` URIs; platform
 * entry points convert outgoing URIs and reject foreign schemes on intake.
 */
object AppDeepLinks {
    const val CANONICAL_SCHEME = "substracker"
    val activeScheme: String get() = BuildConfig.DEEP_LINK_SCHEME

    fun toActiveUri(uri: String): String {
        val trimmed = uri.trim()
        val prefix = "$CANONICAL_SCHEME://"
        return if (trimmed.startsWith(prefix, ignoreCase = true)) {
            "$activeScheme://" + trimmed.substring(prefix.length)
        } else {
            trimmed
        }
    }

    fun isAcceptedIncoming(uri: String): Boolean =
        uri.length <= 2048 && uri.startsWith("$activeScheme://", ignoreCase = true)

    fun normalizeIncoming(uri: String): String? {
        if (!isAcceptedIncoming(uri)) return null
        val prefix = "$activeScheme://"
        return "$CANONICAL_SCHEME://" + uri.substring(prefix.length)
    }

    fun dashboardUri(): String = "$activeScheme://dashboard"
}
