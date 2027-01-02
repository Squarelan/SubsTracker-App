package dev.sqdevs.substracker_app.ui

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.core.view.WindowCompat

/** QA-only standalone launcher for side-by-side P6 / MOTION / GLASS hardware evaluation. */
class DockComparisonActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        @Suppress("DEPRECATION")
        run {
            window.statusBarColor = Color.TRANSPARENT
            window.navigationBarColor = Color.TRANSPARENT
        }
        val initial = intent?.getStringExtra(EXTRA_VARIANT)?.let { key ->
            Variant.entries.firstOrNull { it.key.equals(key, ignoreCase = true) }
        } ?: Variant.GLASS
        val diag = intent?.getStringExtra(EXTRA_SESSION_DIAG)
        setContent {
            DockComparisonHost(
                initialVariant = initial,
                lastSessionDiagnostic = diag,
                onClose = { finish() },
            )
        }
    }

    companion object {
        const val EXTRA_VARIANT = "variant"
        const val EXTRA_SESSION_DIAG = "session_diag"
    }
}
