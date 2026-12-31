import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_icon.dart';
import 'app_lock_controller.dart';
import 'auth_controller.dart';

const MethodChannel _kDeviceOpsChannel =
    MethodChannel('dev.sqdevs.substracker/device_ops');

/// K0 应用锁与后台隐私遮罩门禁：
/// - 隐私遮罩（_privacyCover）独立于应用锁开关与登录态：inactive / hidden / paused 立即遮盖；
/// - 开启应用锁后，冷启动或后台严格超过 5 秒回到前台自动发起一次系统身份验证，
///   仅在用户取消/失败后展示「重新验证」按钮；
/// - 认证期间暂时 inactive 不作废请求，真正 paused / hidden 则作废旧结果防止泄露；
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
  bool _retryRequired = false;
  bool _pendingRevealOnResume = false;
  String _pendingAuthReason = kAppLockColdStartReason;
  String? _statusMessage;

  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  int _lockEpisode = 0;
  int? _autoAttemptedEpisode;
  int _attemptGen = 0;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycleState =
        WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    if (_lifecycleState == AppLifecycleState.inactive ||
        _lifecycleState == AppLifecycleState.hidden ||
        _lifecycleState == AppLifecycleState.paused) {
      _privacyCover = true;
    }

    final enabled = ref.read(appLockControllerProvider);
    if (enabled) {
      _locked = true;
      _lockEpisode = 1;
      _autoAttemptedEpisode = null;
      _pendingAuthReason = kAppLockColdStartReason;
      _retryRequired = false;
      _syncNativeLocked(true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(appLockLockedProvider.notifier).setLocked(true);
        _maybeAutoUnlock();
      });
    } else {
      _syncNativeLocked(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _syncNativeLocked(bool locked) {
    unawaited(
      _kDeviceOpsChannel
          .invokeMethod<void>('setAppLocked', {'locked': locked})
          .catchError((_) {}),
    );
  }

  void _setLocked(bool value) {
    _locked = value;
    ref.read(appLockLockedProvider.notifier).setLocked(value);
    _syncNativeLocked(value || _loggingOut);
  }

  void _maybeAutoUnlock() {
    if (!mounted || _unlocking || _loggingOut) return;
    final enabled = ref.read(appLockControllerProvider);
    final auth = ref.read(authControllerProvider);
    if (!enabled ||
        auth.status != AuthStatus.authenticated ||
        !_locked ||
        _lifecycleState != AppLifecycleState.resumed ||
        _autoAttemptedEpisode == _lockEpisode) {
      return;
    }
    // Mark BEFORE awaiting so concurrent lifecycle/session callbacks never double-fire.
    _autoAttemptedEpisode = _lockEpisode;
    unawaited(_tryUnlock());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    final enabled = ref.read(appLockControllerProvider);
    final authStatus = ref.read(authControllerProvider).status;
    final authed = authStatus == AuthStatus.authenticated;
    final now = ref.read(appLockClockProvider)();

    if (state == AppLifecycleState.inactive) {
      // Always cover preview immediately; never start 5s timer or cancel in-flight auth prompt.
      if (!_privacyCover) {
        setState(() => _privacyCover = true);
      }
      return;
    }

    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      final invalidatedAuth = _unlocking;
      if (invalidatedAuth) {
        // Truly leaving the app invalidates in-flight authentication so stale success cannot reveal.
        _attemptGen++;
        _unlocking = false;
        _pendingRevealOnResume = false;
        if (enabled && authed) {
          _setLocked(true);
          _retryRequired = false;
          _autoAttemptedEpisode = null;
          _statusMessage = null;
        }
      } else if (enabled && authed && !_locked && _pausedAt == null) {
        _pausedAt = now;
      }
      if (!_privacyCover || invalidatedAuth) {
        setState(() => _privacyCover = true);
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;

      if (_pendingRevealOnResume) {
        _pendingRevealOnResume = false;
        setState(() {
          _privacyCover = false;
          _retryRequired = false;
          _statusMessage = null;
          _setLocked(false);
        });
        return;
      }

      if (!enabled || !authed) {
        if (_privacyCover || (authStatus == AuthStatus.unauthenticated && _locked)) {
          setState(() {
            _privacyCover = false;
            if (authStatus == AuthStatus.unauthenticated && !_loggingOut) {
              _setLocked(false);
              _retryRequired = false;
              _statusMessage = null;
            }
          });
        }
        return;
      }

      final elapsed = pausedAt != null ? now.difference(pausedAt) : Duration.zero;
      if (elapsed > const Duration(seconds: 5)) {
        setState(() {
          _lockEpisode++;
          _autoAttemptedEpisode = null;
          _pendingAuthReason = kAppLockResumeReason;
          _retryRequired = false;
          _statusMessage = null;
          _privacyCover = false;
          _setLocked(true);
        });
        _maybeAutoUnlock();
      } else if (_locked) {
        setState(() => _privacyCover = false);
        _maybeAutoUnlock();
      } else if (_privacyCover) {
        setState(() => _privacyCover = false);
      }
    }
  }

  Future<void> _tryUnlock({String? reason}) async {
    if (_unlocking || _loggingOut || !mounted) return;
    final attemptGen = ++_attemptGen;
    setState(() {
      _unlocking = true;
      _retryRequired = false;
      _statusMessage = null;
    });
    try {
      final result = await ref
          .read(appLockControllerProvider.notifier)
          .authenticateDetailed(reason ?? _pendingAuthReason);
      if (!mounted || attemptGen != _attemptGen) return;
      if (result.isSuccess) {
        if (_lifecycleState == AppLifecycleState.inactive) {
          // Biometric sheet dismissal may briefly keep lifecycle inactive; reveal on resumed.
          setState(() {
            _pendingRevealOnResume = true;
            _retryRequired = false;
            _statusMessage = null;
          });
        } else {
          setState(() {
            _setLocked(false);
            _retryRequired = false;
            _statusMessage = null;
          });
        }
      } else {
        setState(() {
          _retryRequired = true;
          _statusMessage = result.message ?? '验证未通过，请重试';
        });
      }
    } catch (_) {
      if (mounted && attemptGen == _attemptGen) {
        setState(() {
          _retryRequired = true;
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
    _unlocking = false;
    _pendingRevealOnResume = false;
    _syncNativeLocked(true);
    setState(() {
      _loggingOut = true;
      _retryRequired = false;
      _statusMessage = '正在退出并清理本地会话…';
    });
    try {
      await ref.read(authControllerProvider.notifier).logout();
    } finally {
      if (mounted) {
        setState(() {
          _loggingOut = false;
          _setLocked(false);
          _retryRequired = false;
          _statusMessage = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(appLockControllerProvider);
    final auth = ref.watch(authControllerProvider);

    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      if (next.status == AuthStatus.authenticated) {
        if (_locked && ref.read(appLockControllerProvider)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _maybeAutoUnlock();
          });
        }
      } else if (next.status == AuthStatus.unauthenticated &&
          !_loggingOut &&
          !next.isLoggingOut) {
        if (_locked || _retryRequired) {
          setState(() {
            _setLocked(false);
            _retryRequired = false;
            _autoAttemptedEpisode = null;
            _statusMessage = null;
          });
        }
      }
    });

    final authed = auth.status == AuthStatus.authenticated;
    final isLoggingOut = auth.isLoggingOut || _loggingOut;
    final showLock = (enabled && authed && _locked) || isLoggingOut;
    // Keep the privacy curtain visible even while AuthStatus.loading if locked or inactive.
    final showPrivacyOnly = !showLock &&
        (_privacyCover || (enabled && auth.status == AuthStatus.loading && _locked));

    if (!showLock && !showPrivacyOnly) {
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
        if (showPrivacyOnly)
          Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BrandIcon(size: 64),
                  const SizedBox(height: 16),
                  Text(
                    'SubsTracker',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ),
            ),
          )
        else
          Scaffold(
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const BrandIcon(size: 64),
                        const SizedBox(height: 18),
                        Text(
                          isLoggingOut
                              ? '正在安全退出'
                              : (_unlocking || !_retryRequired)
                                  ? '正在验证身份…'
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
                              (isLoggingOut
                                  ? '正在清除当前会话与本机隐私快照'
                                  : (_unlocking || !_retryRequired)
                                      ? '正在唤起系统身份验证'
                                      : '请验证身份以继续访问'),
                          style: TextStyle(
                            fontSize: 13.5,
                            color: _statusMessage != null && !isLoggingOut
                                ? semantic.amber
                                : semantic.secondaryText,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 28),
                        if (isLoggingOut || _unlocking || !_retryRequired)
                          const CircularProgressIndicator(strokeWidth: 2.4)
                        else
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              key: const Key('app_lock_retry_button'),
                              onPressed: () =>
                                  _tryUnlock(reason: kAppLockRetryReason),
                              icon: const Icon(Icons.fingerprint_rounded),
                              label: const Text('重新验证'),
                            ),
                          ),
                        if (!isLoggingOut) ...[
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
      ],
    );
  }
}
