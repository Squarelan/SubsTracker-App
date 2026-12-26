enum ChannelFieldKind { text, secret, boolSwitch, select, multiline }

class ChannelFieldDescriptor {
  const ChannelFieldDescriptor({
    required this.key,
    required this.label,
    required this.kind,
    this.hint = '',
    this.defaultValue = '',
    this.options = const [],
    this.boolDefault = false,
  });

  final String key;
  final String label;
  final ChannelFieldKind kind;
  final String hint;
  final String defaultValue;
  final List<String> options;
  final bool boolDefault;

  bool get isSecret => kind == ChannelFieldKind.secret;
}

class ChannelDescriptor {
  const ChannelDescriptor({
    required this.id,
    required this.label,
    required this.description,
    required this.fields,
  });

  final String id;
  final String label;
  final String description;
  final List<ChannelFieldDescriptor> fields;

  List<String> get secretKeys =>
      fields.where((f) => f.isSecret).map((f) => f.key).toList();
}

/// 主仓 src/api/handlers/config.js 中全部 14 个脱敏密钥字段（严格一致）。
const List<String> allBackendSecretFields = [
  'TG_BOT_TOKEN',
  'NOTIFYX_API_KEY',
  'WEBHOOK_URL',
  'WEBHOOK_HEADERS',
  'WECHATBOT_WEBHOOK',
  'RESEND_API_KEY',
  'BARK_DEVICE_KEY',
  'THIRD_PARTY_API_TOKEN',
  'MCP_API_TOKEN',
  'GOTIFY_APP_TOKEN',
  'SERVERCHAN_SENDKEY',
  'PUSHPLUS_TOKEN',
  'NTFY_TOKEN',
  'WPUSH_APIKEY',
];

/// 主仓支持的全部 11 种通知渠道声明式配置表。
const List<ChannelDescriptor> notificationChannelDescriptors = [
  ChannelDescriptor(
    id: 'notifyx',
    label: 'NotifyX',
    description: '默认推荐通知渠道',
    fields: [
      ChannelFieldDescriptor(
        key: 'NOTIFYX_API_KEY',
        label: 'API Key',
        kind: ChannelFieldKind.secret,
        hint: '在 NotifyX 控制台获取',
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'telegram',
    label: 'Telegram',
    description: '支持 MarkdownV2 与 Forum Topic',
    fields: [
      ChannelFieldDescriptor(
        key: 'TG_BOT_TOKEN',
        label: 'Bot Token',
        kind: ChannelFieldKind.secret,
        hint: '从 @BotFather 获取',
      ),
      ChannelFieldDescriptor(
        key: 'TG_CHAT_ID',
        label: 'Chat ID',
        kind: ChannelFieldKind.text,
        hint: '用户 / 群组 ID',
      ),
      ChannelFieldDescriptor(
        key: 'TG_TOPIC_ID',
        label: 'Topic ID（可选）',
        kind: ChannelFieldKind.text,
        hint: 'Forum 群话题 ID',
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'bark',
    label: 'Bark（iOS）',
    description: 'iOS APNs 直达通道，可选唤起 App',
    fields: [
      ChannelFieldDescriptor(
        key: 'BARK_SERVER',
        label: '服务器地址',
        kind: ChannelFieldKind.text,
        hint: 'https://api.day.app',
        defaultValue: 'https://api.day.app',
      ),
      ChannelFieldDescriptor(
        key: 'BARK_DEVICE_KEY',
        label: 'Device Key',
        kind: ChannelFieldKind.secret,
        hint: '在 Bark App 复制（自定义完整 URL 时可留空）',
      ),
      ChannelFieldDescriptor(
        key: 'BARK_IS_ARCHIVE',
        label: '保存到 Bark 历史记录',
        kind: ChannelFieldKind.boolSwitch,
      ),
      ChannelFieldDescriptor(
        key: 'BARK_DEEPLINK_ENABLED',
        label: '点击通知直达 SubsTracker App',
        kind: ChannelFieldKind.boolSwitch,
        hint: '开启后推送附带 substracker:// Deep Link',
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'email',
    label: '邮件（Resend）',
    description: '自适应白天/黑夜模式卡片',
    fields: [
      ChannelFieldDescriptor(
        key: 'RESEND_API_KEY',
        label: 'Resend API Key',
        kind: ChannelFieldKind.secret,
        hint: 're_xxxxxxxx',
      ),
      ChannelFieldDescriptor(
        key: 'EMAIL_FROM',
        label: '发件人邮箱',
        kind: ChannelFieldKind.text,
        hint: 'noreply@example.com',
      ),
      ChannelFieldDescriptor(
        key: 'EMAIL_FROM_NAME',
        label: '发件人名称',
        kind: ChannelFieldKind.text,
        hint: '订阅提醒系统',
        defaultValue: '订阅提醒系统',
      ),
      ChannelFieldDescriptor(
        key: 'EMAIL_TO',
        label: '收件人邮箱',
        kind: ChannelFieldKind.text,
        hint: 'me@example.com',
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'wechatbot',
    label: '企业微信机器人',
    description: '群聊机器人推送',
    fields: [
      ChannelFieldDescriptor(
        key: 'WECHATBOT_WEBHOOK',
        label: 'Webhook 地址',
        kind: ChannelFieldKind.secret,
        hint: 'https://qyapi.weixin.qq.com/cgi-bin/webhook/send?key=...',
      ),
      ChannelFieldDescriptor(
        key: 'WECHATBOT_MSG_TYPE',
        label: '消息类型',
        kind: ChannelFieldKind.select,
        defaultValue: 'text',
        options: ['text', 'markdown'],
      ),
      ChannelFieldDescriptor(
        key: 'WECHATBOT_AT_MOBILES',
        label: '@手机号（可选）',
        kind: ChannelFieldKind.text,
        hint: '多个用逗号分隔',
      ),
      ChannelFieldDescriptor(
        key: 'WECHATBOT_AT_ALL',
        label: '@所有人',
        kind: ChannelFieldKind.boolSwitch,
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'ntfy',
    label: 'ntfy',
    description: '开源轻量推送服务',
    fields: [
      ChannelFieldDescriptor(
        key: 'NTFY_SERVER',
        label: '服务器地址',
        kind: ChannelFieldKind.text,
        hint: 'https://ntfy.sh',
        defaultValue: 'https://ntfy.sh',
      ),
      ChannelFieldDescriptor(
        key: 'NTFY_TOPIC',
        label: 'Topic',
        kind: ChannelFieldKind.text,
        hint: '主题名称',
      ),
      ChannelFieldDescriptor(
        key: 'NTFY_TOKEN',
        label: '访问令牌（可选）',
        kind: ChannelFieldKind.secret,
        hint: 'tk_xxxxxxxx',
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'wpush',
    label: 'WPUSH',
    description: '多端聚合消息推送',
    fields: [
      ChannelFieldDescriptor(
        key: 'WPUSH_APIKEY',
        label: 'API Key',
        kind: ChannelFieldKind.secret,
      ),
      ChannelFieldDescriptor(
        key: 'WPUSH_CHANNEL',
        label: '推送渠道（可选）',
        kind: ChannelFieldKind.text,
        hint: '如 feishu / wechat',
      ),
      ChannelFieldDescriptor(
        key: 'WPUSH_TOPIC_CODE',
        label: 'Topic Code（可选）',
        kind: ChannelFieldKind.text,
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'gotify',
    label: 'Gotify',
    description: '自托管 Android 推送服务',
    fields: [
      ChannelFieldDescriptor(
        key: 'GOTIFY_SERVER_URL',
        label: '服务器地址',
        kind: ChannelFieldKind.text,
        hint: 'https://gotify.example.com',
      ),
      ChannelFieldDescriptor(
        key: 'GOTIFY_APP_TOKEN',
        label: 'Application Token',
        kind: ChannelFieldKind.secret,
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'serverchan',
    label: 'Server酱',
    description: 'Turbo / Server酱 3',
    fields: [
      ChannelFieldDescriptor(
        key: 'SERVERCHAN_SENDKEY',
        label: 'SendKey',
        kind: ChannelFieldKind.secret,
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'pushplus',
    label: 'PushPlus',
    description: '微信/多渠道推送',
    fields: [
      ChannelFieldDescriptor(
        key: 'PUSHPLUS_TOKEN',
        label: 'Token',
        kind: ChannelFieldKind.secret,
      ),
      ChannelFieldDescriptor(
        key: 'PUSHPLUS_TOPIC',
        label: '群组编码（可选）',
        kind: ChannelFieldKind.text,
      ),
      ChannelFieldDescriptor(
        key: 'PUSHPLUS_CHANNEL',
        label: '渠道（可选）',
        kind: ChannelFieldKind.text,
        hint: '如 wechat / mail',
      ),
    ],
  ),
  ChannelDescriptor(
    id: 'webhook',
    label: '自定义 Webhook',
    description: '任意 HTTP 接口与消息模板',
    fields: [
      ChannelFieldDescriptor(
        key: 'WEBHOOK_URL',
        label: '目标 URL',
        kind: ChannelFieldKind.secret,
        hint: 'https://example.com/webhook',
      ),
      ChannelFieldDescriptor(
        key: 'WEBHOOK_METHOD',
        label: '请求方法',
        kind: ChannelFieldKind.select,
        defaultValue: 'POST',
        options: ['POST', 'GET', 'PUT'],
      ),
      ChannelFieldDescriptor(
        key: 'WEBHOOK_HEADERS',
        label: '请求头 JSON（可选）',
        kind: ChannelFieldKind.secret,
        hint: '{"Authorization": "Bearer ..."}',
      ),
      ChannelFieldDescriptor(
        key: 'WEBHOOK_TEMPLATE',
        label: '消息模板 JSON（可选）',
        kind: ChannelFieldKind.multiline,
        hint: '{"title": "{{title}}", "content": "{{content}}"}',
      ),
    ],
  ),
];

ChannelDescriptor? findChannelDescriptor(String id) {
  for (final d in notificationChannelDescriptors) {
    if (d.id == id) return d;
  }
  return null;
}
