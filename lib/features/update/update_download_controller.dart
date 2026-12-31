import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/app_update.dart';
import 'update_service.dart';

enum UpdateDownloadPhase {
  idle,
  downloading,
  verifying,
  permissionRequired,
  readyToInstall,
  readyToShare,
  launched,
  cancelled,
  failed,
}

class UpdateDownloadState {
  const UpdateDownloadState({
    this.phase = UpdateDownloadPhase.idle,
    this.received = 0,
    this.total = 0,
    this.filePath,
    this.sha256Verified = false,
    this.errorMessage,
    this.signatureMismatch = false,
  });

  final UpdateDownloadPhase phase;
  final int received;
  final int total;
  final String? filePath;
  final bool sha256Verified;
  final String? errorMessage;
  final bool signatureMismatch;

  bool get isBusy =>
      phase == UpdateDownloadPhase.downloading ||
      phase == UpdateDownloadPhase.verifying;

  double? get progress =>
      total > 0 ? (received / total).clamp(0.0, 1.0) : null;

  UpdateDownloadState copyWith({
    UpdateDownloadPhase? phase,
    int? received,
    int? total,
    String? filePath,
    bool clearFilePath = false,
    bool? sha256Verified,
    String? errorMessage,
    bool clearError = false,
    bool? signatureMismatch,
  }) {
    return UpdateDownloadState(
      phase: phase ?? this.phase,
      received: received ?? this.received,
      total: total ?? this.total,
      filePath: clearFilePath ? null : (filePath ?? this.filePath),
      sha256Verified: sha256Verified ?? this.sha256Verified,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      signatureMismatch: signatureMismatch ?? this.signatureMismatch,
    );
  }
}

typedef ShareFileCallback = Future<void> Function(String filePath, String name);

/// 将更新下载、校验、取消代次与安装/分享动作从弹窗 UI 中完全抽离。
class UpdateDownloadController extends Notifier<UpdateDownloadState> {
  CancelToken? _cancelToken;
  int _generation = 0;
  bool _disposed = false;

  @override
  UpdateDownloadState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      _generation++;
      _cancelToken?.cancel('controller_disposed');
      _cancelToken = null;
    });
    return const UpdateDownloadState();
  }

  /// 供弹窗 `dispose()` 在不读取 `WidgetRef` 的前提下安全取消未完成任务。
  void cancelIfBusy() {
    if (_disposed || !state.isBusy) return;
    cancel();
  }

  void reset() {
    _generation++;
    _cancelToken?.cancel('reset');
    _cancelToken = null;
    state = const UpdateDownloadState();
  }

  void cancel() {
    _generation++;
    _cancelToken?.cancel('user_cancelled');
    _cancelToken = null;
    state = const UpdateDownloadState(phase: UpdateDownloadPhase.cancelled);
  }

  Future<void> startDownload({
    required ReleaseAsset asset,
    ReleaseAsset? checksumAsset,
    required bool isAndroid,
    bool requireChecksum = false,
    bool verifyAndroidPackage = true,
    ShareFileCallback? onShare,
  }) async {
    if (state.isBusy) return;
    final gen = ++_generation;
    final token = CancelToken();
    _cancelToken = token;

    state = UpdateDownloadState(
      phase: UpdateDownloadPhase.downloading,
      received: 0,
      total: asset.sizeBytes,
    );

    final service = ref.read(updateServiceProvider);
    try {
      final result = await service.downloadAsset(
        asset: asset,
        checksumAsset: checksumAsset,
        cancelToken: token,
        requireChecksum: requireChecksum,
        onProgress: (received, total) {
          if (!ref.mounted || gen != _generation || token.isCancelled) return;
          state = state.copyWith(
            received: received,
            total: total > 0 ? total : state.total,
          );
        },
        onVerifying: () {
          if (!ref.mounted || gen != _generation || token.isCancelled) return;
          state = state.copyWith(phase: UpdateDownloadPhase.verifying);
        },
      );

      if (!ref.mounted || gen != _generation || token.isCancelled) return;

      if (isAndroid) {
        if (verifyAndroidPackage) {
          state = state.copyWith(phase: UpdateDownloadPhase.verifying);
          final apkCheck = await service.verifyAndroidApk(result.filePath);
          if (!ref.mounted || gen != _generation || token.isCancelled) return;
          if (!apkCheck.ok) {
            state = UpdateDownloadState(
              phase: UpdateDownloadPhase.failed,
              errorMessage: apkCheck.reason.isNotEmpty
                  ? apkCheck.reason
                  : 'APK 校验未通过，已阻止安装',
              signatureMismatch: !apkCheck.signatureMatches,
            );
            return;
          }
        }
        state = UpdateDownloadState(
          phase: UpdateDownloadPhase.readyToInstall,
          filePath: result.filePath,
          sha256Verified: result.sha256Verified,
          received: state.received,
          total: state.total,
        );
        await invokeAndroidInstall(gen: gen);
      } else {
        state = UpdateDownloadState(
          phase: UpdateDownloadPhase.readyToShare,
          filePath: result.filePath,
          sha256Verified: result.sha256Verified,
          received: state.received,
          total: state.total,
        );
        if (onShare != null) {
          if (!ref.mounted || gen != _generation || token.isCancelled) return;
          await onShare(result.filePath, asset.name);
        }
      }
    } on DioException catch (e) {
      if (!ref.mounted || gen != _generation) return;
      if (e.type == DioExceptionType.cancel || token.isCancelled) {
        state = const UpdateDownloadState(phase: UpdateDownloadPhase.cancelled);
        return;
      }
      state = UpdateDownloadState(
        phase: UpdateDownloadPhase.failed,
        errorMessage: '下载失败，请检查网络后重试',
      );
    } catch (e) {
      if (!ref.mounted || gen != _generation || token.isCancelled) return;
      state = UpdateDownloadState(
        phase: UpdateDownloadPhase.failed,
        errorMessage: e.toString().replaceFirst('Bad state: ', ''),
      );
    }
  }

  /// 授权返回或手动点击「立即安装」：重新确认文件存在且未取消，仅唤起一次。
  Future<void> invokeAndroidInstall({
    int? gen,
    bool verifyAndroidPackage = true,
  }) async {
    final activeGen = gen ?? _generation;
    final path = state.filePath;
    if (path == null || path.isEmpty) return;
    if (activeGen != _generation) return;
    if (state.phase == UpdateDownloadPhase.launched && gen != null) return;

    final service = ref.read(updateServiceProvider);
    if (verifyAndroidPackage) {
      final apkCheck = await service.verifyAndroidApk(path);
      if (!ref.mounted || activeGen != _generation) return;
      if (!apkCheck.ok) {
        state = state.copyWith(
          phase: UpdateDownloadPhase.failed,
          errorMessage: apkCheck.reason.isNotEmpty
              ? apkCheck.reason
              : '安装包已失效，请重新下载',
          signatureMismatch: !apkCheck.signatureMatches,
        );
        return;
      }
    }

    try {
      final status = await service.installDownloadedApk(path);
      if (!ref.mounted || activeGen != _generation) return;
      if (status == ApkInstallStatus.permissionRequired) {
        state = state.copyWith(
          phase: UpdateDownloadPhase.permissionRequired,
          clearError: true,
        );
      } else if (status == ApkInstallStatus.launched) {
        state = state.copyWith(
          phase: UpdateDownloadPhase.launched,
          clearError: true,
        );
      } else {
        state = state.copyWith(
          phase: UpdateDownloadPhase.failed,
          errorMessage: '当前平台不支持自动调起 APK 安装',
        );
      }
    } catch (e) {
      if (!ref.mounted || activeGen != _generation) return;
      state = state.copyWith(
        phase: UpdateDownloadPhase.failed,
        errorMessage: '调起安装器失败：$e',
      );
    }
  }
}

final updateDownloadControllerProvider =
    NotifierProvider<UpdateDownloadController, UpdateDownloadState>(
  UpdateDownloadController.new,
);

/// 查询当前 Android ABI 后推荐安装包（查询失败返回 universal 兼容包）。
final recommendedUpdateAssetProvider =
    FutureProvider.family<ReleaseAsset?, AppUpdateInfo>((ref, info) async {
  if (defaultTargetPlatform == TargetPlatform.android) {
    final abis = await ref.watch(updateServiceProvider).getAndroidSupportedAbis();
    return info.recommendedAsset(TargetPlatform.android, supportedAbis: abis);
  }
  return info.recommendedAsset(defaultTargetPlatform);
});
