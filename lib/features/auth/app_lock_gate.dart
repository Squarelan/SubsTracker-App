import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/liquid_glass.dart';
import 'app_lock_controller.dart';
import 'auth_controller.dart';

/// 应用锁门禁：仅在已登录且用户主动开启生物识别锁时生效。
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  bool _locked = false;
  bool _unlocking = false;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final enabled = ref.read(appLockControllerProvider);
    if (enabled) {
      _locked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryUnlock());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final enabled = ref.read(appLockControllerProvider);
    final authed =
        ref.read(authControllerProvider).status == AuthStatus.authenticated;
    if (!enabled || !authed) {
      if (_locked) setState(() => _locked = false);
      return;
    }

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (pausedAt != null &&
          DateTime.now().difference(pausedAt) >= const Duration(seconds: 5)) {
        setState(() => _locked = true);
        _tryUnlock();
      }
    }
  }

  Future<void> _tryUnlock() async {
    if (_unlocking || !mounted) return;
    setState(() => _unlocking = true);
    final ok = await ref
        .read(appLockControllerProvider.notifier)
        .authenticate('解锁 SubsTracker');
    if (mounted) {
      setState(() {
        _unlocking = false;
        if (ok) _locked = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(appLockControllerProvider);
    final authed =
        ref.watch(authControllerProvider).status == AuthStatus.authenticated;

    if (!enabled || !authed || !_locked) {
      return widget.child;
    }

    final semantic = context.semantic;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: LiquidGlassSurface(
              borderRadius: 28,
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 34),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 54,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'SubsTracker 已锁定',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '使用 Face ID 或指纹继续访问',
                    style: TextStyle(color: semantic.tertiaryText),
                  ),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    onPressed: _unlocking ? null : _tryUnlock,
                    icon: const Icon(Icons.fingerprint_rounded),
                    label: Text(_unlocking ? '验证中...' : '解锁'),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () {
                      setState(() => _locked = false);
                      ref.read(authControllerProvider.notifier).logout();
                    },
                    child: Text(
                      '切换账号 / 退出登录',
                      style: TextStyle(color: semantic.danger),
                    ),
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
