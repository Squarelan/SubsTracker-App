package dev.sqdevs.substracker.domain

import dev.sqdevs.substracker.domain.logic.AppVersion
import dev.sqdevs.substracker.domain.logic.BackupValidationResult
import dev.sqdevs.substracker.domain.logic.DashboardPriceState
import dev.sqdevs.substracker.domain.logic.DashboardUpcomingEntry
import dev.sqdevs.substracker.domain.logic.LunarCalendar
import dev.sqdevs.substracker.domain.logic.MAX_BACKUP_IMPORT_BYTES
import dev.sqdevs.substracker.domain.model.NavigationPreferences
import dev.sqdevs.substracker.domain.logic.SubscriptionMode
import dev.sqdevs.substracker.domain.logic.UpdateParsing
import dev.sqdevs.substracker.domain.logic.buildLocalReminderPlan
import dev.sqdevs.substracker.domain.logic.decideLifecycleTransition
import dev.sqdevs.substracker.domain.logic.formatDashboardPrice
import dev.sqdevs.substracker.domain.logic.resolveUpcomingDisplay
import dev.sqdevs.substracker.domain.model.sanitizeDockLabel
import dev.sqdevs.substracker.domain.logic.validateBackupJson
import dev.sqdevs.substracker.domain.logic.supportsAction
import dev.sqdevs.substracker.domain.model.DockId
import dev.sqdevs.substracker.domain.model.DockLabels
import dev.sqdevs.substracker.domain.model.DockScrollMode
import dev.sqdevs.substracker.domain.model.GlassMaterialTuning
import dev.sqdevs.substracker.domain.model.GlassPreset
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.Subscription
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionModesCapability
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

class DomainLogicTest {
    @Test fun lunarRoundTripAndKnownDates() {
        val cny2024 = LunarCalendar.solarToLunar(2024, 2, 10)!!
        assertEquals(2024, cny2024.year)
        assertEquals(1, cny2024.month)
        assertEquals(1, cny2024.day)
        assertEquals("正", cny2024.fullText.substringAfter('年').substringBefore('月'))
        assertEquals(2024, LunarCalendar.lunarToSolar(2024, 1, 1)!!.year)
        assertEquals(2, LunarCalendar.lunarToSolar(2024, 1, 1)!!.month)
        assertEquals(10, LunarCalendar.lunarToSolar(2024, 1, 1)!!.day)
        val leap = LunarCalendar.solarToLunar(2023, 3, 22)!!
        assertTrue(leap.isLeap)
        assertEquals(2, leap.month)
        assertEquals(2025, LunarCalendar.solarToLunar(2025, 1, 29)!!.year)
        assertNull(LunarCalendar.solarToLunar(1800, 1, 1))
    }

    @Test fun navigationPreferencesNormalize() {
        val emoji = "🙂🙂🙂🙂🙂"
        assertEquals(4, dev.sqdevs.substracker.domain.logic.graphemeCount(sanitizeDockLabel(emoji)))
        val p = NavigationPreferences(
            order = listOf(DockId.LOGS, DockId.LOGS),
            hidden = setOf(DockId.SUBSCRIPTIONS, DockId.DASHBOARD),
            height = 57, widthPercent = 120, labels = DockLabels.TEXT, scroll = DockScrollMode.COMPACT,
            unknownSchemaJson = "{}",
        ).normalize()
        assertEquals(listOf(DockId.LOGS, DockId.SUBSCRIPTIONS, DockId.DASHBOARD, DockId.SETTINGS), p.order)
        assertEquals(setOf(DockId.DASHBOARD), p.hidden)
        assertEquals(58, p.height)
        assertEquals(98, p.widthPercent)
        assertEquals(DockScrollMode.FIXED, p.effectiveScroll)
        val round = NavigationPreferences.decode(p.encode())
        assertEquals(p.order, round.order)
        assertEquals(p.hidden, round.hidden)
        val unknown = NavigationPreferences.decode("""{"schema":9,"order":["settings"],"hidden":["logs"]}""")
        assertEquals(9, unknown.schema)
        assertNotNull(unknown.unknownSchemaJson)
    }

    @Test fun lifecycleTransitionBoundaries() {
        assertEquals("none", decideLifecycleTransition("once", "2027-01-01", "delete", "normal", true, 2, null, "2027-01-01T15:59:59Z", "Asia/Shanghai"))
        assertEquals("trash", decideLifecycleTransition("once", "2027-01-01", "delete", "normal", true, 2, null, "2027-01-01T16:00:00Z", "Asia/Shanghai"))
        assertEquals("archive", decideLifecycleTransition("once", "2027-01-01", "archive", "normal", true, 2, null, "2027-01-02T00:00:00Z", "UTC"))
        assertEquals("none", decideLifecycleTransition("once", "2027-01-01", "delete", "normal", true, 2, 1, "2027-01-02T00:00:00Z", "UTC"))
        assertEquals("none", decideLifecycleTransition("cycle", "2027-01-01", "delete", "normal", true, 2, null, "2027-01-02T00:00:00Z", "UTC"))
        assertEquals("purge", decideLifecycleTransition("once", "2027-01-01", "delete", "trashed", true, 2, null,
            "2027-01-08T00:00:00Z", "UTC", processedAt = "2027-01-01T00:00:00Z", purgeAt = "2027-01-08T00:00:00Z"))
        assertEquals("none", decideLifecycleTransition("once", "2027-01-01", "delete", "trashed", true, 2, null,
            "2027-01-07T23:59:59Z", "UTC", processedAt = "2027-01-01T00:00:00Z", purgeAt = "2027-01-08T00:00:00Z"))
    }

    @Test fun reminderPlannerRespectsRulesAndHorizon() {
        val now = Instant.parse("2027-01-01T00:00:00Z")
        val sub = Subscription(
            id = "s1", name = "Test", expiryDate = "2027-01-04", isActive = true, lifecycleState = "normal",
            reminderRules = listOf(
                ReminderRule("r1", "before_expiry", 3, "days", "exact", "once", null, "renewed", true),
                ReminderRule("r2", "on_expiry", 0, "days", "exact", "once", null, "renewed", true),
            ),
        )
        val plan = buildLocalReminderPlan(listOf(sub), listOf("09:00"), "Asia/Shanghai", now, maxSlots = 120, serverId = "srv")
        assertEquals(2, plan.size)
        assertTrue(plan[0].scheduledAt.isBefore(plan[1].scheduledAt))
        assertEquals("r1", plan[0].ruleId)
        // once-per-day key de-dup
        val onceKeys = plan.mapNotNull { it.onceKey }.toSet()
        assertEquals(2, onceKeys.size)
        val second = buildLocalReminderPlan(listOf(sub), listOf("09:00"), "Asia/Shanghai", now, serverId = "srv", consumedOnceKeys = onceKeys)
        assertEquals(0, second.size)
        // lifetime and inactive are never scheduled
        val excluded = listOf(
            sub.copy(id = "a", isActive = false),
            sub.copy(id = "b", subscriptionMode = "lifetime", expiryDate = null),
            sub.copy(id = "c", subscriptionMode = "once", expiryDate = "2026-12-30"),
        )
        assertEquals(0, buildLocalReminderPlan(excluded, listOf("09:00"), "Asia/Shanghai", now).size)
    }

    @Test fun rangeAndAfterExpiryRules() {
        val now = Instant.parse("2027-01-01T00:00:00Z")
        val rangeSub = Subscription(id = "r", name = "Range", expiryDate = "2027-01-05", reminderRules = listOf(
            ReminderRule("rr", "before_expiry", 3, "days", "range", "once", null, "renewed", true),
        ))
        val rangePlan = buildLocalReminderPlan(listOf(rangeSub), listOf("09:00"), "Asia/Shanghai", now, maxSlots = 20)
        assertTrue(rangePlan.size in 3..4)
        val overdueSub = Subscription(id = "o", name = "Overdue", expiryDate = "2026-12-30", reminderRules = listOf(
            ReminderRule("ro", "after_expiry", 1, "hours", "exact", null, 24, "acknowledged", true),
        ))
        val overduePlan = buildLocalReminderPlan(listOf(overdueSub), emptyList(), "Asia/Shanghai", now, maxSlots = 20, horizonDays = 3)
        assertTrue(overduePlan.isNotEmpty())
        assertTrue(overduePlan.all { it.title == "订阅已逾期" })
    }

    @Test fun dashboardDateResolutionNeverFakesToday() {
        val now = Instant.parse("2027-01-01T00:00:00Z")
        fun entry(date: String?, days: Int?) = DashboardUpcomingEntry("n", "id", 10.0, 10.0, "CNY", date, days, DashboardPriceState.PRICED, null, "cycle", true, JsonObject(emptyMap()))
        assertEquals(0, resolveUpcomingDisplay(entry("2027-01-01", 0), "UTC", now).days)
        assertEquals(1, resolveUpcomingDisplay(entry("2027-01-02", 1), "UTC", now).days)
        assertEquals(5, resolveUpcomingDisplay(entry("2027-01-06", 5), "UTC", now).days)
        assertEquals(7, resolveUpcomingDisplay(entry("2027-01-08", 7), "UTC", now).days)
        assertEquals(-1, resolveUpcomingDisplay(entry("2026-12-31", null), "UTC", now).days)
        val unknown = resolveUpcomingDisplay(entry(null, null), "UTC", now)
        assertEquals("到期日待确认", unknown.subtitle)
        assertFalse(unknown.subtitle.contains("· 今天到期"))
        val tz = resolveUpcomingDisplay(entry("2027-01-01T23:30:00Z", null), "Asia/Shanghai", now)
        assertEquals("2027-01-02", tz.dateText)
        assertTrue(tz.dateDisagreesWithServer == false)
    }

    @Test fun backupValidationAndVersionParsing() {
        val valid = buildJsonObject {
            put("format", "substracker-backup")
            put("subscriptions", buildJsonArray { add(JsonPrimitive("x")) })
            put("categories", buildJsonArray { add(JsonPrimitive("c")) })
        }.toString()
        assertTrue(validateBackupJson(valid).ok)
        assertEquals(1, validateBackupJson(valid).subscriptionCount)
        assertFalse(validateBackupJson("[]").ok)
        assertFalse(validateBackupJson("not json").ok)
        assertFalse(validateBackupJson("""{"format":"other","subscriptions":[]}""").ok)
        assertFalse(validateBackupJson("x".repeat(MAX_BACKUP_IMPORT_BYTES + 1)).ok)
        val tooMany = buildJsonObject { put("subscriptions", buildJsonArray { repeat(5001) { add(JsonPrimitive("x")) } }) }.toString()
        assertFalse(validateBackupJson(tooMany).ok)
        assertTrue(AppVersion.parse("v1.2.3-rc.1") > AppVersion.parse("1.2.3-beta.9"))
        assertTrue(AppVersion.parse("1.2.3") > AppVersion.parse("1.2.3-rc.1"))
        assertTrue(AppVersion.parse("2.0.0") > AppVersion.parse("1.9.9"))
        assertEquals("a".repeat(64), UpdateParsing.parseSha256ForAsset("${"a".repeat(64)}  *app-arm64-v8a.apk\n", "app-arm64-v8a.apk"))
        assertNull(UpdateParsing.parseSha256ForAsset("bad", "x"))
    }

    @Test fun capabilitySupportsModesAndActions() {
        val cap = SubscriptionModesCapability(1, listOf("cycle", "reset"), listOf("keep"), 7, false)
        assertFalse(cap.supportsOnce)
        assertFalse(cap.supportsLifetime)
        assertFalse(cap.supportsAction(dev.sqdevs.substracker.domain.logic.ExpiryAction.DELETE))
        assertTrue(cap.supportsAction(dev.sqdevs.substracker.domain.logic.ExpiryAction.KEEP))
        val full = SubscriptionModesCapability(1, listOf("cycle", "once", "lifetime"), listOf("delete", "archive", "keep"), 7, true)
        assertTrue(full.supportsOnce)
        assertTrue(full.supportsAction(dev.sqdevs.substracker.domain.logic.ExpiryAction.DELETE))
    }
}
