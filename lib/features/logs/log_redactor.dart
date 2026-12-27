import '../../data/models/log_entries.dart';

final _sensitiveKeyPattern = RegExp(
  r'(authorization|auth|token|apikey|api_key|api-key|secret|sendkey|password|passwd|cookie|set-cookie|webhook|device_key|devicekey|headers|credential)',
  caseSensitive: false,
);

final _bearerPattern = RegExp(
  r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
  caseSensitive: false,
);

final _sensitiveQueryPattern = RegExp(
  r'([?&](?:token|access_token|key|apikey|api_key|secret|sendkey|auth|password|sig)=)([^&\s]+)',
  caseSensitive: false,
);

/// 对任意文本中的 Bearer 令牌与 URL 查询参数密钥进行脱敏。
String redactSensitiveString(String input) {
  var out = input.replaceAll(_bearerPattern, 'Bearer [REDACTED]');
  out = out.replaceAllMapped(
    _sensitiveQueryPattern,
    (m) => '${m.group(1)}[REDACTED]',
  );
  return out;
}

/// 递归脱敏 Map / List / String 中的敏感键与凭据值，用于日志详情展示与剪贴板复制。
Object? redactSensitiveValue(Object? value) {
  if (value == null) return null;
  if (value is String) return redactSensitiveString(value);
  if (value is num || value is bool) return value;
  if (value is List) {
    return value.map(redactSensitiveValue).toList();
  }
  if (value is Map) {
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      final k = entry.key.toString();
      if (_sensitiveKeyPattern.hasMatch(k)) {
        result[k] = '[REDACTED]';
      } else {
        result[k] = redactSensitiveValue(entry.value);
      }
    }
    return result;
  }
  return '[REDACTED_OBJECT]';
}

/// 通知日志白名单安全摘要（界面与复制共用同一份结果，不输出未知原始字段）。
List<(String, String)> buildSafeNotifySummary({
  required NotifyLogEntry entry,
  required String formattedTime,
  required String channelLabel,
  required String subscriptionName,
}) {
  return [
    ('时间', formattedTime),
    ('状态', entry.isSuccess ? '成功' : '失败'),
    ('渠道', channelLabel),
    ('订阅', subscriptionName),
    if (entry.ruleId != null && entry.ruleId!.isNotEmpty)
      ('规则 ID', redactSensitiveString(entry.ruleId!)),
    if (entry.title != null && entry.title!.isNotEmpty)
      ('标题', redactSensitiveString(entry.title!)),
    ('内容', entry.content?.isNotEmpty == true ? redactSensitiveString(entry.content!) : '未记录'),
    if (entry.error != null && entry.error!.isNotEmpty)
      ('错误', redactSensitiveString(entry.error!)),
  ];
}

/// 调度日志白名单安全摘要（界面与复制共用）。
List<(String, String)> buildSafeSchedulerSummary({
  required SchedulerLogEntry entry,
  required String formattedStart,
  required String formattedFinish,
}) {
  return [
    ('开始时间', formattedStart),
    ('结束时间', formattedFinish),
    ('状态', entry.status),
    ('时区', entry.timezone),
    ('当前时段', entry.currentHour.isNotEmpty ? entry.currentHour : '未记录'),
    (
      '允许时段',
      entry.configuredHours.isEmpty ? '每整点' : entry.configuredHours.join(', '),
    ),
    ('窗口命中', entry.inWindow ? '是' : '否'),
    (
      '统计',
      '检查 ${entry.checkedCount} · 命中 ${entry.matchedCount} · 去重 ${entry.dedupedCount} · 发送 ${entry.sentCount} · 自动续订 ${entry.autoRenewedCount}',
    ),
    if (entry.attempted != null)
      (
        '发送回执',
        '尝试 ${entry.attempted} · 成功 ${entry.successCount ?? 0} · 失败 ${entry.failedCount ?? 0}',
      ),
    if (entry.reason != null && entry.reason!.isNotEmpty)
      ('原因', redactSensitiveString(entry.reason!)),
  ];
}

/// 生成可安全复制的纯文本摘要。
String formatSafeSummaryText(String title, List<(String, String)> rows) {
  final buf = StringBuffer()..writeln(redactSensitiveString(title));
  for (final (k, v) in rows) {
    buf.writeln('$k: $v');
  }
  return buf.toString().trimRight();
}
