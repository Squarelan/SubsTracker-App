import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/domain/app_update.dart';
import '../../core/theme/theme_controller.dart';

const String kGithubRepo = 'Squarelan/SubsTracker-App';
const String kLatestReleaseApiUrl =
    'https://api.github.com/repos/$kGithubRepo/releases/latest';
const String kReleasesPageUrl = 'https://github.com/$kGithubRepo/releases';
const MethodChannel _kDeviceOpsChannel =
    MethodChannel('dev.sqdevs.substracker/device_ops');

const String _kIgnoredVersionKey = 'subs_update_ignored_version';
const String _kLastCheckedMsKey = 'subs_update_last_checked_ms';
const Duration _kSilentCheckCooldown = Duration(hours: 12);

enum ApkInstallStatus { launched, permissionRequired, unsupported }

class DownloadedUpdate {
  const DownloadedUpdate({
    required this.filePath,
    required this.sha256Verified,
  });

  final String filePath;
  final bool sha256Verified;
}

/// 生成 iOS TrollStore 一键安装 URL。
String buildTrollStoreInstallUrl(String ipaUrl) {
  return 'apple-magnifier://install?url=${Uri.encodeComponent(ipaUrl)}';
}

class UpdateService {
  UpdateService({
    Dio? dio,
    Future<String> Function()? currentVersionLoader,
    Future<Directory> Function()? tempDirLoader,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(minutes: 5),
                headers: const {
                  'Accept': 'application/vnd.github+json',
                },
              ),
            ),
        _currentVersionLoader = currentVersionLoader ?? _loadInstalledVersion,
        _tempDirLoader = tempDirLoader ?? getTemporaryDirectory;

  final Dio _dio;
  final Future<String> Function() _currentVersionLoader;
  final Future<Directory> Function() _tempDirLoader;

  static Future<String> _loadInstalledVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) return info.version.trim();
    } catch (_) {
      // Fallback in tests or unsupported platforms
    }
    return '1.0.0';
  }

  Future<String> getCurrentVersion() => _currentVersionLoader();

  Future<AppUpdateInfo> checkLatest() async {
    final currentVersion = await _currentVersionLoader();
    final response = await _dio.get<dynamic>(kLatestReleaseApiUrl);
    final data = response.data;
    if (data is! Map) {
      throw const FormatException('发行版响应格式异常');
    }
    return AppUpdateInfo.fromGithubReleaseJson(
      json: Map<String, dynamic>.from(data),
      currentVersion: currentVersion,
    );
  }

  /// 应用内下载安装包，若存在 `SHA256SUMS.txt` 则自动校验完整性。
  Future<DownloadedUpdate> downloadAsset({
    required ReleaseAsset asset,
    ReleaseAsset? checksumAsset,
    required void Function(int received, int total) onProgress,
    CancelToken? cancelToken,
  }) async {
    final tempRoot = await _tempDirLoader();
    final updatesDir = Directory('${tempRoot.path}${Platform.pathSeparator}updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final safeName = asset.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final targetPath = '${updatesDir.path}${Platform.pathSeparator}$safeName';

    await _dio.download(
      asset.downloadUrl,
      targetPath,
      onReceiveProgress: onProgress,
      cancelToken: cancelToken,
      deleteOnError: true,
    );

    final file = File(targetPath);
    var verified = false;

    if (checksumAsset != null) {
      String? sumsContent;
      try {
        final sumsResp = await _dio.get<String>(
          checksumAsset.downloadUrl,
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        sumsContent = sumsResp.data;
      } catch (_) {
        // 校验文件拉取失败时软跳过，不阻断安装
      }
      if (sumsContent != null && sumsContent.isNotEmpty) {
        final expected =
            AppUpdateInfo.parseSha256ForAsset(sumsContent, asset.name);
        if (expected != null) {
          final bytes = await file.readAsBytes();
          final actual = sha256.convert(bytes).toString().toLowerCase();
          if (actual != expected) {
            try {
              await file.delete();
            } catch (_) {}
            throw StateError('安装包 SHA-256 校验不匹配，已取消安装');
          }
          verified = true;
        }
      }
    }

    return DownloadedUpdate(filePath: targetPath, sha256Verified: verified);
  }

  /// 调用 Android 原生 FileProvider 安装已下载 APK。
  Future<ApkInstallStatus> installDownloadedApk(String filePath) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return ApkInstallStatus.unsupported;
    }
    final res = await _kDeviceOpsChannel.invokeMethod<String>(
      'installApk',
      {'path': filePath},
    );
    return switch (res) {
      'launched' => ApkInstallStatus.launched,
      'permission_required' => ApkInstallStatus.permissionRequired,
      _ => ApkInstallStatus.unsupported,
    };
  }
}

final updateServiceProvider = Provider<UpdateService>((ref) {
  return UpdateService();
});

final appVersionProvider = FutureProvider<String>((ref) {
  return ref.watch(updateServiceProvider).getCurrentVersion();
});

class UpdateState {
  const UpdateState({
    this.isChecking = false,
    this.info,
    this.error,
    this.ignoredVersion,
  });

  final bool isChecking;
  final AppUpdateInfo? info;
  final String? error;
  final String? ignoredVersion;

  bool get hasUnignoredUpdate =>
      info != null &&
      info!.hasUpdate &&
      info!.latestVersion != ignoredVersion;

  UpdateState copyWith({
    bool? isChecking,
    AppUpdateInfo? info,
    String? error,
    bool clearError = false,
    String? ignoredVersion,
  }) {
    return UpdateState(
      isChecking: isChecking ?? this.isChecking,
      info: info ?? this.info,
      error: clearError ? null : (error ?? this.error),
      ignoredVersion: ignoredVersion ?? this.ignoredVersion,
    );
  }
}

class UpdateController extends Notifier<UpdateState> {
  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  UpdateState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return UpdateState(
      ignoredVersion: prefs.getString(_kIgnoredVersionKey),
    );
  }

  Future<AppUpdateInfo?> checkForUpdates({bool silent = false}) async {
    if (state.isChecking) return state.info;
    if (silent) {
      final lastMs = _prefs.getInt(_kLastCheckedMsKey);
      if (lastMs != null) {
        final elapsed = DateTime.now()
            .difference(DateTime.fromMillisecondsSinceEpoch(lastMs));
        if (elapsed < _kSilentCheckCooldown) {
          return state.info;
        }
      }
    }

    state = state.copyWith(isChecking: true, clearError: true);
    try {
      final info = await ref.read(updateServiceProvider).checkLatest();
      await _prefs.setInt(
        _kLastCheckedMsKey,
        DateTime.now().millisecondsSinceEpoch,
      );
      state = state.copyWith(
        isChecking: false,
        info: info,
        clearError: true,
      );
      return info;
    } catch (e) {
      state = state.copyWith(
        isChecking: false,
        error: e.toString(),
      );
      return null;
    }
  }

  Future<void> ignoreVersion(String version) async {
    await _prefs.setString(_kIgnoredVersionKey, version);
    state = state.copyWith(ignoredVersion: version);
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
