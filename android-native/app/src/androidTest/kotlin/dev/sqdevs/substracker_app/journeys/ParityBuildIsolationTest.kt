package dev.sqdevs.substracker_app.journeys

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import dev.sqdevs.substracker_app.BuildConfig
import dev.sqdevs.substracker_app.platform.AppDeepLinks
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Strictly asserts package ID and deep-link scheme isolation in BOTH native QA
 * (`dev.sqdevs.substracker.native.qa`, `substracker://`) and iOS parity QA
 * (`dev.sqdevs.substracker.native.iosref`, `substracker-iosref://`).
 */
@RunWith(AndroidJUnit4::class)
class ParityBuildIsolationTest {
    @Test fun packageAndDeepLinkSchemeMatchBuildVariant() {
        val ctx = InstrumentationRegistry.getInstrumentation().targetContext
        val expectedPkg = if (BuildConfig.IOS_PARITY) {
            "dev.sqdevs.substracker.native.iosref"
        } else {
            "dev.sqdevs.substracker.native.qa"
        }
        val expectedScheme = if (BuildConfig.IOS_PARITY) "substracker-iosref" else "substracker"
        val foreignScheme = if (BuildConfig.IOS_PARITY) "substracker" else "substracker-iosref"

        assertEquals("Package ID must match IOS_PARITY flag", expectedPkg, ctx.packageName)
        assertEquals("Active scheme must match IOS_PARITY flag", expectedScheme, AppDeepLinks.activeScheme)

        val validUri = "$expectedScheme://subscription/sub-shared-1"
        val foreignUri = "$foreignScheme://subscription/sub-shared-1"

        assertTrue("Own scheme must be accepted: $validUri", AppDeepLinks.isAcceptedIncoming(validUri))
        assertNotNull("Own scheme must normalize", AppDeepLinks.normalizeIncoming(validUri))
        assertEquals(
            "Canonical normalization must rewrite to substracker://",
            "substracker://subscription/sub-shared-1",
            AppDeepLinks.normalizeIncoming(validUri),
        )

        assertFalse("Foreign scheme must be rejected: $foreignUri", AppDeepLinks.isAcceptedIncoming(foreignUri))
        assertNull("Foreign scheme must not normalize", AppDeepLinks.normalizeIncoming(foreignUri))
        assertTrue(
            "Outgoing dashboardUri must use active scheme",
            AppDeepLinks.dashboardUri().startsWith("$expectedScheme://"),
        )
    }
}
