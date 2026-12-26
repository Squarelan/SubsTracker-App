import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_icon.dart';
import 'auth_controller.dart';

/// P01 启动与会话恢复页（不渲染任何上一个账号的订阅或仪表盘内容）。
class StartupScreen extends ConsumerStatefulWidget {
  const StartupScreen({super.key});

  @override
  ConsumerState<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends ConsumerState<StartupScreen> {
  Timer? _slowTimer;
  bool _showSlowHint = false;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _showSlowHint = true);
    });
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final semantic = context.semantic;
    final hasError = auth.errorMessage != null && auth.status == AuthStatus.loading;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandIcon(size: 72),
                const SizedBox(height: 18),
                Text(
                  hasError ? '会话恢复遇到问题' : '正在恢复会话',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 12),
                if (hasError) ...[
                  Text(
                    auth.errorMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: semantic.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: () =>
                        ref.read(authControllerProvider.notifier).retryRestore(),
                    child: const Text('重试'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => ref
                        .read(authControllerProvider.notifier)
                        .fallbackToLogin(),
                    child: const Text('返回登录'),
                  ),
                ] else ...[
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                  if (_showSlowHint) ...[
                    const SizedBox(height: 12),
                    Text(
                      '正在读取安全存储，请稍候…',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: semantic.tertiaryText,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
