import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/auth_controller.dart';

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
      setState(() => _error = '用户名不能为空');
      return;
    }
    if (password.isNotEmpty && password != confirm) {
      setState(() => _error = '两次输入的密码不一致');
      return;
    }
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await repo.updateConfig({
        'ADMIN_USERNAME': username,
        if (password.isNotEmpty) 'ADMIN_PASSWORD': password,
      });
      await ref
          .read(authControllerProvider.notifier)
          .updateActiveProfileUsername(username);
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      _passCtrl.clear();
      _confirmCtrl.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.rotatedSession != null
                ? '管理员凭据已更新，当前会话已自动无感续签'
                : '管理员信息已更新',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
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

    return Scaffold(
      appBar: AppBar(title: const Text('账号与密码')),
      body: AdaptiveContentFrame(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
          children: [
          if (isDefault) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: semantic.amberSoft,
                borderRadius: BorderRadius.circular(12),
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
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _userCtrl,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: '管理员用户名'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _passCtrl,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: '新密码（留空不修改）',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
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
                  FilledButton(
                    onPressed: _saving ? null : _submit,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('保存并刷新会话'),
                  ),
                ],
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}
