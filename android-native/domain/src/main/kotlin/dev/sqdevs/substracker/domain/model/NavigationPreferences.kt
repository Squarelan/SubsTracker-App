package dev.sqdevs.substracker.domain.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

enum class DockId(val wire: String, val defaultLabel: String) {
    SUBSCRIPTIONS("subscriptions", "订阅"),
    DASHBOARD("dashboard", "仪表盘"),
    LOGS("logs", "日志"),
    SETTINGS("settings", "设置");

    companion object {
        fun parse(raw: String?): DockId? = entries.firstOrNull { it.wire == raw }
        val canonicalOrder = listOf(SUBSCRIPTIONS, DASHBOARD, LOGS, SETTINGS)
        val protectedIds = setOf(SUBSCRIPTIONS, SETTINGS)
    }
}

enum class DockLabels { BOTH, ICONS, TEXT;
    val wire: String get() = name.lowercase()
    companion object { fun parse(raw: String?) = when (raw) { "icons" -> ICONS; "text" -> TEXT; else -> BOTH } }
}
enum class DockSearch { TOP, INLINE, DETACHED;
    val wire: String get() = name.lowercase()
    companion object { fun parse(raw: String?) = when (raw) { "inline" -> INLINE; "detached" -> DETACHED; else -> TOP } }
}
enum class DockScrollMode { FIXED, COMPACT, HIDE;
    val wire: String get() = name.lowercase()
    companion object { fun parse(raw: String?) = when (raw) { "compact" -> COMPACT; "hide" -> HIDE; else -> FIXED } }
}
enum class DockMotion { STATIC, STANDARD, BOUNCY;
    val wire: String get() = if (this == STATIC) "static" else name.lowercase()
    companion object { fun parse(raw: String?) = when (raw) { "static" -> STATIC; "bouncy" -> BOUNCY; else -> STANDARD } }
}
enum class GlassPreset { CLEAR, FROSTED, SOLID, CUSTOM;
    val wire: String get() = name.lowercase()
    companion object { fun parse(raw: String?) = when (raw) { "clear" -> CLEAR; "frosted" -> FROSTED; "solid" -> SOLID; else -> CUSTOM } }
}

data class GlassMaterialTuning(
    val blur: Float = 8f,
    val alphaLight: Float = 0.42f,
    val alphaDark: Float = 0.28f,
    val refraction: Float = 14f,
    val highlight: Float = 0.46f,
    val readability: Float = 0.75f,
    val indicatorStrength: Float = 0.80f,
    val dispersion: Float = 0.50f,
) {
    fun normalized(): GlassMaterialTuning = GlassMaterialTuning(
        blur.coerceIn(0f, 24f), alphaLight.coerceIn(0.10f, 0.95f), alphaDark.coerceIn(0.10f, 0.95f),
        refraction.coerceIn(0f, 24f), highlight.coerceIn(0f, 1.20f), readability.coerceIn(0f, 1f),
        indicatorStrength.coerceIn(0f, 1.20f), dispersion.coerceIn(0f, 1f),
    )
    fun toJson(): JsonObject = buildJsonObject {
        put("blur", blur); put("alphaLight", alphaLight); put("alphaDark", alphaDark)
        put("refraction", refraction); put("highlight", highlight); put("readability", readability)
        put("indicatorStrength", indicatorStrength); put("dispersion", dispersion)
    }
    companion object {
        fun fromJson(obj: JsonObject?): GlassMaterialTuning {
            if (obj == null) return GlassMaterialTuning()
            fun f(key: String, fallback: Float, min: Float, max: Float): Float =
                obj[key]?.jsonPrimitive?.doubleOrNull?.toFloat()?.takeIf { it.isFinite() }?.coerceIn(min, max) ?: fallback
            return GlassMaterialTuning(
                f("blur", 8f, 0f, 24f), f("alphaLight", 0.42f, 0.10f, 0.95f), f("alphaDark", 0.28f, 0.10f, 0.95f),
                f("refraction", 14f, 0f, 24f), f("highlight", 0.46f, 0f, 1.20f), f("readability", 0.75f, 0f, 1f),
                f("indicatorStrength", 0.80f, 0f, 1.20f), f("dispersion", 0.50f, 0f, 1f),
            )
        }
    }
}

/** Grapheme-aware label sanitizer: at most 4 user-perceived characters, empty restores default. */
fun sanitizeDockLabel(raw: String): String {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return ""
    var count = 0
    var i = 0
    val sb = StringBuilder()
    val keep = { }
    while (i < trimmed.length && count < 4) {
        val cp = trimmed.codePointAt(i)
        val isRi = cp in 0x1F1E6..0x1F1FF
        val start = i
        i += Character.charCount(cp)
        if (isRi && i < trimmed.length && trimmed.codePointAt(i) in 0x1F1E6..0x1F1FF) {
            i += Character.charCount(trimmed.codePointAt(i))
        }
        while (i < trimmed.length) {
            val next = trimmed.codePointAt(i)
            val ext = next in 0x1F3FB..0x1F3FF || next in 0xFE00..0xFE0F || next in 0xE0020..0xE007F
            if (ext) { i += Character.charCount(next); continue }
            if (next == 0x200D && i + Character.charCount(next) < trimmed.length) {
                i += Character.charCount(next)
                val joined = trimmed.codePointAt(i)
                i += Character.charCount(joined)
                continue
            }
            break
        }
        sb.append(trimmed, start, i)
        count++
    }
    return sb.toString().trim()
}

data class NavigationPreferences(
    val schema: Int = 1,
    val order: List<DockId> = DockId.canonicalOrder,
    val hidden: Set<DockId> = emptySet(),
    val labelsById: Map<DockId, String> = emptyMap(),
    val labels: DockLabels = DockLabels.BOTH,
    val search: DockSearch = DockSearch.TOP,
    val scroll: DockScrollMode = DockScrollMode.FIXED,
    val floating: Boolean = true,
    val height: Int = 64,
    val widthPercent: Int? = null,
    val sideMargin: Int = 16,
    val bottomGap: Int = 10,
    val drag: Boolean = true,
    val haptics: Boolean = true,
    val motion: DockMotion = DockMotion.STANDARD,
    val glassButtons: Boolean = true,
    val preset: GlassPreset = GlassPreset.CUSTOM,
    val material: GlassMaterialTuning = GlassMaterialTuning(),
    val unknownSchemaJson: String? = null,
) {
    val effectiveScroll: DockScrollMode
        get() = if (labels == DockLabels.TEXT && scroll == DockScrollMode.COMPACT) DockScrollMode.FIXED else scroll
    val visibleOrder: List<DockId> get() = order.filterNot { hidden.contains(it) }
    fun labelFor(id: DockId): String = labelsById[id]?.takeIf { it.isNotBlank() } ?: id.defaultLabel

    fun normalize(): NavigationPreferences {
        val ordered = LinkedHashSet<DockId>()
        order.forEach { ordered.add(it) }
        DockId.canonicalOrder.forEach { ordered.add(it) }
        return copy(
            order = ordered.toList(),
            hidden = hidden.filterNot { DockId.protectedIds.contains(it) }.toSet(),
            labelsById = labelsById.mapValues { sanitizeDockLabel(it.value) }.filterValues { it.isNotEmpty() },
            height = normalizeHeight(height),
            widthPercent = widthPercent?.coerceIn(74, 98),
            sideMargin = sideMargin.coerceIn(0, 32),
            bottomGap = bottomGap.coerceIn(8, 36),
            material = material.normalized(),
        )
    }

    fun toJson(): JsonObject = buildJsonObject {
        put("schema", 1)
        put("order", buildJsonArray { order.forEach { add(JsonPrimitive(it.wire)) } })
        put("hidden", buildJsonArray { hidden.forEach { add(JsonPrimitive(it.wire)) } })
        put("labelsById", buildJsonObject { labelsById.forEach { (k, v) -> put(k.wire, v) } })
        put("labels", labels.wire); put("search", search.wire); put("scroll", scroll.wire)
        put("floating", floating); put("height", height)
        if (widthPercent != null) put("widthPercent", widthPercent!!)
        put("sideMargin", sideMargin); put("bottomGap", bottomGap)
        put("drag", drag); put("haptics", haptics); put("motion", motion.wire)
        put("glassButtons", glassButtons); put("preset", preset.wire); put("material", material.toJson())
    }

    fun encode(): String = Json.encodeToString(JsonObject.serializer(), toJson())

    companion object {
        val DEFAULT = NavigationPreferences()
        val DYNAMIC = NavigationPreferences(
            floating = true, labels = DockLabels.BOTH, search = DockSearch.DETACHED,
            scroll = DockScrollMode.COMPACT, height = 64, widthPercent = 94, bottomGap = 14,
            motion = DockMotion.BOUNCY, preset = GlassPreset.CLEAR,
        ).normalize()

        fun normalizeHeight(value: Int): Int {
            val c = value.coerceIn(56, 76)
            return if (c % 2 == 1) (c + 1).coerceAtMost(76) else c
        }

        fun decode(raw: String?): NavigationPreferences {
            if (raw.isNullOrBlank()) return DEFAULT
            return runCatching {
                val el = Json.parseToJsonElement(raw) as? JsonObject ?: return DEFAULT
                val schema = el["schema"]?.jsonPrimitive?.intOrNull ?: 1
                val prefs = fromJson(el)
                if (schema > 1) prefs.copy(schema = schema, unknownSchemaJson = raw) else prefs
            }.getOrDefault(DEFAULT)
        }

        fun fromJson(el: JsonObject): NavigationPreferences {
            val order = (el["order"] as? JsonArray)?.mapNotNull { DockId.parse(it.jsonPrimitive.contentOrNull) }
                ?.distinct()?.toMutableList() ?: mutableListOf()
            DockId.canonicalOrder.forEach { if (!order.contains(it)) order.add(it) }
            val hidden = (el["hidden"] as? JsonArray)?.mapNotNull { DockId.parse(it.jsonPrimitive.contentOrNull) }
                ?.filterNot { DockId.protectedIds.contains(it) }?.toSet() ?: emptySet()
            val labels = (el["labelsById"] as? JsonObject)?.entries?.mapNotNull { (k, v) ->
                val id = DockId.parse(k) ?: return@mapNotNull null
                val s = sanitizeDockLabel(v.jsonPrimitive.contentOrNull ?: "")
                if (s.isEmpty()) null else id to s
            }?.toMap() ?: emptyMap()
            fun dbl(key: String) = el[key]?.jsonPrimitive?.doubleOrNull
            return NavigationPreferences(
                order = order,
                hidden = hidden, labelsById = labels,
                labels = DockLabels.parse(el["labels"]?.jsonPrimitive?.contentOrNull),
                search = DockSearch.parse(el["search"]?.jsonPrimitive?.contentOrNull),
                scroll = DockScrollMode.parse(el["scroll"]?.jsonPrimitive?.contentOrNull),
                floating = el["floating"]?.jsonPrimitive?.booleanOrNull ?: true,
                height = normalizeHeight(dbl("height")?.toInt() ?: 64),
                widthPercent = dbl("widthPercent")?.toInt()?.coerceIn(74, 98),
                sideMargin = (dbl("sideMargin")?.toInt() ?: 16).coerceIn(0, 32),
                bottomGap = (dbl("bottomGap")?.toInt() ?: 10).coerceIn(8, 36),
                drag = el["drag"]?.jsonPrimitive?.booleanOrNull ?: true,
                haptics = el["haptics"]?.jsonPrimitive?.booleanOrNull ?: true,
                motion = DockMotion.parse(el["motion"]?.jsonPrimitive?.contentOrNull),
                glassButtons = el["glassButtons"]?.jsonPrimitive?.booleanOrNull ?: true,
                preset = GlassPreset.parse(el["preset"]?.jsonPrimitive?.contentOrNull),
                material = GlassMaterialTuning.fromJson(el["material"] as? JsonObject),
            ).normalize()
        }
    }
}
