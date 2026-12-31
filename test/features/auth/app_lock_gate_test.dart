import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/features/auth/app_lock_controller.dart';
import 'package:substracker_app/features/auth/app_lock_gate.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';

class _FakeBiometric implements BiometricAuthAdapter {
  bool shouldThrow = false;
  AppLockAuthResult nextResult =
      const AppLockAuthResult(AppLockAuthStatus.cancelled, message: '已取消解锁');
  Completer<AppLockAuthResult>? pending;
  int calls = 0;
  final List<String> reasons = [];

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AppLockAuthResult> authenticate(String reason) async {
    calls++;
    reasons.add(reason);
    if (shouldThrow) throw Exception('boom');
    if (pending != null) return pending!.future;
    return nextResult;
  }
}

class _FakeTokenStore implements TokenStore {
  AuthSession? session = AuthSession(
    token: 'tok',
    expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
    expiresInSeconds: 30 * 86400,
  );

  @override
  Future<void> clearSession(String serverId) async {
    session = null;
  }

  @override
  Future<AuthSession?> readSession(String serverId) async => session;

  @override
  Future<void> saveSession(String serverId, AuthSession s) async {
    session = s;
  }
}

class _SlowLogoutAuth extends AuthController {
  Completer<void>? logoutGate;

  @override
  Future<void> logout() async {
    state = state.copyWith(isLoggingOut: true);
    if (logoutGate != null) await logoutGate!.future;
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      isLoggingOut: false,
    );
  }
}

class _ControllableAuth extends AuthController {
  AuthState initial;
  _ControllableAuth(this.initial);

  @override
  AuthState build() => initial;

  void emit(AuthState next) => state = next;
}

void main() {
  testWidgets('0-click cold start auto-unlocks on success', (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_biometric_lock_enabled': true,
      'subs_active_server_id_v1': 'srv-1',
      'subs_server_profiles_v1':
          '[{"id":"srv-1","name":"Mock","baseUrl":"https://example.invalid","username":"admin"}]',
    });
    final prefs = await SharedPreferences.getInstance();
    final fakeBio = _FakeBiometric()
      ..nextResult = const AppLockAuthResult(AppLockAuthStatus.success);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(_FakeTokenStore()),
          biometricAuthAdapterProvider.overrideWithValue(fakeBio),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const AppLockGate(
            child: Scaffold(body: Center(child: Text('SECRET_SUB_NAME'))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(fakeBio.calls, 1);
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);
  });

  testWidgets(
      'AppLockGate auto-triggers once, shows retry after cancel/error, and enforces strict >5s boundary',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_biometric_lock_enabled': true,
      'subs_active_server_id_v1': 'srv-1',
      'subs_server_profiles_v1':
          '[{"id":"srv-1","name":"Mock","baseUrl":"https://example.invalid","username":"admin"}]',
    });
    final prefs = await SharedPreferences.getInstance();
    final fakeBio = _FakeBiometric()..shouldThrow = true;
    var now = DateTime(2026, 12, 27, 10, 0, 0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(_FakeTokenStore()),
          biometricAuthAdapterProvider.overrideWithValue(fakeBio),
          appLockClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const AppLockGate(
            child: Scaffold(body: Center(child: Text('SECRET_SUB_NAME'))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 自动验证触发 1 次且失败后不循环，展示「重新验证」
    expect(fakeBio.calls, 1);
    expect(find.text('SubsTracker 已锁定'), findsOneWidget);
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);
    expect(find.byKey(const Key('app_lock_retry_button')), findsOneWidget);
    expect(find.text('重新验证'), findsOneWidget);

    // 恢复正常认证后手动点击「重新验证」解锁成功
    fakeBio.shouldThrow = false;
    fakeBio.nextResult = const AppLockAuthResult(AppLockAuthStatus.success);
    await tester.tap(find.byKey(const Key('app_lock_retry_button')));
    await tester.pumpAndSettle();
    expect(fakeBio.calls, 2);
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);

    // inactive 不启动 5 秒计时器，但立刻遮罩
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);
    now = now.add(const Duration(seconds: 30));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(fakeBio.calls, 2);
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);

    // 后台 4999ms 与 5000ms：不重锁
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    now = now.add(const Duration(milliseconds: 4999));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    now = now.add(const Duration(milliseconds: 5000));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);

    // 后台 5001ms：严格超过 5 秒，重新锁定并自动触发 1 次认证
    fakeBio.nextResult =
        const AppLockAuthResult(AppLockAuthStatus.cancelled, message: '已取消');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    now = now.add(const Duration(milliseconds: 5001));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(fakeBio.calls, 3);
    expect(find.text('SubsTracker 已锁定'), findsOneWidget);
    expect(find.text('重新验证'), findsOneWidget);
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);
  });

  testWidgets('Privacy cover masks background even when lock disabled and unauthenticated',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_biometric_lock_enabled': false,
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(_FakeTokenStore()),
          biometricAuthAdapterProvider.overrideWithValue(_FakeBiometric()),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const AppLockGate(
            child: Scaffold(body: Center(child: Text('LOGIN_PASSWORD_FIELD'))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('LOGIN_PASSWORD_FIELD'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('LOGIN_PASSWORD_FIELD', skipOffstage: true), findsNothing);
    expect(find.text('SubsTracker'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('LOGIN_PASSWORD_FIELD'), findsOneWidget);
  });

  testWidgets('Pausing mid-authentication invalidates stale success and loading preserves lock',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_biometric_lock_enabled': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final pendingCompleter = Completer<AppLockAuthResult>();
    final fakeBio = _FakeBiometric()..pending = pendingCompleter;
    final auth = _ControllableAuth(const AuthState(status: AuthStatus.loading));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(_FakeTokenStore()),
          biometricAuthAdapterProvider.overrideWithValue(fakeBio),
          authControllerProvider.overrideWith(() => auth),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const AppLockGate(
            child: Scaffold(body: Center(child: Text('SECRET_SUB_NAME'))),
          ),
        ),
      ),
    );
    await tester.pump();
    // Loading state MUST keep curtain up and NOT clear lock
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);
    expect(fakeBio.calls, 0);

    // Transition to authenticated -> triggers auto-auth automatically
    auth.emit(
      const AuthState(
        status: AuthStatus.authenticated,
        activeProfile: ServerProfile(
          id: 'srv-1',
          name: 'Mock',
          baseUrl: 'https://example.invalid',
          username: 'admin',
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(fakeBio.calls, 1);

    // Truly pause mid-auth -> late success MUST NOT unlock
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    pendingCompleter.complete(const AppLockAuthResult(AppLockAuthStatus.success));
    await tester.pump();
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);

    // Resuming re-triggers a fresh verification attempt
    fakeBio.pending = null;
    fakeBio.nextResult = const AppLockAuthResult(AppLockAuthStatus.success);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(fakeBio.calls, 2);
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);
  });

  testWidgets('AppLockGate keeps mask visible during slow logout', (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_biometric_lock_enabled': true,
      'subs_active_server_id_v1': 'srv-1',
      'subs_server_profiles_v1':
          '[{"id":"srv-1","name":"Mock","baseUrl":"https://example.invalid","username":"admin"}]',
    });
    final prefs = await SharedPreferences.getInstance();
    final slowAuth = _SlowLogoutAuth()..logoutGate = Completer<void>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(_FakeTokenStore()),
          biometricAuthAdapterProvider.overrideWithValue(_FakeBiometric()),
          authControllerProvider.overrideWith(() => slowAuth),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const AppLockGate(
            child: Scaffold(body: Center(child: Text('SECRET_SUB_NAME'))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('切换账号 / 退出登录'));
    await tester.pump();
    expect(find.text('正在安全退出'), findsOneWidget);
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);

    slowAuth.logoutGate!.complete();
    await tester.pumpAndSettle();
  });

  test('AndroidAuthMessages and enable flow use unified Chinese copy', () async {
    expect(kAndroidAppLockAuthMessages.signInTitle, '身份验证');
    expect(kAndroidAppLockAuthMessages.signInHint, '请验证你的身份');
    expect(kAndroidAppLockAuthMessages.cancelButton, '取消');
    expect(kAndroidAppLockAuthMessages.args, const {
      'biometricHint': '请验证你的身份',
      'cancelButton': '取消',
      'signInTitle': '身份验证',
    });

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fakeBio = _FakeBiometric()
      ..nextResult = const AppLockAuthResult(AppLockAuthStatus.success);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        biometricAuthAdapterProvider.overrideWithValue(fakeBio),
      ],
    );
    addTearDown(container.dispose);

    final err = await container.read(appLockControllerProvider.notifier).setEnabled(true);
    expect(err, isNull);
    expect(fakeBio.reasons, [kAppLockEnableReason]);
  });

  testWidgets('AppLockGate uses unified Chinese reasons for cold start, retry, and >5s resume',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_biometric_lock_enabled': true,
      'subs_active_server_id_v1': 'srv-1',
      'subs_server_profiles_v1':
          '[{"id":"srv-1","name":"Mock","baseUrl":"https://example.invalid","username":"admin"}]',
    });
    final prefs = await SharedPreferences.getInstance();
    final fakeBio = _FakeBiometric()
      ..nextResult = const AppLockAuthResult(
        AppLockAuthStatus.cancelled,
        message: '已取消解锁，点击按钮重试',
      );
    var now = DateTime(2027, 1, 1, 1, 0, 0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(_FakeTokenStore()),
          biometricAuthAdapterProvider.overrideWithValue(fakeBio),
          appLockClockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const AppLockGate(
            child: Scaffold(body: Center(child: Text('SECRET_SUB_NAME'))),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(fakeBio.reasons, [kAppLockColdStartReason]);

    // Manual retry uses kAppLockRetryReason
    fakeBio.nextResult = const AppLockAuthResult(AppLockAuthStatus.success);
    await tester.tap(find.byKey(const Key('app_lock_retry_button')));
    await tester.pumpAndSettle();
    expect(fakeBio.reasons, [kAppLockColdStartReason, kAppLockRetryReason]);
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);

    // Background >5s resume uses kAppLockResumeReason
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    now = now.add(const Duration(seconds: 6));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(fakeBio.reasons, [
      kAppLockColdStartReason,
      kAppLockRetryReason,
      kAppLockResumeReason,
    ]);
  });
}
