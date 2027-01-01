package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker_app.ui.AppNavigator
import dev.sqdevs.substracker_app.ui.AppRoute
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppNavigatorTest {
    @Test fun fourIndependentStacksKeepDepthAndResetOnReselect() {
        val nav = AppNavigator()
        nav.push(AppRoute.SubscriptionDetail("a"))
        nav.push(AppRoute.SubscriptionEdit("a"))
        assertEquals(3, nav.depth)
        nav.selectTab(DockId.DASHBOARD)
        assertEquals(1, nav.depth)
        assertEquals(AppRoute.Dashboard, nav.currentRoute)
        nav.selectTab(DockId.SUBSCRIPTIONS)
        assertEquals(AppRoute.SubscriptionEdit("a"), nav.currentRoute)
        assertEquals(3, nav.depth)
        nav.reselectTab(DockId.SUBSCRIPTIONS)
        assertEquals(AppRoute.Subscriptions, nav.currentRoute)
        assertEquals(1, nav.depth)
        assertEquals(1, nav.scrollToTopTick)
        nav.pop()
        assertEquals(1, nav.depth)
        assertFalse(nav.pop())
    }

    @Test fun hiddenTabPreservesReturnTabAndDeepLinksRouteSafely() {
        val nav = AppNavigator()
        nav.openHiddenTab(DockId.LOGS)
        assertEquals(DockId.LOGS, nav.currentTab)
        assertTrue(nav.isHiddenTabOpen)
        assertTrue(nav.backFromHiddenTab())
        assertEquals(DockId.SUBSCRIPTIONS, nav.currentTab)
        assertFalse(nav.isHiddenTabOpen)
        assertFalse(nav.backFromHiddenTab())

        assertTrue(nav.navigateDeepLink("sub", "abc", false))
        assertEquals(AppRoute.SubscriptionDetail("abc"), nav.currentRoute)
        assertFalse(nav.navigateDeepLink("sub", null, false))
        assertFalse(nav.navigateDeepLink("unknown", "x", false))
        assertTrue(nav.navigateDeepLink("dashboard", null, false))
        assertEquals(DockId.DASHBOARD, nav.currentTab)
        assertTrue(nav.navigateDeepLink("settings", null, true))
        assertEquals(AppRoute.LocalNotify, nav.currentRoute)
    }

    @Test fun replaceAndPopToRootDoNotLeakStackEntries() {
        val nav = AppNavigator()
        nav.push(AppRoute.SubscriptionNew)
        nav.replace(AppRoute.SubscriptionDetail("new-id"))
        assertEquals(2, nav.depth)
        assertEquals(AppRoute.SubscriptionDetail("new-id"), nav.currentRoute)
        nav.popToRoot()
        assertEquals(1, nav.depth)
        assertEquals(AppRoute.Subscriptions, nav.currentRoute)
        nav.openSubscription("other", DockId.SETTINGS)
        assertEquals(DockId.SETTINGS, nav.currentTab)
        assertEquals(AppRoute.SubscriptionDetail("other"), nav.currentRoute)
    }
}
