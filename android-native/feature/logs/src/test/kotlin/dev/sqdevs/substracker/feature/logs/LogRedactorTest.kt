package dev.sqdevs.substracker.feature.logs

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LogRedactorTest {
    @Test fun redactsHeadersQueriesSecretsAndWebhookUrls() {
        val raw = "Authorization: Bearer TOPSECRET-TOKEN https://hooks.example.com/path?token=QUERYSECRET&x=1 " +
            "{\"password\":\"PWSECRET\",\"bot_token\":\"123456789:ABCDEFGHIJKLMNOPQRSTUVWXYZ\"} token=KVSECRET"
        val redacted = LogRedactor.redact(raw)
        listOf("TOPSECRET-TOKEN", "QUERYSECRET", "PWSECRET", "123456789:ABCDEFGHIJKLMNOPQRSTUVWXYZ", "KVSECRET").forEach {
            assertFalse("leaked $it in $redacted", redacted.contains(it))
        }
        assertTrue(redacted.contains("[REDACTED]"))
    }

    @Test fun keepsSafeContentReadable() {
        assertEqualsSafe("渠道 telegram 发送失败，HTTP 429", "渠道 telegram 发送失败，HTTP 429")
        assertEqualsSafe("订阅 Netflix 到期提醒", "订阅 Netflix 到期提醒")
    }

    private fun assertEqualsSafe(expected: String, raw: String) {
        org.junit.Assert.assertEquals(expected, LogRedactor.redact(raw))
    }
}
