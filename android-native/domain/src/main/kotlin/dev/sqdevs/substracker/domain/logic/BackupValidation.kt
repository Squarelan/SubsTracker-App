package dev.sqdevs.substracker.domain.logic

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

const val MAX_BACKUP_IMPORT_BYTES = 5 * 1024 * 1024
const val MAX_BACKUP_IMPORT_SUBSCRIPTIONS = 5000

data class BackupValidationResult(
    val ok: Boolean, val backup: JsonObject? = null, val subscriptionCount: Int = 0,
    val ruleCount: Int = 0, val categoryCount: Int = 0, val hasConfig: Boolean = false, val error: String? = null,
)

fun validateBackupJson(rawText: String): BackupValidationResult {
    if (rawText.toByteArray(Charsets.UTF_8).size > MAX_BACKUP_IMPORT_BYTES) {
        return BackupValidationResult(false, error = "备份文件超过 5MB 上限")
    }
    val decoded = runCatching { Json.parseToJsonElement(rawText) }.getOrNull()
        ?: return BackupValidationResult(false, error = "文件不是合法 JSON")
    val map = decoded as? JsonObject ?: return BackupValidationResult(false, error = "备份内容必须是 JSON 对象")
    (map["format"] as? JsonPrimitive)?.contentOrNull?.let { format ->
        if (format != "substracker-backup") return BackupValidationResult(false, error = "不支持的备份格式: $format")
    }
    val subs = map["subscriptions"] as? JsonArray
        ?: return BackupValidationResult(false, error = "备份缺少 subscriptions 数组")
    if (subs.size > MAX_BACKUP_IMPORT_SUBSCRIPTIONS) return BackupValidationResult(false, error = "订阅数量超过 5000 条上限")
    var rules = 0
    (map["reminderRules"] as? JsonObject)?.values?.forEach { if (it is JsonArray) rules += it.size }
    val categories = (map["categories"] as? JsonArray)?.size ?: 0
    return BackupValidationResult(true, map, subs.size, rules, categories, map["config"] is JsonObject)
}

fun buildSecureTokenHex(bytes: Int = 32): String {
    val data = ByteArray(bytes)
    java.security.SecureRandom().nextBytes(data)
    return data.joinToString("") { "%02x".format(it) }
}
