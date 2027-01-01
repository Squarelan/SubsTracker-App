package dev.sqdevs.substracker.domain.logic

enum class ChannelFieldKind { SECRET, TEXT, BOOL, SELECT, MULTILINE }

data class ChannelField(
    val key: String,
    val title: String,
    val kind: ChannelFieldKind,
    val defaultValue: String = "",
    val options: List<String> = emptyList(),
    val boolDefault: Boolean = false,
)

data class ChannelDescriptor(
    val id: String,
    val name: String,
    val summary: String,
    val fields: List<ChannelField>,
)

val channelCatalog: List<ChannelDescriptor> = listOf(
    ChannelDescriptor("notifyx", "NotifyX", "NotifyX 推送服务", listOf(
        ChannelField("NOTIFYX_API_KEY", "API Key", ChannelFieldKind.SECRET),
    )),
    ChannelDescriptor("telegram", "Telegram", "Telegram Bot 推送", listOf(
        ChannelField("TG_BOT_TOKEN", "Bot Token", ChannelFieldKind.SECRET),
        ChannelField("TG_CHAT_ID", "Chat ID", ChannelFieldKind.TEXT),
        ChannelField("TG_TOPIC_ID", "Topic ID（可选）", ChannelFieldKind.TEXT),
    )),
    ChannelDescriptor("bark", "Bark", "Bark iOS 推送（Android 仍可配置）", listOf(
        ChannelField("BARK_SERVER", "服务器地址", ChannelFieldKind.TEXT, "https://api.day.app"),
        ChannelField("BARK_DEVICE_KEY", "Device Key", ChannelFieldKind.SECRET),
        ChannelField("BARK_IS_ARCHIVE", "保存到 Bark 历史记录", ChannelFieldKind.BOOL),
        ChannelField("BARK_DEEPLINK_ENABLED", "点击通知直达 SubsTracker App", ChannelFieldKind.BOOL),
    )),
    ChannelDescriptor("email", "Resend Email", "通过 Resend 发送邮件", listOf(
        ChannelField("RESEND_API_KEY", "Resend API Key", ChannelFieldKind.SECRET),
        ChannelField("EMAIL_FROM", "发件人邮箱", ChannelFieldKind.TEXT),
        ChannelField("EMAIL_FROM_NAME", "发件人名称", ChannelFieldKind.TEXT, "订阅提醒系统"),
        ChannelField("EMAIL_TO", "收件人邮箱", ChannelFieldKind.TEXT),
    )),
    ChannelDescriptor("wechatbot", "企业微信机器人", "企业微信群机器人 Webhook", listOf(
        ChannelField("WECHATBOT_WEBHOOK", "Webhook 地址", ChannelFieldKind.SECRET),
        ChannelField("WECHATBOT_MSG_TYPE", "消息类型", ChannelFieldKind.SELECT, "text", listOf("text", "markdown")),
        ChannelField("WECHATBOT_AT_MOBILES", "@手机号（可选）", ChannelFieldKind.TEXT),
        ChannelField("WECHATBOT_AT_ALL", "@所有人", ChannelFieldKind.BOOL),
    )),
    ChannelDescriptor("ntfy", "ntfy", "ntfy 推送服务", listOf(
        ChannelField("NTFY_SERVER", "服务器地址", ChannelFieldKind.TEXT, "https://ntfy.sh"),
        ChannelField("NTFY_TOPIC", "Topic", ChannelFieldKind.TEXT),
        ChannelField("NTFY_TOKEN", "访问令牌（可选）", ChannelFieldKind.SECRET),
    )),
    ChannelDescriptor("wpush", "WPush", "WPush 推送服务", listOf(
        ChannelField("WPUSH_APIKEY", "API Key", ChannelFieldKind.SECRET),
        ChannelField("WPUSH_CHANNEL", "推送渠道（可选）", ChannelFieldKind.TEXT),
        ChannelField("WPUSH_TOPIC_CODE", "Topic Code（可选）", ChannelFieldKind.TEXT),
    )),
    ChannelDescriptor("gotify", "Gotify", "Gotify 推送服务", listOf(
        ChannelField("GOTIFY_SERVER_URL", "服务器地址", ChannelFieldKind.TEXT),
        ChannelField("GOTIFY_APP_TOKEN", "Application Token", ChannelFieldKind.SECRET),
    )),
    ChannelDescriptor("serverchan", "Server酱", "Server酱推送", listOf(
        ChannelField("SERVERCHAN_SENDKEY", "SendKey", ChannelFieldKind.SECRET),
    )),
    ChannelDescriptor("pushplus", "PushPlus", "PushPlus 推送", listOf(
        ChannelField("PUSHPLUS_TOKEN", "Token", ChannelFieldKind.SECRET),
        ChannelField("PUSHPLUS_TOPIC", "群组编码（可选）", ChannelFieldKind.TEXT),
        ChannelField("PUSHPLUS_CHANNEL", "渠道（可选）", ChannelFieldKind.TEXT),
    )),
    ChannelDescriptor("webhook", "Webhook", "自定义 Webhook", listOf(
        ChannelField("WEBHOOK_URL", "目标 URL", ChannelFieldKind.SECRET),
        ChannelField("WEBHOOK_METHOD", "请求方法", ChannelFieldKind.SELECT, "POST", listOf("POST", "GET", "PUT")),
        ChannelField("WEBHOOK_HEADERS", "请求头 JSON（可选）", ChannelFieldKind.SECRET),
        ChannelField("WEBHOOK_TEMPLATE", "消息模板 JSON（可选）", ChannelFieldKind.MULTILINE),
    )),
)

fun channelById(id: String): ChannelDescriptor? = channelCatalog.firstOrNull { it.id == id }

/** 32 fields across 11 channels; exported for CI plan checks. */
fun channelFieldCount(): Int = channelCatalog.sumOf { it.fields.size }

fun buildChannelSavePayload(
    descriptor: ChannelDescriptor,
    textValues: Map<String, String>,
    boolValues: Map<String, Boolean>,
    selectValues: Map<String, String>,
    clearedSecrets: Set<String>,
): Map<String, Any?> {
    val payload = LinkedHashMap<String, Any?>()
    val cleared = mutableListOf<String>()
    for (f in descriptor.fields) {
        when (f.kind) {
            ChannelFieldKind.BOOL -> payload[f.key] = boolValues[f.key] ?: f.boolDefault
            ChannelFieldKind.SELECT -> payload[f.key] = selectValues[f.key] ?: f.defaultValue
            ChannelFieldKind.SECRET -> {
                val text = textValues[f.key]?.trim().orEmpty()
                if (text.isNotEmpty()) payload[f.key] = text else if (clearedSecrets.contains(f.key)) cleared.add(f.key)
            }
            ChannelFieldKind.TEXT, ChannelFieldKind.MULTILINE -> payload[f.key] = textValues[f.key]?.trim().orEmpty()
        }
    }
    if (cleared.isNotEmpty()) payload["CLEAR_SECRET_FIELDS"] = cleared
    return payload
}

/** Draft test overrides: never includes CLEAR_SECRET_FIELDS and is never persisted. */
fun buildChannelTestOverrides(
    descriptor: ChannelDescriptor,
    textValues: Map<String, String>,
    boolValues: Map<String, Boolean>,
    selectValues: Map<String, String>,
): Map<String, Any?> {
    val payload = LinkedHashMap<String, Any?>()
    for (f in descriptor.fields) {
        when (f.kind) {
            ChannelFieldKind.BOOL -> payload[f.key] = boolValues[f.key] ?: f.boolDefault
            ChannelFieldKind.SELECT -> payload[f.key] = selectValues[f.key] ?: f.defaultValue
            ChannelFieldKind.SECRET -> textValues[f.key]?.trim()?.takeIf { it.isNotEmpty() }?.let { payload[f.key] = it }
            ChannelFieldKind.TEXT, ChannelFieldKind.MULTILINE -> payload[f.key] = textValues[f.key]?.trim().orEmpty()
        }
    }
    return payload
}
