import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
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

class _AppUpdateSheet extends ConsumerWidget {
  const _AppUpdateSheet({required this.info});

  final AppUpdateInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final asset = info.recommendedAsset(defaultTargetPlatform);
    final dateStr = info.publishedAt != null
        ? '${info.publishedAt!.year}-${info.publishedAt!.month.toString().padLeft(2, '0')}-${info.publishedAt!.day.toString().padLeft(2, '0')}'
        : null;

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
                constraints: const BoxConstraints(maxHeight: 220),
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
                      defaultTargetPlatform == TargetPlatform.iOS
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
            const SizedBox(height: 16),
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
