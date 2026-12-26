import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_icon.dart';
import '../../core/widgets/liquid_glass.dart';
import 'app_lock_controller.dart';
import 'auth_controller.dart';

/// X01 应用锁与隐私遮罩门禁：
/// - 冷启动或后台达 5 秒后阻断子树触摸、焦点与语义树，第一帧绝不露出订阅内容；
/// - 认证异常/取消/锁定均在 `finally` 中恢复可操作按钮，防止重入或卡死；
/// - 退出登录期间持续保留遮罩直到本地会话完全切换为 unauthenticated。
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
  bool _loggingOut = false;
  bool _privacyCover = false;
  String? _statusMessage;
  int _attemptGen = 0;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final enabled = ref.read(appLockControllerProvider);
    if (enabled) {
      _locked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(appLockLockedProvider.notifier).setLocked(true);
        _tryUnlock();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _setLocked(bool value) {
    _locked = value;
    ref.read(appLockLockedProvider.notifier).setLocked(value);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final enabled = ref.read(appLockControllerProvider);
    final authed =
        ref.read(authControllerProvider).status == AuthStatus.authenticated;
    final now = ref.read(appLockClockProvider)();

    if (!enabled || !authed) {
      if (_locked || _privacyCover) {
        setState(() {
          _setLocked(false);
          _privacyCover = false;
          _statusMessage = null;
        });
      }
      return;
    }

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _pausedAt ??= now;
      if (!_privacyCover) {
        setState(() => _privacyCover = true);
      }
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      final elapsed = pausedAt != null ? now.difference(pausedAt) : Duration.zero;
      if (elapsed >= const Duration(seconds: 5)) {
        setState(() {
          _setLocked(true);
          _privacyCover = false;
          _statusMessage = null;
        });
        _tryUnlock();
      } else if (_privacyCover) {
        setState(() => _privacyCover = false);
      }
    }
  }

  Future<void> _tryUnlock() async {
    if (_unlocking || _loggingOut || !mounted) return;
    final attemptGen = ++_attemptGen;
    setState(() {
      _unlocking = true;
      _statusMessage = null;
    });
    try {
      final result = await ref
          .read(appLockControllerProvider.notifier)
          .authenticateDetailed('解锁 SubsTracker');
      if (!mounted || attemptGen != _attemptGen) return;
      if (result.isSuccess) {
        setState(() {
          _setLocked(false);
          _statusMessage = null;
        });
      } else {
        setState(() {
          _statusMessage = result.message ?? '验证未通过，请重试';
        });
      }
    } catch (_) {
      if (mounted && attemptGen == _attemptGen) {
        setState(() {
          _statusMessage = '身份验证异常，请重试';
        });
      }
    } finally {
      if (mounted && attemptGen == _attemptGen) {
        setState(() => _unlocking = false);
      }
    }
  }

  Future<void> _logoutFromLock() async {
    if (_loggingOut) return;
    _attemptGen++;
    setState(() {
      _loggingOut = true;
      _statusMessage = '正在退出并清理本地会话…';
    });
    try {
      await ref.read(authControllerProvider.notifier).logout();
    } finally {
      if (mounted) {
        setState(() {
          _loggingOut = false;
          _setLocked(false);
          _privacyCover = false;
          _statusMessage = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(appLockControllerProvider);
    final auth = ref.watch(authControllerProvider);
    final authed = auth.status == AuthStatus.authenticated;
    final showMask =
        (enabled && authed && (_locked || _privacyCover)) || auth.isLoggingOut || _loggingOut;

    if (!showMask) {
      return widget.child;
    }

    final semantic = context.semantic;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 彻底隔离子树触摸、焦点、语义与绘制
        Offstage(
          offstage: true,
          child: IgnorePointer(
            ignoring: true,
            child: ExcludeSemantics(
              excluding: true,
              child: FocusScope(
                canRequestFocus: false,
                child: widget.child,
              ),
            ),
          ),
        ),
        Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: LiquidGlassSurface(
                    borderRadius: 28,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 34,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BrandIcon(size: 56),
                        const SizedBox(height: 16),
                        Text(
                          (auth.isLoggingOut || _loggingOut)
                              ? '正在安全退出'
                              : 'SubsTracker 已锁定',
                          style:
                              Theme.of(context).textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _statusMessage ??
                              ((auth.isLoggingOut || _loggingOut)
                                  ? '正在清除当前会话与本机隐私快照'
                                  : '使用 Face ID 或指纹继续访问'),
                          style: TextStyle(
                            fontSize: 13.5,
                            color: _statusMessage != null && !_loggingOut
                                ? semantic.amber
                                : semantic.secondaryText,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        if (auth.isLoggingOut || _loggingOut)
                          const CircularProgressIndicator(strokeWidth: 2.4)
                        else if (!_privacyCover || _locked) ...[
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _unlocking ? null : _tryUnlock,
                              icon: const Icon(Icons.fingerprint_rounded),
                              label: Text(_unlocking ? '验证中…' : '解锁'),
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: _logoutFromLock,
                            child: Text(
                              '切换账号 / 退出登录',
                              style: TextStyle(color: semantic.danger),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
