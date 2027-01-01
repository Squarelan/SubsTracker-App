package dev.sqdevs.substracker_app

import dev.sqdevs.substracker_app.platform.LifecycleGuard
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LifecycleGuardTest {
    private fun guardAt(vararg timesMs: Long): Pair<LifecycleGuard, () -> Long> {
        var index = 0
        val clock = { timesMs[index++ % timesMs.size] * 1_000_000L }
        val g = LifecycleGuard(clock)
        return g to clock
    }

    @Test fun fourThousandNineHundredNinetyNineAndFiveThousandDoNotRelock() {
        for (elapsed in listOf(4999L, 5000L)) {
            var now = 1_000_000L
            val guard = LifecycleGuard { now }
            guard.setLockEnabled(true)
            guard.onStop()
            now += elapsed * 1_000_000L
            guard.onStart()
            assertEquals("elapsed=$elapsed", 0, guard.relockTicks.value)
            assertTrue(!guard.backgrounded.value)
        }
    }

    @Test fun fiveThousandOneRelocksExactlyOnce() {
        var now = 1_000_000L
        val guard = LifecycleGuard { now }
        guard.setLockEnabled(true)
        guard.onStop()
        now += 5001L * 1_000_000L
        guard.onStart()
        assertEquals(1, guard.relockTicks.value)
        // second onStart without a new background interval must not relock again
        guard.onStart()
        assertEquals(1, guard.relockTicks.value)
    }

    @Test fun lockDisabledNeverRelocksButStillCoversBackground() {
        var now = 0L
        val guard = LifecycleGuard { now }
        guard.setLockEnabled(false)
        guard.onStop()
        assertTrue(guard.backgrounded.value)
        now += 60_000L * 1_000_000L
        guard.onStart()
        assertEquals(0, guard.relockTicks.value)
        assertTrue(!guard.backgrounded.value)
    }
}
