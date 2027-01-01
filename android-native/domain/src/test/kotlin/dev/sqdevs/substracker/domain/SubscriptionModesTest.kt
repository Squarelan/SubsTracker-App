package dev.sqdevs.substracker.domain

import dev.sqdevs.substracker.domain.logic.ExpiryAction
import dev.sqdevs.substracker.domain.logic.LifecycleState
import dev.sqdevs.substracker.domain.logic.SubscriptionMode
import dev.sqdevs.substracker.domain.logic.calendarDayFromInstant
import dev.sqdevs.substracker.domain.logic.decideLifecycleTransition
import dev.sqdevs.substracker.domain.logic.formatDateInTimezone
import dev.sqdevs.substracker.domain.logic.isValidCalendarDay
import dev.sqdevs.substracker.domain.logic.resolveCalendarDay
import dev.sqdevs.substracker.domain.logic.supportsAction
import dev.sqdevs.substracker.domain.logic.supportsMode
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SubscriptionModesTest {
    private val now = "2027-01-02T00:00:00Z" // 2027-01-02 08:00 Asia/Shanghai

    @Test fun modeParsingAndUnknownFallback() {
        assertEquals(SubscriptionMode.CYCLE, SubscriptionMode.parse(null))
        assertEquals(SubscriptionMode.CYCLE, SubscriptionMode.parse(""))
        assertEquals(SubscriptionMode.RESET, SubscriptionMode.parse("reset"))
        assertEquals(SubscriptionMode.ONCE, SubscriptionMode.parse(" once "))
        assertEquals(SubscriptionMode.LIFETIME, SubscriptionMode.parse("lifetime"))
        assertEquals(SubscriptionMode.UNKNOWN, SubscriptionMode.parse("future_mode"))
        assertEquals(ExpiryAction.DELETE, ExpiryAction.parse("delete"))
        assertEquals(ExpiryAction.ARCHIVE, ExpiryAction.parse("archive"))
        assertEquals(ExpiryAction.KEEP, ExpiryAction.parse("keep"))
        assertNull(ExpiryAction.parse("unknown"))
        assertEquals(LifecycleState.NORMAL, LifecycleState.parse("garbage"))
    }

    @Test fun legacyServerWithoutCapabilityOnlyAllowsCycleResetAndKeep() {
        val legacy = SubscriptionModesCapability(modes = emptyList(), actions = emptyList(), automationReady = false)
        assertTrue(legacy.supportsMode(SubscriptionMode.CYCLE))
        assertTrue(legacy.supportsMode(SubscriptionMode.RESET))
        assertFalse(legacy.supportsMode(SubscriptionMode.ONCE))
        assertFalse(legacy.supportsMode(SubscriptionMode.LIFETIME))
        assertFalse(legacy.supportsMode(SubscriptionMode.UNKNOWN))
        assertTrue(legacy.supportsAction(ExpiryAction.KEEP))
        assertFalse(legacy.supportsAction(ExpiryAction.DELETE))
        assertFalse(legacy.supportsAction(ExpiryAction.ARCHIVE))
    }

    @Test fun automationCapabilityControlsDeleteArchiveActions() {
        val ready = SubscriptionModesCapability(
            modes = listOf("cycle", "reset", "once"), actions = listOf("archive"), automationReady = true,
        )
        assertTrue(ready.supportsMode(SubscriptionMode.ONCE))
        assertFalse(ready.supportsMode(SubscriptionMode.LIFETIME))
        assertTrue(ready.supportsAction(ExpiryAction.ARCHIVE))
        assertFalse(ready.supportsAction(ExpiryAction.DELETE))
        assertTrue(ready.supportsAction(ExpiryAction.KEEP))
    }

    @Test fun onceLifecycleDeleteArchivesOrKeepsOnlyAfterExpiry() {
        val base = "once"
        // expiry today: not after expiry
        assertEquals("none", decideLifecycleTransition(base, "2027-01-02", "delete", "normal", true, 3, 3, now, "Asia/Shanghai"))
        // expired yesterday, automation ready -> trash
        assertEquals("trash", decideLifecycleTransition(base, "2027-01-01", "delete", "normal", true, 3, 3, now, "Asia/Shanghai"))
        assertEquals("archive", decideLifecycleTransition(base, "2027-01-01", "archive", "normal", true, 3, 3, now, "Asia/Shanghai"))
        assertEquals("none", decideLifecycleTransition(base, "2027-01-01", "keep", "normal", true, 3, 3, now, "Asia/Shanghai"))
        // disabled or archived/trashed normal records are untouched
        assertEquals("none", decideLifecycleTransition(base, "2027-01-01", "delete", "normal", false, 3, 3, now, "Asia/Shanghai"))
        assertEquals("none", decideLifecycleTransition(base, "2027-01-01", "delete", "archived", true, 3, 3, now, "Asia/Shanghai"))
        // task revision mismatch and non-once modes do nothing
        assertEquals("none", decideLifecycleTransition(base, "2027-01-01", "delete", "normal", true, 4, 3, now, "Asia/Shanghai"))
        assertEquals("none", decideLifecycleTransition("cycle", "2027-01-01", "delete", "normal", true, 3, 3, now, "Asia/Shanghai"))
        assertEquals("none", decideLifecycleTransition("lifetime", null, "delete", "normal", true, 3, 3, now, "Asia/Shanghai"))
    }

    @Test fun trashedOncePurgesExactlyAfterSevenDayRetention() {
        val processed = "2027-01-01T00:00:00Z"
        val purgeAt = "2027-01-08T00:00:00Z"
        assertEquals(
            "none",
            decideLifecycleTransition("once", "2027-01-01", "delete", "trashed", true, 3, 3, "2027-01-07T23:59:59Z", "Asia/Shanghai", processed, purgeAt),
        )
        assertEquals(
            "purge",
            decideLifecycleTransition("once", "2027-01-01", "delete", "trashed", true, 3, 3, "2027-01-08T00:00:00Z", "Asia/Shanghai", processed, purgeAt),
        )
        // tampered retention window / archive action never purges
        assertEquals(
            "none",
            decideLifecycleTransition("once", "2027-01-01", "delete", "trashed", true, 3, 3, "2027-01-09T00:00:00Z", "Asia/Shanghai", processed, "2027-01-09T00:00:00Z"),
        )
        assertEquals(
            "none",
            decideLifecycleTransition("once", "2027-01-01", "archive", "trashed", true, 3, 3, "2027-01-09T00:00:00Z", "Asia/Shanghai", processed, purgeAt),
        )
    }

    @Test fun expiryDayResolutionHonorsTimezoneAtMidnightAndDst() {
        // 15:59:59Z is 23:59:59 in Shanghai; 16:00Z is next day.
        assertEquals("2027-01-01", formatDateInTimezone(Instant.parse("2027-01-01T15:59:59Z"), "Asia/Shanghai"))
        assertEquals("2027-01-02", formatDateInTimezone(Instant.parse("2027-01-01T16:00:00Z"), "Asia/Shanghai"))
        // Same instant differs in Los Angeles and New York.
        val instant = Instant.parse("2027-01-02T04:30:00Z")
        assertEquals("2027-01-01", formatDateInTimezone(instant, "America/Los_Angeles"))
        assertEquals("2027-01-01", formatDateInTimezone(instant, "America/New_York"))
        assertEquals("2027-01-02", formatDateInTimezone(instant, "Asia/Shanghai"))
        // Pure calendar day stays pure; timestamp is projected; invalid input returns null.
        assertEquals("2027-03-01", resolveCalendarDay("2027-03-01", "America/New_York")?.formatted)
        assertEquals("2027-03-01", resolveCalendarDay("2027-03-02T03:30:00Z", "America/New_York")?.formatted)
        assertNull(resolveCalendarDay("not-a-date", "Asia/Shanghai"))
        assertFalse(isValidCalendarDay("2027-02-30"))
        assertFalse(isValidCalendarDay("2027-13-01"))
        assertTrue(isValidCalendarDay("2028-02-29"))
        assertFalse(isValidCalendarDay("2027-02-29"))
        assertEquals("2027-03-15", calendarDayFromInstant(Instant.parse("2027-03-15T13:00:00Z"), "America/New_York").formatted)
    }

    @Test fun subscriptionComputedModeProperties() {
        val lifetime = Subscription(id = "l", subscriptionMode = "lifetime", expiryDay = "2027-01-01", isActive = true)
        assertEquals("永久有效", lifetime.expiryLabel)
        assertNull(lifetime.effectiveExpiryRaw)
        assertFalse(lifetime.canRenew)
        assertFalse(lifetime.canScheduleExpiry)

        val once = Subscription(id = "o", subscriptionMode = "once", expiryDay = "2027-01-01", isActive = true)
        assertFalse(once.isRecurring)
        assertTrue(once.canScheduleExpiry)
        assertTrue(once.isOnce)
        assertTrue(once.canRestore.not())

        val restored = once.copy(lifecycleState = "trashed")
        assertTrue(restored.canRestore)
        assertFalse(restored.canScheduleExpiry)

        val reset = Subscription(id = "r", subscriptionMode = "reset", expiryDay = "2027-01-01", isActive = true, customType = "")
        assertTrue(reset.isRecurring)
        assertTrue(reset.canRenew)
        assertEquals("每季", reset.copy(periodValue = 3).periodLabel)
        assertEquals("每半年", reset.copy(periodValue = 6).periodLabel)
        assertEquals("每年", reset.copy(periodValue = 1, periodUnit = "year").periodLabel)
        assertEquals("每 2 年", reset.copy(periodValue = 2, periodUnit = "year").periodLabel)
        assertEquals("暂不支持", Subscription(subscriptionMode = "v9").expiryLabel)
        assertTrue(Subscription(subscriptionMode = "v9").isUnknownMode)
        assertFalse(Subscription(subscriptionMode = "v9").canScheduleExpiry)
    }
}
