package dev.sqdevs.substracker.design.glass

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ArrowBack
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import dev.sqdevs.substracker.design.components.GlassAction
import dev.sqdevs.substracker.design.theme.AppTheme
import dev.sqdevs.substracker.domain.model.NavigationPreferences

/**
 * One screen = one backdrop source shared by the top chrome and the floating dock.
 * The content layer is the only recorded layer; headers, dock, sheets and dialogs are
 * siblings above it, so chrome can never sample itself.
 */
@Composable
fun ScreenScaffold(
    title: String,
    subtitle: String? = null,
    collapse: Float,
    glassEnabled: Boolean = true,
    reduceMotion: Boolean = false,
    largeTitle: Boolean = true,
    onBack: (() -> Unit)? = null,
    actions: List<TopBarAction> = emptyList(),
    navigationIcon: (@Composable () -> Unit)? = null,
    trailingActionsOverride: (@Composable () -> Unit)? = null,
    showDock: Boolean = true,
    dockItems: List<DockItem> = emptyList(),
    selectedDockIndex: Int = 0,
    onDockSelect: (Int) -> Unit = {},
    onDockReselect: (Int) -> Unit = {},
    navPrefs: NavigationPreferences = NavigationPreferences.DEFAULT,
    lumaEstimate: Float? = null,
    headerForegroundDark: Boolean? = null,
    actionsBar: (@Composable BoxScope.() -> Unit)? = null,
    modals: @Composable () -> Unit = {},
    content: @Composable (PaddingValues) -> Unit,
) {
    val context = LocalContext.current
    val dark = AppTheme.isDark
    val colors = AppTheme.colors
    val environment = remember(glassEnabled, reduceMotion, dark) {
        detectGlassEnvironment(context, glassEnabled, reduceMotion)
    }
    val externalHost = LocalAppChromeHost.current
    val sharedSource = LocalChromeBackdropSource.current
    val source = sharedSource ?: rememberGlassBackdropSource(glassEnabled, environment.tier)
    val inheritedForegroundDark = LocalGlassForegroundDark.current
    val adaptiveForegroundDark = if (externalHost) inheritedForegroundDark
        else rememberReadabilityDark(source, !dark)
    val dockCollapseState = LocalDockCollapse.current
    LaunchedEffect(collapse) { dockCollapseState.floatValue = collapse }
    // System back and the top-left navigation icon share the same handler (dirty guards included).
    BackHandler(enabled = onBack != null) { onBack?.invoke() }
    LaunchedEffect(source, navPrefs.preset, navPrefs.material, navPrefs.height, navPrefs.widthPercent, dark) {
        source.invalidate()
    }
    val statusTop = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val navBottom = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val fontScale = LocalDensity.current.fontScale.coerceIn(1f, 2f)
    val headerCompact = 56.dp * fontScale.coerceIn(1f, 1.6f)
    val headerExtra = if (largeTitle) 72.dp * fontScale else 0.dp
    val baseTop = statusTop + headerCompact + headerExtra + 4.dp

    androidx.compose.runtime.CompositionLocalProvider(
        LocalGlassEnvironment provides environment,
        LocalNavigationPreferences provides navPrefs,
        LocalGlassForegroundDark provides adaptiveForegroundDark,
    ) {
        BoxWithConstraints(Modifier.fillMaxSize().background(colors.background)) {
            val useSideRail = showDock && dockItems.isNotEmpty() &&
                AdaptiveLayout.shouldUseSideRail(maxWidth.value, maxHeight.value)
            val expandedRail = useSideRail && AdaptiveLayout.expandedRail(maxWidth.value)
            val railWidth = if (useSideRail) AdaptiveLayout.sideRailWidthDp(maxWidth.value).dp else 0.dp
            val scrollCollapse = dockCollapseState.floatValue
            val hideFactor = if (navPrefs.effectiveScroll == dev.sqdevs.substracker.domain.model.DockScrollMode.HIDE)
                smoothstep(0.35f, 0.75f, scrollCollapse) else 0f
            val compactFactor = if (navPrefs.effectiveScroll == dev.sqdevs.substracker.domain.model.DockScrollMode.COMPACT)
                0.28f * smoothstep(0.25f, 0.75f, scrollCollapse) else 0f
            val dockBase = navPrefs.height.dp + navPrefs.bottomGap.dp
            val dockHeight = if (showDock && dockItems.isNotEmpty() && !useSideRail)
                dockBase * (1f - compactFactor) * (1f - hideFactor) + navBottom + 6.dp else navBottom
            val contentPadding = if (useSideRail) {
                PaddingValues(start = railWidth + 28.dp, end = 20.dp, top = baseTop, bottom = navBottom + 16.dp)
            } else {
                PaddingValues(start = 16.dp, end = 16.dp, top = baseTop, bottom = dockHeight + 12.dp)
            }
            BackdropHost(
                source = source,
                modifier = Modifier.fillMaxSize(),
                content = {
                    Box(Modifier.fillMaxSize().background(colors.background)) {
                        content(contentPadding)
                    }
                },
                overlay = { s ->
                    androidx.compose.runtime.CompositionLocalProvider(LocalBackdropSource provides s) {
                        FrostedHeader(
                            title = title,
                            subtitle = subtitle,
                            collapse = collapse,
                            navigationIcon = navigationIcon ?: onBack?.let { handler ->
                                { GlassAction(Icons.Rounded.ArrowBack, "返回", handler) }
                            },
                            actions = actions,
                            trailingActionsOverride = trailingActionsOverride,
                            foregroundDarkOverride = headerForegroundDark ?: !dark,
                            largeTitle = largeTitle,
                            modifier = Modifier.align(Alignment.TopCenter),
                        )
                        if (showDock && dockItems.isNotEmpty()) {
                            if (useSideRail) {
                                SideRail(
                                    items = dockItems,
                                    selectedIndex = selectedDockIndex,
                                    onSelect = onDockSelect,
                                    onReselect = onDockReselect,
                                    expanded = expandedRail,
                                    modifier = Modifier.align(Alignment.CenterStart).padding(start = 10.dp),
                                )
                            } else if (!externalHost) {
                                Box(
                                    Modifier.align(Alignment.BottomCenter).padding(bottom = navBottom + navPrefs.bottomGap.dp)
                                ) {
                                    LiquidDock(
                                        items = dockItems,
                                        selectedIndex = selectedDockIndex,
                                        onSelect = onDockSelect,
                                        onReselect = onDockReselect,
                                        prefs = navPrefs,
                                        lumaEstimate = lumaEstimate,
                                    )
                                }
                            }
                        }
                        if (actionsBar != null) actionsBar()
                    }
                },
            )
            modals()
        }
    }
}
