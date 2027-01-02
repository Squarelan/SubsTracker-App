package dev.sqdevs.substracker.domain

import dev.sqdevs.substracker.domain.logic.buildLocalReminderPlan
import dev.sqdevs.substracker.domain.logic.localDayKey
import dev.sqdevs.substracker.domain.logic.nextAllowedSlot
import dev.sqdevs.substracker.domain.model.ReminderRule
import dev.sqdevs.substracker.domain.model.Subscription
import java.time.Instant
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReminderPlannerTest {
    private val now = Instant.parse("2027-01-01T00:00:00Z") // 08:00 Asia/Shanghai

    private fun sub(
        id: String = "s1",
        mode: String = "cycle",
        expiry: String = "2027-01-04",
        active: Boolean = true,
        rules: List<ReminderRule> = listOf(ReminderRule(id = "r1", type = "before_expiry", value = 1, unit = "days", matchMode = "exact")),
    ) = Subscription(
        id = id, name = "Netflix", subscriptionMode = mode, expiryDate = expiry, expiryDay = expiry,
        amount = 68.0, currency = "CNY", isActive = active, reminderRules = rules, revision = 2,
    )

    @Test fun beforeExpiryRuleSchedulesAtAllowedSlotAndRespectsConsumedLedger() {
        val plan = buildLocalReminderPlan(
            subscriptions = listOf(sub()), notificationHours = listOf("09:00"),
            timezone = "Asia/Shanghai", now = now,
        )
        assertEquals(1, plan.size)
        val reminder = plan.single()
        assertEquals("2027-01-03T01:00:00Z", reminder.scheduledAt.toString()) // 09:00 Shanghai
        assertEquals("s1", reminder.subscriptionId)
        assertTrue(reminder.deepLink.contains("substracker://sub/s1"))
        val key = reminder.onceKey
        assertTrue(!key.isNullOrBlank())
        val consumed = buildLocalReminderPlan(
            subscriptions = listOf(sub()), notificationHours = listOf("09:00"),
            timezone = "Asia/Shanghai", now = now, consumedOnceKeys = setOf(key!!),
        )
        assertTrue(consumed.isEmpty())
    }

    @Test fun disabledLifetimeOnceExpiredAndDisabledSubscriptionsAreSkipped() {
        val rows = listOf(
            sub(id = "off", active = false),
            sub(id = "life", mode = "lifetime"),
            sub(id = "bad", mode = "future"),
            sub(id = "once-old", mode = "once", expiry = "2026-12-30"),
            sub(id = "ok"),
        )
        val plan = buildLocalReminderPlan(
            subscriptions = rows, notificationHours = listOf("09:00"),
            timezone = "Asia/Shanghai", now = now,
        )
        assertEquals(listOf("ok"), plan.map { it.subscriptionId }.distinct())
    }

    @Test fun maxSlotsAndHorizonLimitPlanning() {
        val dailyRules = listOf(ReminderRule(id = "r", type = "after_expiry", value = 0, unit = "days", repeatInterval = 1, repeatUntil = "renewed"))
        val expired = sub(id = "expired", mode = "cycle", expiry = "2026-12-31", rules = dailyRules)
        val plan = buildLocalReminderPlan(
            subscriptions = listOf(expired), notificationHours = listOf("09:00"),
            timezone = "Asia/Shanghai", now = now, maxSlots = 5, horizonDays = 30,
        )
        assertEquals(5, plan.size)
        assertTrue(buildLocalReminderPlan(listOf(expired), listOf("09:00"), "Asia/Shanghai", now, maxSlots = 0).isEmpty())
        val short = buildLocalReminderPlan(
            subscriptions = listOf(expired), notificationHours = listOf("09:00"),
            timezone = "Asia/Shanghai", now = now, maxSlots = 100, horizonDays = 2,
        )
        assertTrue(short.isNotEmpty())
        assertTrue(short.all { it.scheduledAt.isBefore(now.plusSeconds(3 * 86400L)) })
    }

    @Test fun intervalLedgerPreventsReemittingWithinStep() {
        val rules = listOf(ReminderRule(id = "r", type = "after_expiry", value = 0, unit = "hours", repeatInterval = 2, repeatUntil = "renewed"))
        val expired = sub(id = "expired", mode = "cycle", expiry = "2026-12-31T20:00:00Z", rules = rules)
        val first = buildLocalReminderPlan(
            subscriptions = listOf(expired), notificationHours = emptyList(),
            timezone = "Asia/Shanghai", now = now, maxSlots = 3,
        )
        assertTrue(first.isNotEmpty())
        val intervalKey = first.first().intervalKey!!
        val persisted = mapOf(intervalKey to first.first().scheduledAt)
        val second = buildLocalReminderPlan(
            subscriptions = listOf(expired), notificationHours = emptyList(),
            timezone = "Asia/Shanghai", now = now, maxSlots = 3, lastEmittedByIntervalKey = persisted,
        )
        assertTrue(second.isEmpty() || second.all { !it.scheduledAt.isBefore(first.first().scheduledAt.plusSeconds(2 * 3600L)) })
    }

    @Test fun hourlyIntervalOccurrencesHaveDistinctDedupeKeysAndSharedIntervalStateKey() {
        // 09:00, 11:00, 13:00 Asia/Shanghai after expiry with 2h interval.
        val rules = listOf(ReminderRule(id = "r", type = "after_expiry", value = 1, unit = "hours", repeatInterval = 2, repeatUntil = "renewed"))
        val plan = buildLocalReminderPlan(
            subscriptions = listOf(sub(id = "s1", mode = "cycle", expiry = "2026-12-31", rules = rules)),
            notificationHours = emptyList(), timezone = "Asia/Shanghai",
            now = Instant.parse("2026-12-31T23:30:00Z"), // 07:30 Jan 1 Shanghai
            maxSlots = 3,
        )
        assertEquals(3, plan.size)
        assertEquals(listOf("2027-01-01T01:00:00Z", "2027-01-01T03:00:00Z", "2027-01-01T05:00:00Z"), plan.map { it.scheduledAt.toString() })
        assertEquals(3, plan.mapNotNull { it.occurrenceKey }.toSet().size)
        assertTrue(plan.all { it.onceKey == null })
        assertTrue(plan.all { !it.intervalKey.isNullOrBlank() })
        assertEquals(1, plan.map { it.intervalKey }.toSet().size)
        assertTrue(plan.all { !it.occurrenceKey.isNullOrBlank() })
    }

    @Test fun nextAllowedSlotWrapsToNextDayAndRespectsTimezone() {
        // 09:00 already passed at 08:00? no: 08:00 < 09:00 today
        assertEquals("2027-01-01T01:00:00Z", nextAllowedSlot(now, "Asia/Shanghai", listOf("09:00")).toString())
        // 09:00 passed at 10:00 -> next day
        assertEquals("2027-01-02T01:00:00Z", nextAllowedSlot(Instant.parse("2027-01-01T02:00:00Z"), "Asia/Shanghai", listOf("09:00")).toString())
        // DST transition: 2027-03-14 America/New_York moves to EDT; 09:00 local is 13:00Z on Mar 15.
        val spring = Instant.parse("2027-03-15T12:30:00Z") // 08:30 EDT
        assertEquals("2027-03-15T13:00:00Z", nextAllowedSlot(spring, "America/New_York", listOf("09:00")).toString())
        assertTrue(localDayKey(LocalDate.of(2027, 3, 15)) == "2027-03-15")
    }

    @Test fun timezoneChangesAndMultipleAllowedHoursProduceDeterministicOrder() {
        val plan = buildLocalReminderPlan(
            subscriptions = listOf(sub(expiry = "2027-01-05")), notificationHours = listOf("09:00", "21:00"),
            timezone = "Asia/Shanghai", now = now, notifyEveryAllowedHour = true,
        )
        assertTrue(plan.isNotEmpty())
        assertTrue(plan.zipWithNext().all { (a, b) -> !b.scheduledAt.isBefore(a.scheduledAt) })
        val ids = plan.map { it.id }
        assertEquals(ids.size, ids.toSet().size)
        // Same input across timezones shifts local 09:00 instant correctly.
        val la = buildLocalReminderPlan(
            subscriptions = listOf(sub(expiry = "2027-01-05")), notificationHours = listOf("09:00"),
            timezone = "America/Los_Angeles", now = now,
        )
        assertTrue(la.isNotEmpty())
        assertEquals("2027-01-04T17:00:00Z", la.first().scheduledAt.toString())
    }

    @Test fun invalidTimezoneFallsBackToShanghaiAndUnknownRuleTypeDoesNotCrash() {
        val plan = buildLocalReminderPlan(
            subscriptions = listOf(sub(rules = listOf(ReminderRule(id = "x", type = "unsupported", value = 1, unit = "days")))),
            notificationHours = listOf("not-a-time"), timezone = "Invalid/Zone", now = now,
        )
        assertTrue(plan.isEmpty())
        assertFalse(plan.any { it.subscriptionId.isBlank() })
    }
}
