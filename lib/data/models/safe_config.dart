import 'reminder_rule.dart';

/// 脱敏系统配置（保留原始 raw map 供设置页完整读写全部 11 种渠道）。
class SafeConfig {
  const SafeConfig(this.raw);

  final Map<String, dynamic> raw;

  String get adminUsername => raw['ADMIN_USERNAME'] as String? ?? 'admin';
  String get timezone => raw['TIMEZONE'] as String? ?? 'Asia/Shanghai';
  String get themeMode => raw['THEME_MODE'] as String? ?? 'system';
  bool get showLunar => raw['SHOW_LUNAR'] == true;
  bool get notifyEveryAllowedHour => raw['NOTIFY_EVERY_ALLOWED_HOUR'] == true;
  bool get mcpEnabled => raw['MCP_ENABLED'] != false;
  bool get mcpEnvTokenConfigured => raw['MCP_ENV_TOKEN_CONFIGURED'] == true;
  bool get barkDeeplinkEnabled =>
      raw['BARK_DEEPLINK_ENABLED'] == true ||
      raw['BARK_DEEPLINK_ENABLED'] == 'true';
  bool get debugLogs => raw['DEBUG_LOGS'] == true;
  bool get isDefaultPassword => raw['IS_DEFAULT_PASSWORD'] == true;
  int get paymentHistoryLimit =>
      (raw['PAYMENT_HISTORY_LIMIT'] as num?)?.toInt() ?? 100;

  List<String> get notificationHours {
    final list = raw['NOTIFICATION_HOURS'];
    if (list is! List) return const [];
    return list.map((e) => e.toString()).toList();
  }

  List<String> get enabledNotifiers {
    final list = raw['ENABLED_NOTIFIERS'];
    if (list is! List) return const [];
    return list.map((e) => e.toString()).toList();
  }

  List<ReminderRuleTemplate> get reminderRuleTemplates {
    final list = raw['REMINDER_RULE_TEMPLATES'];
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map(
          (e) => ReminderRuleTemplate.fromJson(Map<String, dynamic>.from(e)),
        )
        .toList();
  }

  bool isSecretConfigured(String fieldKey) =>
      raw['${fieldKey}_CONFIGURED'] == true;

  factory SafeConfig.fromJson(Map<String, dynamic> json) =>
      SafeConfig(Map<String, dynamic>.from(json));

  Map<String, dynamic> toJson() => Map<String, dynamic>.from(raw);
}
