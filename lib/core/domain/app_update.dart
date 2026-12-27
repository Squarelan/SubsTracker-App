import 'package:flutter/foundation.dart';

/// 支持 SemVer（`v1.0.0`、`1.2.3-rc.1`、`1.0.0+1`）的版本解析与比较。
class AppVersion implements Comparable<AppVersion> {
  const AppVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.preRelease = '',
  });

  final int major;
  final int minor;
  final int patch;
  final String preRelease;

  bool get isPreRelease => preRelease.isNotEmpty;

  static AppVersion parse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final withoutBuild = cleaned.split('+').first;
    final dashIdx = withoutBuild.indexOf('-');
    final corePart =
        dashIdx >= 0 ? withoutBuild.substring(0, dashIdx) : withoutBuild;
    final prePart = dashIdx >= 0 ? withoutBuild.substring(dashIdx + 1) : '';
    final segments = corePart.split('.');
    int partAt(int i) =>
        i < segments.length ? (int.tryParse(segments[i].trim()) ?? 0) : 0;
    return AppVersion(
      major: partAt(0),
      minor: partAt(1),
      patch: partAt(2),
      preRelease: prePart.trim(),
    );
  }

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);

    if (!isPreRelease && !other.isPreRelease) return 0;
    if (!isPreRelease && other.isPreRelease) return 1;
    if (isPreRelease && !other.isPreRelease) return -1;

    final aParts = preRelease.split('.');
    final bParts = other.preRelease.split('.');
    final maxLen = aParts.length > bParts.length ? aParts.length : bParts.length;
    for (var i = 0; i < maxLen; i++) {
      if (i >= aParts.length) return -1;
      if (i >= bParts.length) return 1;
      final aNum = int.tryParse(aParts[i]);
      final bNum = int.tryParse(bParts[i]);
      if (aNum != null && bNum != null) {
        if (aNum != bNum) return aNum.compareTo(bNum);
      } else {
        final cmp = aParts[i].compareTo(bParts[i]);
        if (cmp != 0) return cmp;
      }
    }
    return 0;
  }

  @override
  String toString() =>
      isPreRelease ? '$major.$minor.$patch-$preRelease' : '$major.$minor.$patch';

  @override
  bool operator ==(Object other) =>
      other is AppVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, preRelease);
}

class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;

  String get formattedSize {
    if (sizeBytes <= 0) return '';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) => ReleaseAsset(
        name: json['name'] as String? ?? '',
        downloadUrl: json['browser_download_url'] as String? ?? '',
        sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      );
}

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.hasUpdate,
    required this.releaseTitle,
    required this.releaseNotes,
    required this.releaseUrl,
    this.publishedAt,
    this.assets = const [],
  });

  final String currentVersion;
  final String latestVersion;
  final bool hasUpdate;
  final String releaseTitle;
  final String releaseNotes;
  final String releaseUrl;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;

  /// 解析 `SHA256SUMS.txt` 中指定文件名的 64 位 SHA-256 哈希。
  static String? parseSha256ForAsset(
    String sha256SumsContent,
    String assetName,
  ) {
    final target = assetName.trim().toLowerCase();
    for (final rawLine in sha256SumsContent.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
      if (match == null) continue;
      final hash = match.group(1)!.toLowerCase();
      final name = match.group(2)!.trim().toLowerCase();
      if (name == target || name.endsWith('/$target')) {
        return hash;
      }
    }
    return null;
  }

  /// 查找 Release 中的 `SHA256SUMS.txt` 校验文件。
  ReleaseAsset? get checksumAsset {
    for (final a in assets) {
      if (a.name.toLowerCase() == 'sha256sums.txt') return a;
    }
    return null;
  }

  /// 根据当前平台及设备支持 ABI 挑选最合适的安装包：
  /// - Android 传入 `supportedAbis` 且为空（未知）或不含 `arm64-v8a` 时，优先推荐 `universal.apk`；
  /// - 不传 `supportedAbis` 时保留既有偏好（兼容历史调用）。
  ReleaseAsset? recommendedAsset(
    TargetPlatform platform, {
    List<String>? supportedAbis,
  }) {
    if (assets.isEmpty) return null;
    if (platform == TargetPlatform.android) {
      final canUseArm64 = supportedAbis == null ||
          supportedAbis.any((a) => a.toLowerCase() == 'arm64-v8a');
      if (canUseArm64) {
        for (final a in assets) {
          if (a.name.toLowerCase().contains('arm64-v8a.apk')) return a;
        }
      }
      for (final a in assets) {
        if (a.name.toLowerCase().contains('universal.apk')) return a;
      }
      if (canUseArm64) {
        for (final a in assets) {
          if (a.name.toLowerCase().endsWith('.apk')) return a;
        }
      } else {
        for (final a in assets) {
          final lower = a.name.toLowerCase();
          if (lower.endsWith('.apk') && !lower.contains('arm64')) return a;
        }
      }
      return null;
    }
    if (platform == TargetPlatform.iOS) {
      for (final a in assets) {
        if (a.name.toLowerCase().contains('unsigned.ipa')) return a;
      }
      for (final a in assets) {
        if (a.name.toLowerCase().endsWith('.ipa')) return a;
      }
      return null;
    }
    return null;
  }

  factory AppUpdateInfo.fromGithubReleaseJson({
    required Map<String, dynamic> json,
    required String currentVersion,
  }) {
    final tagName = json['tag_name'] as String? ?? '';
    final parsedCurrent = AppVersion.parse(currentVersion);
    final parsedLatest = AppVersion.parse(tagName);
    final rawAssets = json['assets'];
    final assets = rawAssets is List
        ? rawAssets
            .whereType<Map>()
            .map((e) => ReleaseAsset.fromJson(Map<String, dynamic>.from(e)))
            .where((a) => a.name.isNotEmpty && a.downloadUrl.isNotEmpty)
            .toList()
        : const <ReleaseAsset>[];
    final pubRaw = json['published_at'] as String?;

    return AppUpdateInfo(
      currentVersion: parsedCurrent.toString(),
      latestVersion: parsedLatest.toString(),
      hasUpdate: parsedLatest.compareTo(parsedCurrent) > 0,
      releaseTitle: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : tagName,
      releaseNotes: (json['body'] as String? ?? '').trim(),
      releaseUrl: json['html_url'] as String? ?? '',
      publishedAt: pubRaw != null ? DateTime.tryParse(pubRaw)?.toLocal() : null,
      assets: assets,
    );
  }
}
