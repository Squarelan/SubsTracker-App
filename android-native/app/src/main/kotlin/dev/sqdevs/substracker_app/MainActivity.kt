package dev.sqdevs.substracker_app

import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Outline
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.core.view.WindowCompat
import androidx.fragment.app.FragmentActivity
import androidx.lifecycle.lifecycleScope
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import dev.sqdevs.substracker.design.glass.FoldLayoutPolicy
import dev.sqdevs.substracker.design.glass.FoldInfo
import dev.sqdevs.substracker.design.glass.LocalFoldInfo
import kotlinx.coroutines.launch
import dev.sqdevs.substracker_app.platform.AppDeepLinks
import dev.sqdevs.substracker_app.ui.SubsTrackerRoot
import dev.sqdevs.substracker.design.components.BrandAssets
import dev.sqdevs.substracker.design.theme.AppThemeRuntime

/** Cold-start gate: keep the compatible system splash until migrated state has drawn a frame. */
object AppStartupGate {
    @Volatile
    var contentReady: Boolean = false
}

class MainActivity : FragmentActivity() {
    private var privacyOverlay: FrameLayout? = null
    private var privacyMark: ImageView? = null
    private var privacyDark: Boolean? = null
    private val foldInfo = mutableStateOf(FoldInfo())

    private val graph get() = (application as SubsTrackerApplication).graph

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen().setKeepOnScreenCondition { !AppStartupGate.contentReady }
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) AppStartupGate.contentReady = false
        else AppStartupGate.contentReady = true
        graph.biometric.activity = this
        configureEdgeToEdge()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
        observeWindowLayout()
        setContent {
            CompositionLocalProvider(LocalFoldInfo provides foldInfo.value) {
                SubsTrackerRoot()
            }
        }
        handleIntent(intent)
    }

    private fun observeWindowLayout() {
        lifecycleScope.launch {
            runCatching {
                WindowInfoTracker.getOrCreate(this@MainActivity).windowLayoutInfo(this@MainActivity).collect { layout ->
                    val feature = layout.displayFeatures.filterIsInstance<FoldingFeature>().firstOrNull()
                    if (feature == null) {
                        foldInfo.value = FoldInfo()
                    } else {
                        val bounds = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            windowManager.currentWindowMetrics.bounds
                        } else null
                        val widthPx = bounds?.width() ?: resources.displayMetrics.widthPixels
                        val heightPx = bounds?.height() ?: resources.displayMetrics.heightPixels
                        val fb = feature.bounds
                        foldInfo.value = FoldLayoutPolicy.fromFeature(
                            windowWidthPx = widthPx,
                            windowHeightPx = heightPx,
                            density = resources.displayMetrics.density,
                            hingeLeftPx = fb.left,
                            hingeTopPx = fb.top,
                            hingeRightPx = fb.right,
                            hingeBottomPx = fb.bottom,
                            vertical = feature.orientation == FoldingFeature.Orientation.VERTICAL,
                            halfOpened = feature.state == FoldingFeature.State.HALF_OPENED,
                            separating = feature.isSeparating,
                        )
                    }
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        val data = intent?.data?.toString() ?: return
        val normalized = AppDeepLinks.normalizeIncoming(data) ?: return
        graph.deepLinks.tryEmit(normalized)
    }

    private fun configureEdgeToEdge() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.clearFlags(WindowManager.LayoutParams.FLAG_TRANSLUCENT_STATUS or WindowManager.LayoutParams.FLAG_TRANSLUCENT_NAVIGATION)
        window.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
        @Suppress("DEPRECATION")
        run {
            window.statusBarColor = Color.TRANSPARENT
            window.navigationBarColor = Color.TRANSPARENT
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
    }

    override fun onStart() {
        super.onStart()
        graph.lifecycleGuard.onStart()
    }

    override fun onResume() {
        super.onResume()
        graph.biometric.activity = this
        if (!graph.lifecycleGuard.backgrounded.value && hasWindowFocus()) clearPrivacyProtection()
    }

    override fun onStop() {
        applyPrivacyProtection()
        graph.lifecycleGuard.onStop()
        super.onStop()
    }

    override fun onDestroy() {
        if (graph.biometric.activity === this) graph.biometric.activity = null
        super.onDestroy()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            if (!graph.lifecycleGuard.backgrounded.value) clearPrivacyProtection()
        } else {
            applyPrivacyProtection()
        }
    }

    private fun applyPrivacyProtection() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val root = window.decorView as? ViewGroup ?: return
        val isDark = AppThemeRuntime.currentDark
            ?: ((resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES)
        if (privacyOverlay == null) {
            val sizePx = (56 * resources.displayMetrics.density).toInt()
            val radiusPx = sizePx * 0.235f
            val mark = ImageView(this).apply {
                setImageResource(R.drawable.brand_mark)
                scaleType = ImageView.ScaleType.FIT_CENTER
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
                outlineProvider = object : ViewOutlineProvider() {
                    override fun getOutline(view: View, outline: Outline) {
                        outline.setRoundRect(0, 0, view.width, view.height, radiusPx)
                    }
                }
                clipToOutline = true
                layoutParams = FrameLayout.LayoutParams(sizePx, sizePx, Gravity.CENTER)
            }
            privacyMark = mark
            privacyOverlay = FrameLayout(this).apply {
                isClickable = true
                isFocusable = true
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                addView(mark)
            }
        }
        val overlay = privacyOverlay ?: return
        privacyMark?.setImageResource(BrandAssets.markRes(isDark))
        if (privacyDark != isDark) {
            privacyDark = isDark
            val lightBg = if (BuildConfig.IOS_PARITY) "#F2F2F7" else "#F5F6F8"
            overlay.setBackgroundColor(if (isDark) Color.parseColor("#000000") else Color.parseColor(lightBg))
        }
        if (overlay.parent == null) {
            val content = findViewById<ViewGroup>(android.R.id.content) ?: root
            content.addView(overlay)
        }
        overlay.bringToFront()
        overlay.visibility = View.VISIBLE
        privacyMark?.bringToFront()
    }

    private fun clearPrivacyProtection() {
        privacyOverlay?.visibility = View.GONE
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
}
