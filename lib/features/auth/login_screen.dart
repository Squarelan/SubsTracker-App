import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_icon.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/server_profile.dart';
import 'auth_controller.dart';

/// P02 登录与实例选择页（Miuix 分组表单、限宽 440、选择实例清空密码）。
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  late final TextEditingController _urlController;
  late final TextEditingController _aliasController;
  late final TextEditingController _userController;
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _showAliasField = false;

  @override
  void initState() {
    super.initState();
    final active = ref.read(authControllerProvider).activeProfile;
    _urlController = TextEditingController(text: active?.baseUrl ?? '');
    _aliasController = TextEditingController(text: active?.name ?? '');
    _userController = TextEditingController(text: active?.username ?? 'admin');
    _showAliasField = active?.name.isNotEmpty == true;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _aliasController.dispose();
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _selectProfile(ServerProfile profile) {
    if (ref.read(authControllerProvider).isSubmitting) return;
    HapticFeedback.selectionClick();
    setState(() {
      _urlController.text = profile.baseUrl;
      _aliasController.text = profile.name;
      _userController.text = profile.username;
      _passwordController.clear();
      _showAliasField = profile.name.isNotEmpty;
    });
  }

  Future<void> _submit() async {
    final auth = ref.read(authControllerProvider);
    if (auth.isSubmitting) return;
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();
    await ref.read(authControllerProvider.notifier).login(
          baseUrl: _urlController.text,
          username: _userController.text,
          password: _passwordController.text,
          alias: _aliasController.text,
        );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final semantic = context.semantic;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandIcon(size: 64)),
                  const SizedBox(height: 16),
                  Text(
                    '登录 SubsTracker',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '连接你的自托管实例，数据仅保存在本机与服务端之间',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: semantic.secondaryText,
                    ),
                  ),
                  if (auth.profiles.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: auth.profiles.map((p) {
                          final selected =
                              _urlController.text.trim() == p.baseUrl &&
                                  _userController.text.trim() == p.username;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(
                                p.name.isNotEmpty ? p.name : p.baseUrl,
                              ),
                              selected: selected,
                              onSelected: auth.isSubmitting
                                  ? null
                                  : (_) => _selectProfile(p),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SectionGroup(
                    padding: const EdgeInsets.all(18),
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _urlController,
                            enabled: !auth.isSubmitting,
                            keyboardType: TextInputType.url,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: '服务器地址',
                              hintText: 'https://sub.example.com',
                              prefixIcon: Icon(Icons.dns_outlined, size: 20),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_showAliasField) ...[
                            TextField(
                              controller: _aliasController,
                              enabled: !auth.isSubmitting,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: '实例备注（可选）',
                                hintText: '例如：主力生产 / 测试服',
                                prefixIcon:
                                    Icon(Icons.label_outline_rounded, size: 20),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ] else ...[
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: auth.isSubmitting
                                    ? null
                                    : () =>
                                        setState(() => _showAliasField = true),
                                icon: const Icon(Icons.add_rounded, size: 16),
                                label: const Text('添加实例备注'),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                          ],
                          TextField(
                            controller: _userController,
                            enabled: !auth.isSubmitting,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              labelText: '管理员用户名',
                              prefixIcon:
                                  Icon(Icons.person_outline_rounded, size: 20),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _passwordController,
                            enabled: !auth.isSubmitting,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: '密码',
                              prefixIcon: const Icon(Icons.lock_outline_rounded,
                                  size: 20),
                              suffixIcon: IconButton(
                                tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 20,
                                ),
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                              ),
                            ),
                          ),
                          if (auth.errorMessage != null) ...[
                            const SizedBox(height: 14),
                            Semantics(
                              liveRegion: true,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: semantic.dangerSoft,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color:
                                        semantic.danger.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.error_outline_rounded,
                                      color: semantic.danger,
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        auth.errorMessage!,
                                        style: TextStyle(
                                          color: semantic.danger,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: auth.isSubmitting ? null : _submit,
                            child: auth.isSubmitting
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text('登录并同步'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
