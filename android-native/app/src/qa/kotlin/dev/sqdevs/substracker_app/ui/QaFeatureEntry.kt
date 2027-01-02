package dev.sqdevs.substracker_app.ui

import android.content.Context
import android.content.Intent
import dev.sqdevs.substracker_app.BuildConfig

object QaFeatureEntry {
    const val isAvailable: Boolean = true
    val buildTag: String get() = "sha ${BuildConfig.GIT_SHA}"
    val loginButtonLabel: String get() = "免登录进入玻璃三版对照（QA ${BuildConfig.GIT_SHA}）"

    fun openComparison(context: Context, lastSessionDiagnostic: String? = null) {
        val intent = Intent(context, DockComparisonActivity::class.java).apply {
            if (!lastSessionDiagnostic.isNullOrBlank()) {
                putExtra(DockComparisonActivity.EXTRA_SESSION_DIAG, lastSessionDiagnostic)
            }
        }
        context.startActivity(intent)
    }
}
