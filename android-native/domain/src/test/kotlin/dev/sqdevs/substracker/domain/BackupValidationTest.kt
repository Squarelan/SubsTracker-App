package dev.sqdevs.substracker.domain

import dev.sqdevs.substracker.domain.logic.MAX_BACKUP_IMPORT_BYTES
import dev.sqdevs.substracker.domain.logic.buildSecureTokenHex
import dev.sqdevs.substracker.domain.logic.validateBackupJson
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BackupValidationTest {
    private val valid = """{"format":"substracker-backup","config":{"timezone":"Asia/Shanghai"},"categories":["影音","工作"],"subscriptions":[{"id":"s1","name":"Netflix"},{"id":"s2"}],"reminderRules":{"s1":[{"id":"r1"}],"s2":[]}}"""

    @Test fun validBackupCountsAndPreservesPayload() {
        val res = validateBackupJson(valid)
        assertTrue(res.ok)
        assertEquals(2, res.subscriptionCount)
        assertEquals(1, res.ruleCount)
        assertEquals(2, res.categoryCount)
        assertTrue(res.hasConfig)
        assertNotNull(res.backup)
        assertNull(res.error)
    }

    @Test fun rejectsOversizeMalformedWrongShapeAndWrongFormat() {
        assertFalse(validateBackupJson("x".repeat(MAX_BACKUP_IMPORT_BYTES + 1)).ok)
        assertTrue(validateBackupJson("not json").error!!.contains("合法 JSON"))
        assertTrue(validateBackupJson("[]").error!!.contains("JSON 对象"))
        assertTrue(validateBackupJson("""{"format":"other","subscriptions":[]}""").error!!.contains("不支持的备份格式"))
        assertTrue(validateBackupJson("""{"format":"substracker-backup"}""").error!!.contains("缺少 subscriptions"))
    }

    @Test fun subscriptionCountCapIsEnforcedAt5000() {
        val atLimit = """{"subscriptions":[${List(5000) { "{}" }.joinToString(",")}]}"""
        assertTrue(validateBackupJson(atLimit).ok)
        val overLimit = """{"subscriptions":[${List(5001) { "{}" }.joinToString(",")}]}"""
        val res = validateBackupJson(overLimit)
        assertFalse(res.ok)
        assertTrue(res.error!!.contains("5000"))
    }

    @Test fun secureTokenHexHasRequestedEntropyAndFormat() {
        val a = buildSecureTokenHex(32)
        val b = buildSecureTokenHex(32)
        assertEquals(64, a.length)
        assertTrue(a.matches(Regex("^[0-9a-f]{64}$")))
        assertTrue(a != b)
    }
}
