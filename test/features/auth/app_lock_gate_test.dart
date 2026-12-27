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
  int calls = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AppLockAuthResult> authenticate(String reason) async {
    calls++;
    if (shouldThrow) throw Exception('boom');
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

void main() {
  testWidgets('AppLockGate hides child on cold start, recovers from exception, and enforces 4s/5s boundary',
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

    // 第一帧与异常后均隐藏订阅内容，且解锁按钮可重试。
    expect(find.text('SubsTracker 已锁定'), findsOneWidget);
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);
    expect(find.text('解锁'), findsOneWidget);

    // 恢复正常认证后重试解锁成功
    fakeBio.shouldThrow = false;
    fakeBio.nextResult = const AppLockAuthResult(AppLockAuthStatus.success);
    await tester.tap(find.text('解锁'));
    await tester.pumpAndSettle();
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);

    // 后台 4 秒：不重锁
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    now = now.add(const Duration(seconds: 4));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('SECRET_SUB_NAME'), findsOneWidget);

    // 后台 5 秒：重新锁定并触发认证
    fakeBio.nextResult =
        const AppLockAuthResult(AppLockAuthStatus.cancelled, message: '已取消');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    now = now.add(const Duration(seconds: 5));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('SubsTracker 已锁定'), findsOneWidget);
    expect(find.text('SECRET_SUB_NAME', skipOffstage: true), findsNothing);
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
}
