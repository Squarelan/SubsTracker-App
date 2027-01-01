package dev.sqdevs.substracker.design.glass

import androidx.compose.runtime.Immutable
import dev.sqdevs.substracker.domain.model.NavigationPreferences

@Immutable
data class ShellChrome(
    val dockItems: List<DockItem> = emptyList(),
    val selectedDockIndex: Int = 0,
    val prefs: NavigationPreferences = NavigationPreferences.DEFAULT,
    val glassEnabled: Boolean = true,
    val reduceMotion: Boolean = false,
    val scrollToTopTick: Int = 0,
    val onDockSelect: (Int) -> Unit = {},
    val onDockReselect: (Int) -> Unit = {},
)
