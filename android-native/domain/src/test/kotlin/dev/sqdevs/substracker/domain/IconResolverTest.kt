package dev.sqdevs.substracker.domain

import dev.sqdevs.substracker.domain.logic.ICON_FALLBACK_COLOR
import dev.sqdevs.substracker.domain.logic.ICON_FALLBACK_SYMBOL
import dev.sqdevs.substracker.domain.logic.channelCatalog
import dev.sqdevs.substracker.domain.logic.channelFieldCount
import dev.sqdevs.substracker.domain.logic.graphemeCount
import dev.sqdevs.substracker.domain.logic.iconColors
import dev.sqdevs.substracker.domain.logic.iconSymbols
import dev.sqdevs.substracker.domain.logic.resolveSubscriptionIcon
import dev.sqdevs.substracker.domain.logic.validateIconCharacter
import dev.sqdevs.substracker.domain.logic.validateIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class IconResolverTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test fun sharedIconCasesMatchFrozenExpectations() {
        val raw = javaClass.classLoader!!.getResourceAsStream("fixtures/icon-cases.json")!!.bufferedReader().readText()
        val cases = json.parseToJsonElement(raw) as JsonArray
        assertTrue(cases.size >= 12)
        for (el in cases) {
            val obj = el as JsonObject
            val name = obj["name"]!!.jsonPrimitive.content
            val fields = (obj["fields"] as? JsonArray)?.map { it.jsonPrimitive.content } ?: emptyList()
            val choiceObj = obj["choice"] as? JsonObject
            val map = LinkedHashMap<String, Any?>()
            if (choiceObj != null) {
                for ((k, v) in choiceObj) {
                    if (v is JsonNull) map[k] = null
                    else if (k == "v" || k == "extra") map[k] = (v as? JsonPrimitive)?.content?.toIntOrNull() ?: (v as? JsonPrimitive)?.content
                    else map[k] = (v as? JsonPrimitive)?.contentOrNull
                }
            }
            val expectedValid = obj["valid"]!!.jsonPrimitive.booleanOrNull == true
            val validation = validateIconPreference(map)
            assertEquals("valid mismatch for $name", expectedValid, validation.valid)
            val expected = obj["expected"] as? JsonObject
            if (expected != null) {
                val resolved = resolveSubscriptionIcon(fields, validation.preference)
                assertEquals("value mismatch for $name", expected["value"]?.jsonPrimitive?.contentOrNull, resolved.value)
                assertEquals("mode mismatch for $name", expected["mode"]?.jsonPrimitive?.contentOrNull, resolved.mode)
                assertEquals("color mismatch for $name", expected["color"]?.jsonPrimitive?.contentOrNull, resolved.color)
            }
        }
    }

    @Test fun catalogHas36SymbolsAnd10Colors() {
        assertEquals(36, iconSymbols.size)
        assertEquals(36, iconSymbols.map { it.id }.toSet().size)
        assertEquals(10, iconColors.size)
        assertEquals(0, iconColors.first { it.id == "blue" }.legacyIndex)
        assertEquals(9, iconColors.first { it.id == "black" }.legacyIndex)
    }

    @Test fun characterBoundariesAndEmojiClusters() {
        assertNull(validateIconCharacter("云"))
        assertNull(validateIconCharacter("👩🏽‍💻"))
        assertNull(validateIconCharacter("🇨🇳"))
        assertEquals(1, graphemeCount("👩🏽‍💻"))
        assertEquals(1, graphemeCount("🇨🇳"))
        assertNotNull(validateIconCharacter(""))
        assertNotNull(validateIconCharacter("ab"))
        assertNotNull(validateIconCharacter("a b"))
        assertNotNull(validateIconCharacter("\u200Dabc"))
        assertNotNull(validateIconCharacter("<"))
    }

    @Test fun unknownValuesFallbackSafely() {
        val unknownSymbol = SubscriptionIconPreference(1, "symbol", "not-a-symbol", "not-a-color")
        val resolved = resolveSubscriptionIcon(listOf("Netflix"), unknownSymbol)
        assertEquals("play", resolved.value)
        assertEquals("red", resolved.color)
        val fallback = resolveSubscriptionIcon(listOf("Gmail"))
        assertEquals(ICON_FALLBACK_SYMBOL, fallback.value)
        assertEquals(ICON_FALLBACK_COLOR, fallback.color)
        val future = SubscriptionIconPreference(2, "auto", null, "teal")
        assertEquals("teal", resolveSubscriptionIcon(listOf("Netflix"), future).color)
    }

    @Test fun channelCatalogMatchesMatrix() {
        assertEquals(11, channelCatalog.size)
        assertEquals(32, channelFieldCount())
        val descriptor = channelCatalog.first { it.id == "telegram" }
        val payload = dev.sqdevs.substracker.domain.logic.buildChannelSavePayload(
            descriptor,
            mapOf("TG_CHAT_ID" to "123", "TG_BOT_TOKEN" to "", "TG_TOPIC_ID" to ""),
            emptyMap(), emptyMap(), setOf("TG_BOT_TOKEN"),
        )
        assertEquals("123", payload["TG_CHAT_ID"])
        assertTrue(!payload.containsKey("TG_BOT_TOKEN"))
        assertEquals(listOf("TG_BOT_TOKEN"), payload["CLEAR_SECRET_FIELDS"])
        val overrides = dev.sqdevs.substracker.domain.logic.buildChannelTestOverrides(
            descriptor, mapOf("TG_CHAT_ID" to "999", "TG_BOT_TOKEN" to "new"), emptyMap(), emptyMap(),
        )
        assertEquals("new", overrides["TG_BOT_TOKEN"])
        assertTrue(!overrides.containsKey("CLEAR_SECRET_FIELDS"))
    }
}
