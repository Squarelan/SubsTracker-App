package dev.sqdevs.substracker_app.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import dev.sqdevs.substracker.domain.model.DockId

sealed interface AppRoute {
    val key: String
    data object Subscriptions : AppRoute { override val key = "subscriptions" }
    data object Dashboard : AppRoute { override val key = "dashboard" }
    data object Logs : AppRoute { override val key = "logs" }
    data object Settings : AppRoute { override val key = "settings" }
    data class SubscriptionDetail(val id: String) : AppRoute { override val key = "detail:$id" }
    data class SubscriptionEdit(val id: String) : AppRoute { override val key = "edit:$id" }
    data object SubscriptionNew : AppRoute { override val key = "new" }
    data class SubscriptionClone(val id: String) : AppRoute { override val key = "clone:$id" }
    data class History(val stateName: String) : AppRoute { override val key = "history:$stateName" }
    data object Account : AppRoute { override val key = "account" }
    data object Schedule : AppRoute { override val key = "schedule" }
    data object Channels : AppRoute { override val key = "channels" }
    data class ChannelDetail(val id: String) : AppRoute { override val key = "channel:$id" }
    data object Mcp : AppRoute { override val key = "mcp" }
    data object Backup : AppRoute { override val key = "backup" }
    data object LocalNotify : AppRoute { override val key = "local-notify" }
    data object Appearance : AppRoute { override val key = "appearance" }
    data object Update : AppRoute { override val key = "update" }
    data object GlassLab : AppRoute { override val key = "glass-lab" }
}

class AppNavigator {
    var currentTab by mutableStateOf(DockId.SUBSCRIPTIONS)
        private set
    private var returnTab: DockId? = null
    private val stacks = mutableStateMapOf<DockId, androidx.compose.runtime.snapshots.SnapshotStateList<AppRoute>>()
    var scrollToTopTick by mutableIntStateOf(0)
        private set

    init { reset() }

    fun reset() {
        stacks.clear()
        stacks[DockId.SUBSCRIPTIONS] = mutableStateListOf(AppRoute.Subscriptions)
        stacks[DockId.DASHBOARD] = mutableStateListOf(AppRoute.Dashboard)
        stacks[DockId.LOGS] = mutableStateListOf(AppRoute.Logs)
        stacks[DockId.SETTINGS] = mutableStateListOf(AppRoute.Settings)
        currentTab = DockId.SUBSCRIPTIONS
        returnTab = null
    }

    private fun stack(tab: DockId = currentTab): androidx.compose.runtime.snapshots.SnapshotStateList<AppRoute> =
        stacks.getOrPut(tab) { mutableStateListOf(rootFor(tab)) }

    private fun rootFor(tab: DockId): AppRoute = when (tab) {
        DockId.SUBSCRIPTIONS -> AppRoute.Subscriptions
        DockId.DASHBOARD -> AppRoute.Dashboard
        DockId.LOGS -> AppRoute.Logs
        DockId.SETTINGS -> AppRoute.Settings
    }

    val currentRoute: AppRoute get() = stack().last()
    val depth: Int get() = stack().size
    val stateKey: String get() = "${currentTab.wire}:${depth}:${currentRoute.key}"

    fun selectTab(tab: DockId) { currentTab = tab; returnTab = null }
    fun reselectTab(tab: DockId) {
        if (tab != currentTab) { selectTab(tab); return }
        val s = stack()
        while (s.size > 1) s.removeAt(s.lastIndex)
        scrollToTopTick += 1
    }
    fun push(route: AppRoute) { stack().add(route) }
    fun pop(): Boolean {
        val s = stack()
        if (s.size <= 1) return false
        s.removeAt(s.lastIndex); return true
    }
    fun popToRoot(tab: DockId = currentTab) {
        val s = stack(tab)
        while (s.size > 1) s.removeAt(s.lastIndex)
    }
    fun replace(route: AppRoute) {
        val s = stack()
        s.removeAt(s.lastIndex); s.add(route)
    }

    /** Opens a hidden tab from the subscription overflow without moving the dock highlight. */
    fun openHiddenTab(tab: DockId) {
        if (tab == currentTab) { reselectTab(tab); return }
        returnTab = currentTab
        currentTab = tab
    }
    fun backFromHiddenTab(): Boolean {
        val back = returnTab ?: return false
        currentTab = back; returnTab = null; return true
    }
    val isHiddenTabOpen: Boolean get() = returnTab != null

    fun openSubscription(id: String, fromTab: DockId? = null) {
        if (fromTab != null && fromTab != currentTab) currentTab = fromTab
        stack().add(AppRoute.SubscriptionDetail(id))
    }

    /** Applies a validated deep link. Returns true when consumed into navigation. */
    fun navigateDeepLink(host: String, subscriptionId: String?, localNotify: Boolean): Boolean {
        return when (host.lowercase()) {
            "sub" -> {
                if (subscriptionId.isNullOrBlank()) return false
                selectTab(DockId.SUBSCRIPTIONS)
                stack().add(AppRoute.SubscriptionDetail(subscriptionId))
                true
            }
            "dashboard" -> { selectTab(DockId.DASHBOARD); true }
            "logs" -> { selectTab(DockId.LOGS); true }
            "settings" -> {
                selectTab(DockId.SETTINGS)
                if (localNotify) stack().add(AppRoute.LocalNotify)
                true
            }
            else -> false
        }
    }
}
