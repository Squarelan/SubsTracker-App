import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../../../data/models/server_profile.dart';

/// X13：服务器实例切换与管理弹窗（LiquidGlassSheet）。
Future<void> showServerPickerSheet({
  required BuildContext context,
  required List<ServerProfile> profiles,
  required ServerProfile? activeProfile,
  required ValueChanged<ServerProfile> onSelect,
  required Future<void> Function(ServerProfile profile) onRemove,
  bool busy = false,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _ServerPickerSheet(
      profiles: profiles,
      activeProfile: activeProfile,
      onSelect: onSelect,
      onRemove: onRemove,
      busy: busy,
    ),
  );
}

/// X13：确认移除实例弹窗（取消默认聚焦）。
Future<bool> confirmRemoveServerDialog(
  BuildContext context,
  ServerProfile profile,
) async {
  final semantic = context.semantic;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('移除服务器实例'),
      content: Text(
        '确定从本地移除实例「${profile.name}」（${profile.baseUrl}）及其缓存凭证吗？不会影响服务端数据。',
      ),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: semantic.danger),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('移除'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class _ServerPickerSheet extends StatelessWidget {
  const _ServerPickerSheet({
    required this.profiles,
    required this.activeProfile,
    required this.onSelect,
    required this.onRemove,
    this.busy = false,
  });

  final List<ServerProfile> profiles;
  final ServerProfile? activeProfile;
  final ValueChanged<ServerProfile> onSelect;
  final Future<void> Function(ServerProfile profile) onRemove;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final primary = Theme.of(context).colorScheme.primary;
    return SafeArea(
      top: false,
      child: LiquidGlassSheet(
        maxWidth: 480,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '切换服务器实例',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              if (profiles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    '暂无已保存的实例',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: semantic.tertiaryText),
                  ),
                )
              else
                ...profiles.map((p) {
                  final isCurrent = p.id == activeProfile?.id;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: isCurrent
                          ? primary.withValues(alpha: 0.10)
                          : semantic.fill1,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: isCurrent
                              ? primary.withValues(alpha: 0.4)
                              : semantic.border,
                        ),
                      ),
                      child: ListTile(
                        minVerticalPadding: 10,
                        leading: Icon(
                          isCurrent
                              ? Icons.check_circle_rounded
                              : Icons.dns_outlined,
                          color: isCurrent ? primary : semantic.secondaryText,
                        ),
                        title: Text(
                          p.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '${p.baseUrl} · ${p.username}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.tertiaryText,
                          ),
                        ),
                        onTap: (isCurrent || busy)
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                Navigator.of(context).pop();
                                onSelect(p);
                              },
                        trailing: IconButton(
                          tooltip: '移除实例',
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: busy
                                ? semantic.tertiaryText
                                : semantic.danger,
                            size: 20,
                          ),
                          onPressed: busy
                              ? null
                              : () async {
                                  final ok = await confirmRemoveServerDialog(
                                    context,
                                    p,
                                  );
                                  if (ok && context.mounted) {
                                    Navigator.of(context).pop();
                                    await onRemove(p);
                                  }
                                },
                        ),
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}
