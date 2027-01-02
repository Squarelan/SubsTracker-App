package dev.sqdevs.substracker_app

import dev.sqdevs.substracker.design.glass.ScrollCollapseMath
import org.junit.Assert.assertEquals
import org.junit.Test

class ScrollCollapseTest {
    @Test fun smallReverseAtDeepScrollRestoresAfterThreshold() {
        var s = ScrollCollapseMath.State(collapse = 1f)
        // 20px reverse stays for the first frame, 12px more crosses 28px and reduces collapse.
        s = ScrollCollapseMath.step(s, -20f, collapsePx = 200f)
        assertEquals(1f, s.collapse, 0.0001f)
        s = ScrollCollapseMath.step(s, -12f, collapsePx = 200f)
        assertEquals(0.94f, s.collapse, 0.001f)
        // Downward scroll clears the reverse accumulator and increases collapse.
        s = ScrollCollapseMath.step(s, 50f, collapsePx = 200f)
        assertEquals(1f, s.collapse, 0.0001f)
        assertEquals(0f, s.reverseAccumPx, 0.0001f)
    }

    @Test fun collapseIsClampedAndIgnoresZeroDelta() {
        var s = ScrollCollapseMath.State()
        s = ScrollCollapseMath.step(s, 10000f, 100f)
        assertEquals(1f, s.collapse, 0.0001f)
        s = ScrollCollapseMath.step(s, -10000f, 100f)
        assertEquals(0f, s.collapse, 0.0001f)
        assertEquals(s, ScrollCollapseMath.step(s, 0f, 100f))
        assertEquals(s, ScrollCollapseMath.step(s, 10f, 0f))
    }
}
