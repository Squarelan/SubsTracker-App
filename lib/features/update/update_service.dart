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

enum UpdateChecksumStatus {
  verified,
  notProvided,
  fetchFailed,
  entryMissing,
  mismatch,
}

class UpdateVerificationException implements Exception {
  const UpdateVerificationException(this.status, this.message);

  final UpdateChecksumStatus status;
  final String message;

  @override
  String toString() => message;
}

class ApkVerificationResult {
  const ApkVerificationResult({
    required this.ok,
    this.reason = '',
    this.packageMatches = true,
    this.versionCodeOk = true,
    this.signatureMatches = true,
  });

  final bool ok;
  final String reason;
  final bool packageMatches;
  final bool versionCodeOk;
  final bool signatureMatches;
}

class DownloadedUpdate {
  const DownloadedUpdate({
    required this.filePath,
    required this.sha256Verified,
    this.checksumStatus = UpdateChecksumStatus.notProvided,
  });

  final String filePath;
  final bool sha256Verified;
  final UpdateChecksumStatus checksumStatus;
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

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// 应用内下载安装包：
  /// - 先写入唯一 `.part` 临时文件，验证通过且未取消后才重命名为正式路径；
  /// - 任何阶段取消均原样向上抛出 `DioExceptionType.cancel` 并清理临时文件；
  /// - 流式计算 SHA-256，避免将整个 APK 一次读入内存；
  /// - 存在 `checksumAsset` 时严格校验：获取失败/缺失条目/哈希不符均阻断安装。
  Future<DownloadedUpdate> downloadAsset({
    required ReleaseAsset asset,
    ReleaseAsset? checksumAsset,
    required void Function(int received, int total) onProgress,
    void Function()? onVerifying,
    CancelToken? cancelToken,
    bool requireChecksum = false,
  }) async {
    final tempRoot = await _tempDirLoader();
    final updatesDir =
        Directory('${tempRoot.path}${Platform.pathSeparator}updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final safeName = asset.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final partFile = File(
      '${updatesDir.path}${Platform.pathSeparator}$safeName.$stamp.part',
    );
    final targetPath = '${updatesDir.path}${Platform.pathSeparator}$safeName';

    void ensureNotCancelled() {
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError ??
            DioException.requestCancelled(
              requestOptions: RequestOptions(path: asset.downloadUrl),
              reason: 'user_cancelled',
            );
      }
    }

    try {
      await _dio.download(
        asset.downloadUrl,
        partFile.path,
        onReceiveProgress: onProgress,
        cancelToken: cancelToken,
        deleteOnError: true,
      );
      ensureNotCancelled();

      var checksumStatus = UpdateChecksumStatus.notProvided;
      var verified = false;

      if (checksumAsset != null) {
        onVerifying?.call();
        String? sumsContent;
        try {
          final sumsResp = await _dio.get<String>(
            checksumAsset.downloadUrl,
            options: Options(responseType: ResponseType.plain),
            cancelToken: cancelToken,
          );
          sumsContent = sumsResp.data;
        } on DioException catch (e) {
          if (e.type == DioExceptionType.cancel ||
              cancelToken?.isCancelled == true) {
            rethrow;
          }
          await _safeDelete(partFile);
          throw const UpdateVerificationException(
            UpdateChecksumStatus.fetchFailed,
            '未能获取 SHA256SUMS.txt 校验清单，已取消自动安装',
          );
        }

        ensureNotCancelled();
        if (sumsContent == null || sumsContent.trim().isEmpty) {
          await _safeDelete(partFile);
          throw const UpdateVerificationException(
            UpdateChecksumStatus.fetchFailed,
            '校验清单内容为空，已取消自动安装',
          );
        }

        final expected =
            AppUpdateInfo.parseSha256ForAsset(sumsContent, asset.name);
        if (expected == null) {
          await _safeDelete(partFile);
          throw UpdateVerificationException(
            UpdateChecksumStatus.entryMissing,
            '校验清单中未找到 ${asset.name}，已阻止自动安装',
          );
        }

        final digest = await sha256.bind(partFile.openRead()).first;
        ensureNotCancelled();
        final actual = digest.toString().toLowerCase();
        if (actual != expected) {
          await _safeDelete(partFile);
          throw StateError('安装包 SHA-256 校验不匹配，已取消安装');
        }
        verified = true;
        checksumStatus = UpdateChecksumStatus.verified;
      } else if (requireChecksum) {
        await _safeDelete(partFile);
        throw const UpdateVerificationException(
          UpdateChecksumStatus.notProvided,
          '当前发行版未提供 SHA256SUMS.txt 校验文件，已阻止自动安装',
        );
      }

      ensureNotCancelled();
      final finalFile = File(targetPath);
      await _safeDelete(finalFile);
      await partFile.rename(targetPath);

      return DownloadedUpdate(
        filePath: targetPath,
        sha256Verified: verified,
        checksumStatus: checksumStatus,
      );
    } on DioException catch (e) {
      await _safeDelete(partFile);
      if (e.type == DioExceptionType.cancel ||
          cancelToken?.isCancelled == true) {
        rethrow;
      }
      rethrow;
    } catch (_) {
      await _safeDelete(partFile);
      rethrow;
    }
  }

  /// 读取 Android 设备支持 ABI 列表；失败返回空列表以安全推荐 universal 包。
  Future<List<String>> getAndroidSupportedAbis() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const [];
    }
    try {
      final raw = await _kDeviceOpsChannel.invokeListMethod<String>(
        'getSupportedAbis',
      );
      return raw ?? const [];
    } catch (_) {
      return const [];
    }
  }

  /// 校验 Android APK 包名、版本号与签名证书连续性。
  Future<ApkVerificationResult> verifyAndroidApk(String filePath) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const ApkVerificationResult(ok: true);
    }
    try {
      final raw = await _kDeviceOpsChannel.invokeMapMethod<String, dynamic>(
        'verifyApk',
        {'path': filePath},
      );
      if (raw == null) {
        return const ApkVerificationResult(
          ok: false,
          reason: '无法校验安装包签名信息',
        );
      }
      return ApkVerificationResult(
        ok: raw['ok'] == true,
        reason: raw['reason'] as String? ?? '',
        packageMatches: raw['packageMatches'] != false,
        versionCodeOk: raw['versionCodeOk'] != false,
        signatureMatches: raw['signatureMatches'] != false,
      );
    } catch (e) {
      return ApkVerificationResult(
        ok: false,
        reason: '安装包签名校验异常：$e',
      );
    }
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
