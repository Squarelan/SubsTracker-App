import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';

class AccountSecurityScreen extends ConsumerStatefulWidget {
  const AccountSecurityScreen({super.key});

  @override
  ConsumerState<AccountSecurityScreen> createState() =>
      _AccountSecurityScreenState();
}

class _AccountSecurityScreenState extends ConsumerState<AccountSecurityScreen> {
  late final TextEditingController _userCtrl;
  final TextEditingController _passCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _error;
  String? _partialSyncWarning;

  @override
  void initState() {
    super.initState();
    final cfg = ref.read(bootstrapControllerProvider).data?.config;
    _userCtrl = TextEditingController(text: cfg?.adminUsername ?? 'admin');
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _userCtrl.text.trim();
    final password = _passCtrl.text;
    final confirm = _confirmCtrl.text;

    if (username.isEmpty) {
      setState(() {
        _error = '用户名不能为空';
        _partialSyncWarning = null;
      });
      return;
    }
    if (password.isNotEmpty && password != confirm) {
      setState(() {
        _error = '两次输入的密码不一致';
        _partialSyncWarning = null;
      });
      return;
    }
    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null) return;

    setState(() {
      _saving = true;
      _error = null;
      _partialSyncWarning = null;
    });

    final payload = <String, dynamic>{
      'ADMIN_USERNAME': username,
      if (password.isNotEmpty) 'ADMIN_PASSWORD': password,
    };

    try {
      final result = await repo.updateConfig(payload);
      if (!mounted) return;
      if (ref.read(activeSessionStampProvider) != stamp) return;

      _passCtrl.clear();
      _confirmCtrl.clear();

      String? syncIssue;
      try {
        await ref
            .read(authControllerProvider.notifier)
            .updateActiveProfileUsername(username);
        if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
        await ref.read(bootstrapControllerProvider.notifier).refresh();
      } catch (syncErr) {
        syncIssue = '已保存，资料同步失败：$syncErr';
      }

      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      HapticFeedback.mediumImpact();
      if (syncIssue != null) {
        setState(() => _partialSyncWarning = syncIssue);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.rotatedSession != null
                  ? '管理员凭据已更新，当前会话已自动无感续签'
                  : '管理员信息已更新',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDefault =
        ref.watch(bootstrapControllerProvider).data?.config.isDefaultPassword ??
            false;
    final semantic = context.semantic;

    final hPad = context.contentHorizontalPadding;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          MiuixCollapsingHeaderSliver(
            title: '账号与密码',
            horizontalPadding: hPad,
            forceCompact: context.isCompactLandscape,
            leading: GlassIconButton(
              tooltip: '返回',
              icon: Icons.arrow_back_rounded,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 560,
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
            if (isDefault) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.amberSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: semantic.amber.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: semantic.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '检测到服务端仍在使用默认密码，请尽快修改。',
                        style: TextStyle(fontSize: 13, color: semantic.amber),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_partialSyncWarning != null) ...[
              Container(
                key: const Key('partial_sync_banner'),
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.amberSoft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: semantic.amber.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.sync_problem_rounded, color: semantic.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _partialSyncWarning!,
                        style: TextStyle(fontSize: 13, color: semantic.amber),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            SectionGroup(
              title: '管理员凭据',
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        key: const Key('admin_username_field'),
                        controller: _userCtrl,
                        autocorrect: false,
                        decoration: const InputDecoration(labelText: '管理员用户名'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('admin_password_field'),
                        controller: _passCtrl,
                        obscureText: _obscure,
                        decoration: InputDecoration(
                          labelText: '新密码（留空不修改）',
                          suffixIcon: IconButton(
                            tooltip: _obscure ? '显示密码' : '隐藏密码',
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('admin_confirm_field'),
                        controller: _confirmCtrl,
                        obscureText: _obscure,
                        decoration: const InputDecoration(labelText: '确认新密码'),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(color: semantic.danger, fontSize: 13),
                        ),
                      ],
                      const SizedBox(height: 18),
                      GlassCapsuleButton(
                        key: const Key('account_save_button'),
                        label: '保存并刷新会话',
                        tone: GlassActionTone.accent,
                        size: GlassCapsuleSize.primary,
                        expand: true,
                        loading: _saving,
                        onPressed: _saving ? null : _submit,
                      ),
                    ],
                  ),
                ),
              ],
            ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
