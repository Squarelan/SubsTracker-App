import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/domain/app_update.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/liquid_glass.dart';
import 'update_service.dart';

Future<void> openExternalUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('无法打开链接：$url')));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('打开链接失败：$e')));
    }
  }
}

Future<void> showAppUpdateSheet(
  BuildContext context,
  WidgetRef ref,
  AppUpdateInfo info,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _AppUpdateSheet(info: info),
  );
}

class _AppUpdateSheet extends ConsumerStatefulWidget {
  const _AppUpdateSheet({required this.info});

  final AppUpdateInfo info;

  @override
  ConsumerState<_AppUpdateSheet> createState() => _AppUpdateSheetState();
}

class _AppUpdateSheetState extends ConsumerState<_AppUpdateSheet> {
  CancelToken? _cancelToken;
  bool _downloading = false;
  int _received = 0;
  int _total = 0;
  String? _downloadedPath;
  bool _sha256Verified = false;
  bool _waitingPermission = false;
  bool _launchedInstaller = false;
  String? _error;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    _cancelToken?.cancel('sheet_disposed');
    super.dispose();
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _downloadAndHandle(ReleaseAsset asset) async {
    if (_downloading) return;
    final token = CancelToken();
    setState(() {
      _cancelToken = token;
      _downloading = true;
      _received = 0;
      _total = asset.sizeBytes;
      _error = null;
      _waitingPermission = false;
      _launchedInstaller = false;
    });

    final service = ref.read(updateServiceProvider);
    try {
      final result = await service.downloadAsset(
        asset: asset,
        checksumAsset: widget.info.checksumAsset,
        cancelToken: token,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            if (total > 0) _total = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedPath = result.filePath;
        _sha256Verified = result.sha256Verified;
      });

      if (_isAndroid) {
        await _invokeAndroidInstall(result.filePath);
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(result.filePath)],
            subject: asset.name,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      if (e is DioException && e.type == DioExceptionType.cancel) {
        setState(() => _downloading = false);
        return;
      }
      setState(() {
        _downloading = false;
        _error = e.toString().replaceFirst('Bad state: ', '');
      });
    }
  }

  Future<void> _invokeAndroidInstall(String path) async {
    try {
      final status =
          await ref.read(updateServiceProvider).installDownloadedApk(path);
      if (!mounted) return;
      if (status == ApkInstallStatus.permissionRequired) {
        setState(() {
          _waitingPermission = true;
          _launchedInstaller = false;
        });
      } else if (status == ApkInstallStatus.launched) {
        setState(() {
          _waitingPermission = false;
          _launchedInstaller = true;
        });
      } else {
        setState(() => _error = '当前平台不支持自动调起 APK 安装');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '调起安装器失败：$e');
    }
  }

  Future<void> _openTrollStore(ReleaseAsset asset) async {
    final trollUrl = buildTrollStoreInstallUrl(asset.downloadUrl);
    final uri = Uri.tryParse(trollUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未检测到 TrollStore，可改用「下载 IPA 并分享」')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未检测到 TrollStore，可改用「下载 IPA 并分享」')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final info = widget.info;
    final asset = info.recommendedAsset(defaultTargetPlatform);
    final dateStr = info.publishedAt != null
        ? '${info.publishedAt!.year}-${info.publishedAt!.month.toString().padLeft(2, '0')}-${info.publishedAt!.day.toString().padLeft(2, '0')}'
        : null;
    final progress = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;

    return SafeArea(
      top: false,
      child: LiquidGlassSheet(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.system_update_rounded,
                    color: theme.colorScheme.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '发现新版本',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'v${info.currentVersion} → v${info.latestVersion}'
                        '${dateStr != null ? ' · $dateStr' : ''}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: semantic.secondaryText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (info.releaseNotes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 200),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.fill1,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: semantic.border),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    info.releaseNotes,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.48,
                      color: semantic.secondaryText,
                    ),
                  ),
                ),
              ),
            ],
            if (asset != null) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _isIOS
                          ? Icons.phone_iphone_rounded
                          : Icons.android_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        asset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (_sha256Verified) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.verified_rounded,
                        size: 16,
                        color: semantic.online,
                      ),
                    ],
                    if (asset.formattedSize.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        asset.formattedSize,
                        style: TextStyle(
                          fontSize: 12,
                          color: semantic.tertiaryText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (_downloading) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    progress != null
                        ? '正在下载 ${(progress * 100).round()}%'
                        : '正在下载...',
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.secondaryText,
                    ),
                  ),
                  Text(
                    '${_formatBytes(_received)} / ${_formatBytes(_total)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.tertiaryText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
            if (_waitingPermission) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: semantic.amberSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: semantic.amber.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.security_rounded,
                        size: 16, color: semantic.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '请允许「安装未知应用」权限后返回，再点击「立即安装」',
                        style: TextStyle(fontSize: 12, color: semantic.amber),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_launchedInstaller && _sha256Verified) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.verified_rounded,
                      size: 15, color: semantic.online),
                  const SizedBox(width: 6),
                  Text(
                    '已通过 SHA-256 完整性校验并调起系统安装器',
                    style: TextStyle(fontSize: 12, color: semantic.online),
                  ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(fontSize: 12.5, color: semantic.danger),
              ),
            ],
            const SizedBox(height: 16),
            if (_downloading)
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _cancelToken?.cancel('user_cancelled'),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('取消下载'),
                ),
              )
            else if (_isAndroid && asset != null)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    final cached = _downloadedPath;
                    if (cached != null && (_waitingPermission || _launchedInstaller)) {
                      _invokeAndroidInstall(cached);
                    } else {
                      _downloadAndHandle(asset);
                    }
                  },
                  icon: const Icon(Icons.download_rounded, size: 19),
                  label: Text(
                    _waitingPermission
                        ? '立即安装'
                        : (_launchedInstaller ? '重新调起安装' : '下载并安装'),
                  ),
                ),
              )
            else if (_isIOS && asset != null) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    _openTrollStore(asset);
                  },
                  icon: const Icon(Icons.install_mobile_rounded, size: 19),
                  label: const Text('TrollStore 一键安装'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    _downloadAndHandle(asset);
                  },
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('下载 IPA 并分享'),
                ),
              ),
            ] else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    openExternalUrl(
                      context,
                      asset?.downloadUrl ??
                          (info.releaseUrl.isNotEmpty
                              ? info.releaseUrl
                              : kReleasesPageUrl),
                    );
                  },
                  icon: const Icon(Icons.download_rounded, size: 19),
                  label: Text(asset != null ? '下载安装包' : '打开下载页'),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => openExternalUrl(
                      context,
                      info.releaseUrl.isNotEmpty
                          ? info.releaseUrl
                          : kReleasesPageUrl,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Release 页面'),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton(
                  onPressed: () async {
                    await ref
                        .read(updateControllerProvider.notifier)
                        .ignoreVersion(info.latestVersion);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: Text(
                    '忽略此版本',
                    style: TextStyle(color: semantic.tertiaryText),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
