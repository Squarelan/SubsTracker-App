import 'dart:convert';

import '../../core/network/api_client.dart';
import '../models/reminder_rule.dart';
import '../models/safe_config.dart';
import '../models/server_profile.dart';

class ConfigUpdateResult {
  const ConfigUpdateResult({
    required this.success,
    this.rotatedSession,
  });

  final bool success;
  final AuthSession? rotatedSession;
}

class IconRestoreStats {
  const IconRestoreStats({
    this.applied = 0,
    this.skipped = 0,
    this.conflicts = 0,
    this.failed = 0,
  });

  final int applied;
  final int skipped;
  final int conflicts;
  final int failed;

  factory IconRestoreStats.fromJson(Map<String, dynamic> json) =>
      IconRestoreStats(
        applied: (json['applied'] as num?)?.toInt() ?? 0,
        skipped: (json['skipped'] as num?)?.toInt() ?? 0,
        conflicts: (json['conflicts'] as num?)?.toInt() ?? 0,
        failed: (json['failed'] as num?)?.toInt() ?? 0,
      );
}

class RestoreResult {
  const RestoreResult({
    required this.message,
    this.subscriptions = 0,
    this.reminderRules = 0,
    this.categories = 0,
    this.configRestored = false,
    this.secretsApplied = false,
    this.icons,
  });

  final String message;
  final int subscriptions;
  final int reminderRules;
  final int categories;
  final bool configRestored;
  final bool secretsApplied;
  final IconRestoreStats? icons;

  factory RestoreResult.fromJson(Map<String, dynamic> json) {
    final stats = json['stats'] is Map
        ? Map<String, dynamic>.from(json['stats'] as Map)
        : const <String, dynamic>{};
    final rawIcons = stats['icons'];
    final icons = rawIcons is Map
        ? IconRestoreStats.fromJson(Map<String, dynamic>.from(rawIcons))
        : null;
    return RestoreResult(
      message: json['message'] as String? ?? '恢复完成',
      subscriptions: (stats['subscriptions'] as num?)?.toInt() ?? 0,
      reminderRules: (stats['reminderRules'] as num?)?.toInt() ?? 0,
      categories: (stats['categories'] as num?)?.toInt() ?? 0,
      configRestored: stats['configRestored'] == true,
      secretsApplied: stats['secretsApplied'] == true,
      icons: icons,
    );
  }
}

class ConfigRepository {
  ConfigRepository(this.client);

  final ApiClient client;

  Future<SafeConfig> fetchConfig() async {
    final raw = await client.get('/api/config');
    if (raw is! Map) {
      throw const ApiException(message: '配置数据格式异常');
    }
    return SafeConfig.fromJson(Map<String, dynamic>.from(raw));
  }

  /// 更新配置；若后端因改密/改用户名轮换了 JWT 并回传新 `token`，自动原子写入 TokenStore。
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    final raw = await client.post('/api/config', data: payload);
    if (raw is! Map) {
      throw const ApiException(message: '保存配置响应格式异常');
    }
    final map = Map<String, dynamic>.from(raw);
    if (map['success'] == false) {
      throw ApiException(message: map['message'] as String? ?? '保存配置失败');
    }
    AuthSession? rotated;
    final newToken = map['token'];
    if (newToken is String && newToken.isNotEmpty) {
      rotated = AuthSession.fromJson(map);
      await client.commitRotatedSession(rotated);
    }
    return ConfigUpdateResult(success: true, rotatedSession: rotated);
  }

  Future<void> saveReminderRuleTemplates(
    List<ReminderRuleTemplate> templates,
  ) async {
    await updateConfig({
      'REMINDER_RULE_TEMPLATES': templates.map((t) => t.toJson()).toList(),
    });
  }

  Future<String> testChannel(
    String type, [
    Map<String, dynamic>? overrides,
  ]) async {
    final raw = await client.post(
      '/api/test-notification',
      data: {
        'type': type,
        ...?overrides,
      },
    );
    if (raw is Map) {
      if (raw['success'] == false) {
        throw ApiException(message: raw['message'] as String? ?? '测试发送失败');
      }
      return raw['message'] as String? ?? '测试通知发送成功';
    }
    return '测试通知发送成功';
  }

  Future<String> exportBackup({bool includeSecrets = false}) async {
    final raw = await client.get(
      '/api/backup',
      queryParameters: {'includeSecrets': includeSecrets ? '1' : '0'},
    );
    if (raw is String) return raw;
    return const JsonEncoder.withIndent('  ').convert(raw);
  }

  Future<RestoreResult> importBackup({
    required Map<String, dynamic> backup,
    required String mode, // 'merge' | 'replace'
    bool includeSecrets = false,
  }) async {
    final raw = await client.post(
      '/api/restore',
      data: {
        'backup': backup,
        'mode': mode,
        'includeSecrets': includeSecrets,
      },
    );
    if (raw is! Map) {
      throw const ApiException(message: '恢复备份响应格式异常');
    }
    final map = Map<String, dynamic>.from(raw);
    if (map['success'] == false) {
      throw ApiException(message: map['message'] as String? ?? '恢复失败');
    }
    return RestoreResult.fromJson(map);
  }
}
