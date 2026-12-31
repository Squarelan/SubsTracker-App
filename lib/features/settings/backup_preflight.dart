import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/domain/schedule_preview.dart';

/// 绑定到 `(serverId, serverName, fileName)` 的备份文件预检结果。
class BackupPreflightResult {
  const BackupPreflightResult._({
    required this.ok,
    required this.serverId,
    required this.serverName,
    required this.fileName,
    required this.byteLength,
    this.parsedBackup,
    this.subscriptionCount = 0,
    this.ruleCount = 0,
    this.categoryCount = 0,
    this.iconCount = 0,
    this.hasConfig = false,
    this.hasSecrets = false,
    this.error,
  });

  const BackupPreflightResult.valid({
    required String serverId,
    required String serverName,
    required String fileName,
    required int byteLength,
    required Map<String, dynamic> parsedBackup,
    required int subscriptionCount,
    required int ruleCount,
    required int categoryCount,
    int iconCount = 0,
    required bool hasConfig,
    required bool hasSecrets,
  }) : this._(
          ok: true,
          serverId: serverId,
          serverName: serverName,
          fileName: fileName,
          byteLength: byteLength,
          parsedBackup: parsedBackup,
          subscriptionCount: subscriptionCount,
          ruleCount: ruleCount,
          categoryCount: categoryCount,
          iconCount: iconCount,
          hasConfig: hasConfig,
          hasSecrets: hasSecrets,
        );

  const BackupPreflightResult.invalid({
    required String serverId,
    required String serverName,
    required String fileName,
    required int byteLength,
    required String error,
  }) : this._(
          ok: false,
          serverId: serverId,
          serverName: serverName,
          fileName: fileName,
          byteLength: byteLength,
          error: error,
        );

  final bool ok;
  final String serverId;
  final String serverName;
  final String fileName;
  final int byteLength;
  final Map<String, dynamic>? parsedBackup;
  final int subscriptionCount;
  final int ruleCount;
  final int categoryCount;
  final int iconCount;
  final bool hasConfig;
  final bool hasSecrets;
  final String? error;

  /// 确保预检结果仍归属当前活动实例；切服后旧预检自动作废。
  bool isValidFor(String? currentServerId) =>
      ok &&
      parsedBackup != null &&
      currentServerId != null &&
      currentServerId == serverId;
}

/// 在解码 JSON 前先校验原始字节长度不超过 5MB。
BackupPreflightResult preflightBackupBytes({
  required Uint8List bytes,
  required String fileName,
  required String serverId,
  required String serverName,
}) {
  if (bytes.length > maxBackupImportBytes) {
    return BackupPreflightResult.invalid(
      serverId: serverId,
      serverName: serverName,
      fileName: fileName,
      byteLength: bytes.length,
      error: '备份文件超过 5MB 上限（当前 ${(bytes.length / (1024 * 1024)).toStringAsFixed(2)} MB）',
    );
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    return BackupPreflightResult.invalid(
      serverId: serverId,
      serverName: serverName,
      fileName: fileName,
      byteLength: bytes.length,
      error: '文件编码不是有效的 UTF-8 文本',
    );
  }
  final validated = validateBackupJson(text);
  if (!validated.ok || validated.backup == null) {
    return BackupPreflightResult.invalid(
      serverId: serverId,
      serverName: serverName,
      fileName: fileName,
      byteLength: bytes.length,
      error: validated.error ?? '备份校验失败',
    );
  }
  final rawConfig = validated.backup!['config'];
  final hasSecrets = rawConfig is Map &&
      (rawConfig['secretsIncluded'] == true ||
          validated.backup!['includeSecrets'] == true);
  final rawIcons = validated.backup!['subscriptionIconsV1'];
  final iconCount = rawIcons is Map
      ? rawIcons.length
      : (rawIcons is List ? rawIcons.length : 0);
  return BackupPreflightResult.valid(
    serverId: serverId,
    serverName: serverName,
    fileName: fileName,
    byteLength: bytes.length,
    parsedBackup: validated.backup!,
    subscriptionCount: validated.subscriptionCount,
    ruleCount: validated.ruleCount,
    categoryCount: validated.categoryCount,
    iconCount: iconCount,
    hasConfig: validated.hasConfig,
    hasSecrets: hasSecrets,
  );
}

/// 读取本地文件并执行 5MB 字节前置校验（避免先读大文件导致 OOM）。
Future<BackupPreflightResult> preflightBackupFile({
  required File file,
  required String fileName,
  required String serverId,
  required String serverName,
}) async {
  final statLength = await file.length();
  if (statLength > maxBackupImportBytes) {
    return BackupPreflightResult.invalid(
      serverId: serverId,
      serverName: serverName,
      fileName: fileName,
      byteLength: statLength,
      error: '备份文件超过 5MB 上限',
    );
  }
  final raf = await file.open();
  try {
    final chunk = await raf.read(maxBackupImportBytes + 1);
    return preflightBackupBytes(
      bytes: chunk,
      fileName: fileName,
      serverId: serverId,
      serverName: serverName,
    );
  } finally {
    await raf.close();
  }
}
