package dev.sqdevs.substracker.domain.logic

import dev.sqdevs.substracker.domain.model.SubscriptionIconPreference
import dev.sqdevs.substracker.domain.model.SubscriptionIconState
import java.text.Normalizer

data class IconColorSpec(val id: String, val label: String, val legacyIndex: Int, val light: Long, val dark: Long)
data class IconSymbolSpec(val id: String, val label: String, val group: String)
data class IconRuleSpec(val id: String, val color: String, val tokens: List<String>)
data class ResolvedSubscriptionIcon(val mode: String, val value: String, val color: String)
data class IconValidation(val valid: Boolean, val preference: SubscriptionIconPreference? = null, val error: String? = null)

const val ICON_CONTRACT_VERSION = 1
const val ICON_MAX_SCALARS = 16
const val ICON_MAX_UTF8_BYTES = 64
const val ICON_FALLBACK_SYMBOL = "card"
const val ICON_FALLBACK_COLOR = "gray"

val iconGroupLabels: Map<String, String> = linkedMapOf(
    "media" to "影音娱乐", "network" to "网络与云", "work" to "工作开发",
    "learning" to "阅读学习", "communication" to "通讯安全", "life" to "生活出行",
)

val iconColors: List<IconColorSpec> = listOf(
    IconColorSpec("blue", "蓝", 0, 0xFF1867CE, 0xFF296EB4),
    IconColorSpec("indigo", "靛", 1, 0xFF494BC2, 0xFF595AC4),
    IconColorSpec("purple", "紫", 2, 0xFF8339BB, 0xFF8942B9),
    IconColorSpec("pink", "粉", 3, 0xFFBF2676, 0xFFC13677),
    IconColorSpec("red", "红", 4, 0xFFC83335, 0xFFD33E43),
    IconColorSpec("orange", "橙", 5, 0xFFB55400, 0xFFBB5905),
    IconColorSpec("green", "绿", 6, 0xFF147D4A, 0xFF198557),
    IconColorSpec("teal", "青", 7, 0xFF007978, 0xFF0A8181),
    IconColorSpec("gray", "灰", 8, 0xFF616873, 0xFF686E77),
    IconColorSpec("black", "黑", 9, 0xFF1C1C1E, 0xFF37373C),
)

val iconSymbols: List<IconSymbolSpec> = listOf(
    IconSymbolSpec("play", "播放", "media"), IconSymbolSpec("television", "电视", "media"),
    IconSymbolSpec("film", "电影", "media"), IconSymbolSpec("headphones", "耳机", "media"),
    IconSymbolSpec("music", "音乐", "media"), IconSymbolSpec("game", "游戏", "media"),
    IconSymbolSpec("cloud", "云存储", "network"), IconSymbolSpec("globe", "域名", "network"),
    IconSymbolSpec("server", "服务器", "network"), IconSymbolSpec("drive", "硬盘", "network"),
    IconSymbolSpec("wifi", "无线网络", "network"), IconSymbolSpec("network", "网络", "network"),
    IconSymbolSpec("work", "工作", "work"), IconSymbolSpec("code", "开发", "work"),
    IconSymbolSpec("sparkles", "人工智能", "work"), IconSymbolSpec("chip", "芯片", "work"),
    IconSymbolSpec("terminal", "终端", "work"), IconSymbolSpec("grid", "工具", "work"),
    IconSymbolSpec("book", "阅读", "learning"), IconSymbolSpec("study", "学习", "learning"),
    IconSymbolSpec("news", "新闻", "learning"), IconSymbolSpec("pencil", "笔记", "learning"),
    IconSymbolSpec("palette", "设计", "learning"), IconSymbolSpec("camera", "相机", "learning"),
    IconSymbolSpec("chat", "社交", "communication"), IconSymbolSpec("send", "通讯", "communication"),
    IconSymbolSpec("mail", "邮件", "communication"), IconSymbolSpec("phone", "电话", "communication"),
    IconSymbolSpec("lock", "安全", "communication"), IconSymbolSpec("key", "密钥", "communication"),
    IconSymbolSpec("card", "支付", "life"), IconSymbolSpec("cart", "购物", "life"),
    IconSymbolSpec("home", "家庭", "life"), IconSymbolSpec("car", "汽车", "life"),
    IconSymbolSpec("flight", "出行", "life"), IconSymbolSpec("heart", "健康", "life"),
)

val iconRules: List<IconRuleSpec> = listOf(
    IconRuleSpec("music", "green", listOf("spotify", "music", "音乐", "网易云")),
    IconRuleSpec("play", "red", listOf("netflix", "youtube", "emby", "plex", "disney+", "bilibili", "影音", "视频", "流媒体", "娱乐", "video")),
    IconRuleSpec("code", "black", listOf("github", "gitlab", "开发")),
    IconRuleSpec("sparkles", "indigo", listOf("chatgpt", "claude", "gemini", "人工智能", "ai")),
    IconRuleSpec("send", "blue", listOf("telegram", "电报")),
    IconRuleSpec("globe", "teal", listOf("vpn", "域名", "网络", "domain", "cloudflare")),
    IconRuleSpec("server", "blue", listOf("vps", "server", "服务器")),
    IconRuleSpec("cloud", "blue", listOf("云", "cloud", "存储", "drive", "dropbox")),
    IconRuleSpec("book", "orange", listOf("阅读", "学习", "教育", "book", "kindle")),
    IconRuleSpec("grid", "indigo", listOf("工具", "软件")),
    IconRuleSpec("chat", "green", listOf("社交", "通讯")),
    IconRuleSpec("phone", "teal", listOf("保号", "手机", "sim卡")),
)

private val colorById = iconColors.associateBy { it.id }
private val symbolById = iconSymbols.associateBy { it.id }

fun lookupIconColor(id: String?): IconColorSpec = colorById[id] ?: colorById.getValue(ICON_FALLBACK_COLOR)
fun lookupIconSymbol(id: String?): IconSymbolSpec = symbolById[id] ?: symbolById.getValue(ICON_FALLBACK_SYMBOL)
fun isValidIconColorId(id: String?): Boolean = id != null && colorById.containsKey(id)
fun isValidIconSymbolId(id: String?): Boolean = id != null && symbolById.containsKey(id)

private fun isForbiddenCodePoint(cp: Int): Boolean {
    if (cp <= 0x1F || cp in 0x7F..0x9F) return true
    if (cp == 0x20 || cp == 0xA0 || cp == 0x1680 || cp in 0x2000..0x200A ||
        cp == 0x2028 || cp == 0x2029 || cp == 0x202F || cp == 0x205F || cp == 0x3000) return true
    if (cp == '<'.code || cp == '>'.code) return true
    if (cp == 0x061C || cp == 0x200B || cp == 0x200C || cp == 0x200E || cp == 0x200F ||
        cp in 0x202A..0x202E || cp in 0x2060..0x206F || cp == 0xFEFF) return true
    return false
}

private fun isExtender(cp: Int): Boolean =
    cp in 0x1F3FB..0x1F3FF || cp in 0xFE00..0xFE0F || cp in 0xE0020..0xE007F || cp in 0x1F9B0..0x1F9B3

/** Counts user-perceived emoji clusters well enough for ZWJ/skin-tone/flag/VS combinations. */
fun graphemeCount(value: String): Int {
    val cps = value.codePoints().toArray()
    if (cps.isEmpty()) return 0
    var count = 0
    var i = 0
    while (i < cps.size) {
        count++
        val first = cps[i]
        if (first in 0x1F1E6..0x1F1FF && i + 1 < cps.size && cps[i + 1] in 0x1F1E6..0x1F1FF) {
            i += 2
            continue
        }
        i++
        while (i < cps.size) {
            val cp = cps[i]
            if (isExtender(cp)) { i++; continue }
            if (cp == 0x200D && i + 1 < cps.size) { i += 2; continue }
            if (cp == 0x20E3) { i++; continue }
            break
        }
    }
    return count
}

fun validateIconCharacter(value: String): String? {
    if (value.isEmpty()) return "请输入 1 个字符或 Emoji"
    val cps = value.codePoints().toArray()
    if (cps.size > ICON_MAX_SCALARS) return "字符过长（最多 $ICON_MAX_SCALARS 个 Unicode 标量）"
    if (value.toByteArray(Charsets.UTF_8).size > ICON_MAX_UTF8_BYTES) return "字符字节数超出限制"
    if (cps.first() == 0x200D || cps.last() == 0x200D) return "不支持孤立连接符"
    if (cps.first() == 0xFE0F) return "不支持孤立变体选择符"
    for (cp in cps) if (isForbiddenCodePoint(cp)) return "包含不支持的空白、控制符或特殊字符"
    if (graphemeCount(value) != 1) return "仅支持输入单个字符或单个 Emoji"
    return null
}

fun validateIconPreference(raw: Map<String, Any?>): IconValidation {
    val allowed = setOf("v", "mode", "value", "color")
    if (raw.keys != allowed) return IconValidation(false, error = "包含未知或缺失的图标字段")
    val v = (raw["v"] as? Number)?.toInt()
    if (v != ICON_CONTRACT_VERSION) return IconValidation(false, error = "不支持的图标契约版本")
    val colorRaw = raw["color"]
    if (colorRaw != null && (colorRaw !is String || !isValidIconColorId(colorRaw))) return IconValidation(false, error = "不支持的颜色 ID")
    val color = colorRaw as? String
    val mode = raw["mode"]
    val value = raw["value"]
    return when (mode) {
        "auto" -> if (value != null) IconValidation(false, error = "自动模式下 value 必须为 null")
            else IconValidation(true, SubscriptionIconPreference(v, "auto", null, color))
        "symbol" -> if (value !is String || !isValidIconSymbolId(value)) IconValidation(false, error = "未识别的符号 ID")
            else IconValidation(true, SubscriptionIconPreference(v, "symbol", value, color))
        "character" -> {
            if (value !is String) IconValidation(false, error = "自定义字符必须为字符串")
            else validateIconCharacter(value)?.let { IconValidation(false, error = it) }
                ?: IconValidation(true, SubscriptionIconPreference(v, "character", value, color))
        }
        else -> IconValidation(false, error = "不支持的图标模式")
    }
}

fun parseIconPreferenceLenient(raw: Map<String, Any?>?): SubscriptionIconPreference? {
    if (raw == null) return null
    val safeColor = (raw["color"] as? String)?.takeIf { isValidIconColorId(it) }
    val rawV = (raw["v"] as? Number)?.toInt()
    if (rawV != null && rawV > ICON_CONTRACT_VERSION) return SubscriptionIconPreference(rawV, "auto", null, safeColor)
    val strict = validateIconPreference(raw)
    if (strict.valid) return strict.preference
    return SubscriptionIconPreference(1, "auto", null, safeColor)
}

fun parseIconStateLenient(raw: Map<String, Any?>?): SubscriptionIconState? {
    if (raw == null) return null
    val revision = (raw["revision"] as? Number)?.toInt() ?: 0
    if (revision < 0) return null
    @Suppress("UNCHECKED_CAST")
    val icon = parseIconPreferenceLenient(raw["icon"] as? Map<String, Any?>)
    return SubscriptionIconState(
        revision = revision,
        icon = icon ?: SubscriptionIconPreference(),
        updatedAt = raw["updatedAt"] as? String,
        updatedBy = raw["updatedBy"] as? String,
    )
}

fun normalizeIconMatchText(input: String): String {
    val sb = StringBuilder()
    for (rune in input.codePoints().toArray()) {
        when {
            rune == 0x3000 -> sb.append(' ')
            rune in 0xFF01..0xFF5E -> sb.appendCodePoint(rune - 0xFEE0)
            else -> sb.appendCodePoint(rune)
        }
    }
    return Normalizer.normalize(sb.toString(), Normalizer.Form.NFKC).lowercase().trim()
}

private fun isAsciiAlnum(cp: Int): Boolean = cp in '0'.code..'9'.code || cp in 'A'.code..'Z'.code || cp in 'a'.code..'z'.code

private fun tokenMatches(normalized: String, token: String): Boolean {
    if (token != "ai") return normalized.contains(token)
    var start = 0
    while (true) {
        val idx = normalized.indexOf("ai", start)
        if (idx < 0) return false
        val leftOk = idx == 0 || !isAsciiAlnum(normalized.codePointBefore(idx))
        val rightIdx = idx + 2
        val rightOk = rightIdx >= normalized.length || !isAsciiAlnum(normalized.codePointAt(rightIdx))
        if (leftOk && rightOk) return true
        start = idx + 1
    }
}

private fun resolveAuto(fields: List<String>): ResolvedSubscriptionIcon {
    for (raw in fields) {
        val normalized = normalizeIconMatchText(raw)
        if (normalized.isEmpty()) continue
        for (rule in iconRules) for (token in rule.tokens) {
            if (tokenMatches(normalized, token)) return ResolvedSubscriptionIcon("symbol", rule.id, rule.color)
        }
    }
    return ResolvedSubscriptionIcon("symbol", ICON_FALLBACK_SYMBOL, ICON_FALLBACK_COLOR)
}

fun resolveSubscriptionIcon(fields: List<String>, choice: SubscriptionIconPreference? = null): ResolvedSubscriptionIcon {
    val auto = resolveAuto(fields)
    if (choice == null || choice.v > ICON_CONTRACT_VERSION) {
        val safeColor = choice?.color?.takeIf { isValidIconColorId(it) } ?: auto.color
        return ResolvedSubscriptionIcon("symbol", auto.value, safeColor)
    }
    val color = choice.color?.takeIf { isValidIconColorId(it) } ?: auto.color
    if (choice.mode == "symbol" && isValidIconSymbolId(choice.value)) return ResolvedSubscriptionIcon("symbol", choice.value!!, color)
    if (choice.mode == "character" && choice.value != null && validateIconCharacter(choice.value) == null) {
        return ResolvedSubscriptionIcon("character", choice.value, color)
    }
    return ResolvedSubscriptionIcon("symbol", auto.value, color)
}
