import 'dart:convert';
import 'dart:math';

import 'date_utils.dart';

/// 生成高熵安全随机十六进制令牌（适用于 MCP_API_TOKEN / THIRD_PARTY_API_TOKEN）。
String generateSecureToken({int byteLength = 32}) {
  final rng = Random.secure();
  final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// 按后端 `NOTIFICATION_HOURS` 语义预览下一次定时检查发送时间。
///
/// 支持：
/// - `HH:MM`（分钟级精确时间点）
/// - `HH`（兼容旧版整点小时）
/// - 空列表或 `*`（每个整点 `:00` 检查）
String computeNextSchedulePreview(
  List<String> notificationHours,
  String timezone,
  DateTime nowUtc,
) {
  final localNow = dateInTimezone(nowUtc, timezone);
  final nowMinutes = localNow.hour * 60 + localNow.minute;

  final normalized = <int>{};
  var allowEveryHour = notificationHours.isEmpty;

  for (final raw in notificationHours) {
    final item = raw.trim().replaceAll('：', ':');
    if (item.isEmpty) continue;
    if (item == '*' || item.toUpperCase() == 'ALL') {
      allowEveryHour = true;
      break;
    }
    final hmMatch = RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(item);
    if (hmMatch != null) {
      final h = int.parse(hmMatch.group(1)!).clamp(0, 23);
      final m = int.parse(hmMatch.group(2)!).clamp(0, 59);
      normalized.add(h * 60 + m);
      continue;
    }
    if (RegExp(r'^\d{1,2}$').hasMatch(item)) {
      final h = int.parse(item).clamp(0, 23);
      normalized.add(h * 60);
    }
  }

  String fmtMinutes(int total) {
    final h = (total ~/ 60).toString().padLeft(2, '0');
    final m = (total % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  if (allowEveryHour || normalized.isEmpty) {
    final nextHour = localNow.hour + 1;
    if (nextHour < 24) {
      return '今天 ${nextHour.toString().padLeft(2, '0')}:00（每整点）';
    }
    return '明天 00:00（每整点）';
  }

  final sorted = normalized.toList()..sort();
  for (final candidate in sorted) {
    if (candidate > nowMinutes) {
      return '今天 ${fmtMinutes(candidate)}';
    }
  }
  return '明天 ${fmtMinutes(sorted.first)}';
}

const int maxBackupImportBytes = 5 * 1024 * 1024; // 5MB
const int maxBackupImportSubscriptions = 5000;

class BackupValidationResult {
  const BackupValidationResult._({
    required this.ok,
    this.backup,
    this.subscriptionCount = 0,
    this.ruleCount = 0,
    this.categoryCount = 0,
    this.hasConfig = false,
    this.error,
  });

  const BackupValidationResult.valid({
    required Map<String, dynamic> backup,
    required int subscriptionCount,
    required int ruleCount,
    required int categoryCount,
    required bool hasConfig,
  }) : this._(
          ok: true,
          backup: backup,
          subscriptionCount: subscriptionCount,
          ruleCount: ruleCount,
          categoryCount: categoryCount,
          hasConfig: hasConfig,
        );

  const BackupValidationResult.invalid(String error)
      : this._(ok: false, error: error);

  final bool ok;
  final Map<String, dynamic>? backup;
  final int subscriptionCount;
  final int ruleCount;
  final int categoryCount;
  final bool hasConfig;
  final String? error;
}

/// 严格校验导入的 JSON 备份文件（与主仓 src/api/handlers/backup.js 一致）。
BackupValidationResult validateBackupJson(String rawText) {
  final byteLen = utf8.encode(rawText).length;
  if (byteLen > maxBackupImportBytes) {
    return const BackupValidationResult.invalid('备份文件超过 5MB 上限');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(rawText);
  } catch (_) {
    return const BackupValidationResult.invalid('文件不是合法 JSON');
  }
  if (decoded is! Map) {
    return const BackupValidationResult.invalid('备份内容必须是 JSON 对象');
  }
  final map = Map<String, dynamic>.from(decoded);
  final format = map['format'];
  if (format != null && format != 'substracker-backup') {
    return BackupValidationResult.invalid('不支持的备份格式: $format');
  }
  final subs = map['subscriptions'];
  if (subs is! List) {
    return const BackupValidationResult.invalid('备份缺少 subscriptions 数组');
  }
  if (subs.length > maxBackupImportSubscriptions) {
    return const BackupValidationResult.invalid('订阅数量超过 5000 条上限');
  }
  var ruleCount = 0;
  final rawRules = map['reminderRules'];
  if (rawRules is Map) {
    for (final v in rawRules.values) {
      if (v is List) ruleCount += v.length;
    }
  }
  final categories = map['categories'];
  final categoryCount = categories is List ? categories.length : 0;

  return BackupValidationResult.valid(
    backup: map,
    subscriptionCount: subs.length,
    ruleCount: ruleCount,
    categoryCount: categoryCount,
    hasConfig: map['config'] is Map,
  );
}
