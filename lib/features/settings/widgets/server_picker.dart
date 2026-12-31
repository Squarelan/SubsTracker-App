import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/adaptive_sheet.dart';
import '../../../data/models/server_profile.dart';

/// X13：服务器实例切换与管理弹窗（LiquidGlassSheet）。
Future<void> showServerPickerSheet({
  required BuildContext context,
  required List<ServerProfile> profiles,
  required ServerProfile? activeProfile,
  required ValueChanged<ServerProfile> onSelect,
  required Future<void> Function(ServerProfile profile) onRemove,
  Future<String?> Function({
    required ServerProfile original,
    required String alias,
    required String baseUrl,
    required String username,
    required String password,
  })? onEdit,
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
      onEdit: onEdit,
      busy: busy,
    ),
  );
}

/// K04：编辑已保存实例弹窗（改地址或用户名时自动清空旧密码）。
Future<void> showEditServerDialog({
  required BuildContext context,
  required ServerProfile profile,
  required Future<String?> Function({
    required ServerProfile original,
    required String alias,
    required String baseUrl,
    required String username,
    required String password,
  }) onSave,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => _EditServerDialog(profile: profile, onSave: onSave),
  );
}

class _EditServerDialog extends StatefulWidget {
  const _EditServerDialog({
    required this.profile,
    required this.onSave,
  });

  final ServerProfile profile;
  final Future<String?> Function({
    required ServerProfile original,
    required String alias,
    required String baseUrl,
    required String username,
    required String password,
  }) onSave;

  @override
  State<_EditServerDialog> createState() => _EditServerDialogState();
}

class _EditServerDialogState extends State<_EditServerDialog> {
  late final TextEditingController _aliasCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _userCtrl;
  final TextEditingController _passCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  bool get _identityChanged {
    final nextUrl = ServerProfile.normalizeBaseUrl(_urlCtrl.text);
    final nextUser = _userCtrl.text.trim();
    return nextUrl != widget.profile.baseUrl ||
        nextUser != widget.profile.username;
  }

  @override
  void initState() {
    super.initState();
    _aliasCtrl = TextEditingController(text: widget.profile.name);
    _urlCtrl = TextEditingController(text: widget.profile.baseUrl);
    _userCtrl = TextEditingController(text: widget.profile.username);
  }

  @override
  void dispose() {
    _aliasCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final err = await widget.onSave(
      original: widget.profile,
      alias: _aliasCtrl.text,
      baseUrl: _urlCtrl.text,
      username: _userCtrl.text,
      password: _passCtrl.text,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _saving = false;
        _error = err;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final identityChanged = _identityChanged;
    return AlertDialog(
      title: const Text('编辑服务器实例'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('edit_server_alias'),
              controller: _aliasCtrl,
              decoration: const InputDecoration(
                labelText: '本机别名',
                hintText: '留空将使用域名',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('edit_server_url'),
              controller: _urlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: '服务器地址'),
              onChanged: (_) {
                if (_identityChanged && _passCtrl.text.isNotEmpty) {
                  _passCtrl.clear();
                }
                setState(() {});
              },
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('edit_server_username'),
              controller: _userCtrl,
              decoration: const InputDecoration(labelText: '用户名'),
              onChanged: (_) {
                if (_identityChanged && _passCtrl.text.isNotEmpty) {
                  _passCtrl.clear();
                }
                setState(() {});
              },
            ),
            if (identityChanged) ...[
              const SizedBox(height: 10),
              TextField(
                key: const Key('edit_server_password'),
                controller: _passCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '新目标密码（必填）',
                  helperText: '更改地址或用户名后将独立验证登录',
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: TextStyle(
                  color: context.semantic.danger,
                  fontSize: 12.5,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const Key('edit_server_save_button'),
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? '验证中…' : '保存'),
        ),
      ],
    );
  }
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
    this.onEdit,
    this.busy = false,
  });

  final List<ServerProfile> profiles;
  final ServerProfile? activeProfile;
  final ValueChanged<ServerProfile> onSelect;
  final Future<void> Function(ServerProfile profile) onRemove;
  final Future<String?> Function({
    required ServerProfile original,
    required String alias,
    required String baseUrl,
    required String username,
    required String password,
  })? onEdit;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final primary = Theme.of(context).colorScheme.primary;
    return AdaptiveSheet(
      title: '切换服务器实例',
      maxWidth: 480,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (onEdit != null)
                          IconButton(
                            tooltip: '编辑实例',
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            icon: Icon(
                              Icons.edit_outlined,
                              color: busy
                                  ? semantic.tertiaryText
                                  : semantic.secondaryText,
                              size: 19,
                            ),
                            onPressed: busy
                                ? null
                                : () async {
                                    await showEditServerDialog(
                                      context: context,
                                      profile: p,
                                      onSave: onEdit!,
                                    );
                                    if (context.mounted) {
                                      Navigator.of(context).pop();
                                    }
                                  },
                          ),
                        IconButton(
                          tooltip: '移除实例',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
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
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
