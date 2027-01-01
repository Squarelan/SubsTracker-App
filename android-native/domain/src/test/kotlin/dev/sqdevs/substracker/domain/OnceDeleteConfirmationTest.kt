package dev.sqdevs.substracker.domain

import dev.sqdevs.substracker.domain.logic.DeleteConfirmReason
import dev.sqdevs.substracker.domain.logic.evaluateOnceDeleteConfirmation
import dev.sqdevs.substracker.domain.logic.needsExpiredOnceReactivationConfirm
import dev.sqdevs.substracker.domain.model.Subscription
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OnceDeleteConfirmationTest {
    private val now = Instant.parse("2027-01-02T00:00:00Z") // 2027-01-02 08:00 Asia/Shanghai
    private val tz = "Asia/Shanghai"
    private fun once(action: String = "delete", expiry: String = "2027-12-31", active: Boolean = true) =
        Subscription(id = "s", subscriptionMode = "once", expiryDate = expiry, expiryDay = expiry, expiryAction = action, isActive = active)

    @Test fun createAndCloneNeedConfirmationOnlyForOnceDelete() {
        val create = evaluateOnceDeleteConfirmation(false, null, "once", "delete", "2027-12-31", true, tz, now)
        assertTrue(create.required); assertEquals(DeleteConfirmReason.CREATE, create.reason); assertFalse(create.alreadyExpired)
        val expiredCreate = evaluateOnceDeleteConfirmation(false, null, "once", "delete", "2027-01-01", true, tz, now)
        assertTrue(expiredCreate.alreadyExpired)
        for (mode in listOf("cycle", "reset", "lifetime")) {
            assertFalse(evaluateOnceDeleteConfirmation(false, null, mode, "delete", "2027-12-31", true, tz, now).required)
        }
        for (action in listOf("keep", "archive", null)) {
            assertFalse(evaluateOnceDeleteConfirmation(false, null, "once", action, "2027-12-31", true, tz, now).required)
        }
    }

    @Test fun switchingModeOrActionRequiresConfirmation() {
        val cycle = Subscription("s", subscriptionMode = "cycle", expiryDate = "2027-12-31", expiryAction = null)
        val r1 = evaluateOnceDeleteConfirmation(true, cycle, "once", "delete", "2027-12-31", true, tz, now)
        assertTrue(r1.required); assertEquals(DeleteConfirmReason.SWITCHED_MODE, r1.reason)
        val keep = once(action = "keep")
        val r2 = evaluateOnceDeleteConfirmation(true, keep, "once", "delete", "2027-12-31", true, tz, now)
        assertTrue(r2.required); assertEquals(DeleteConfirmReason.SWITCHED_TO_DELETE, r2.reason)
    }

    @Test fun advancingExpiryRequiresConfirmationButLaterOrSameDoesNot() {
        val existing = once(expiry = "2027-06-01")
        val earlier = evaluateOnceDeleteConfirmation(true, existing, "once", "delete", "2027-05-31", true, tz, now)
        assertTrue(earlier.required); assertEquals(DeleteConfirmReason.ADVANCED_EXPIRY, earlier.reason)
        assertFalse(evaluateOnceDeleteConfirmation(true, existing, "once", "delete", "2027-06-01", true, tz, now).required)
        assertFalse(evaluateOnceDeleteConfirmation(true, existing, "once", "delete", "2027-07-01", true, tz, now).required)
    }

    @Test fun reactivatingExpiredOnceDeleteRequiresConfirmation() {
        val expiredInactive = once(expiry = "2027-01-01", active = false)
        val r = evaluateOnceDeleteConfirmation(true, expiredInactive, "once", "delete", "2027-01-01", true, tz, now)
        assertTrue(r.required); assertEquals(DeleteConfirmReason.REACTIVATED_EXPIRED, r.reason); assertTrue(r.alreadyExpired)
        // Still inactive or not expired: no edit-form confirmation.
        assertFalse(evaluateOnceDeleteConfirmation(true, expiredInactive, "once", "delete", "2027-01-01", false, tz, now).required)
        val futureInactive = once(expiry = "2027-02-01", active = false)
        assertFalse(evaluateOnceDeleteConfirmation(true, futureInactive, "once", "delete", "2027-02-01", true, tz, now).required)
    }

    @Test fun toggleStatusConfirmationMatrix() {
        assertTrue(needsExpiredOnceReactivationConfirm(once(expiry = "2027-01-01", active = false), true, tz, now))
        assertFalse(needsExpiredOnceReactivationConfirm(once(expiry = "2027-01-01", active = false), false, tz, now))
        assertFalse(needsExpiredOnceReactivationConfirm(once(expiry = "2027-01-02", active = false), true, tz, now))
        assertFalse(needsExpiredOnceReactivationConfirm(once(action = "keep", expiry = "2027-01-01", active = false), true, tz, now))
        assertFalse(needsExpiredOnceReactivationConfirm(once(expiry = "2027-01-01", active = true), true, tz, now))
        assertFalse(needsExpiredOnceReactivationConfirm(Subscription("c", subscriptionMode = "cycle", expiryDate = "2027-01-01", isActive = false), true, tz, now))
        // Timezone boundary: 2027-01-01 16:00Z is already 2027-01-02 in Shanghai, so expiry 2027-01-01 is expired.
        assertTrue(needsExpiredOnceReactivationConfirm(once(expiry = "2027-01-01", active = false), true, tz, Instant.parse("2027-01-01T16:00:00Z")))
        assertFalse(needsExpiredOnceReactivationConfirm(once(expiry = "2027-01-02", active = false), true, tz, Instant.parse("2027-01-01T15:59:59Z")))
    }
}
