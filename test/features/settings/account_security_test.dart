import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/settings/account_security_screen.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _FakeConfigRepository extends ConfigRepository {
  _FakeConfigRepository() : super(_FakeApiClient());

  Map<String, dynamic>? lastPayload;
  int callCount = 0;

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    callCount++;
    lastPayload = Map<String, dynamic>.from(payload);
    return const ConfigUpdateResult(success: true);
  }
}

class _FixedSessionScope extends SessionScopeController {
  _FixedSessionScope(this._stamp);

  final SessionStamp? _stamp;

  @override
  SessionStamp? build() => _stamp;
}

class _FakeBootstrap extends BootstrapController {
  @override
  BootstrapViewState build() => const BootstrapViewState();

  @override
  Future<void> refresh() async {}
}

class _FakeAuth extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);

  @override
  Future<void> updateActiveProfileUsername(String username) async {}
}

void main() {
  testWidgets('blank password omits ADMIN_PASSWORD from update payload',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeConfigRepository();
    const stamp = SessionStamp(serverId: 'srv-1', epoch: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          configRepositoryProvider.overrideWithValue(repo),
          authControllerProvider.overrideWith(_FakeAuth.new),
          bootstrapControllerProvider.overrideWith(_FakeBootstrap.new),
          activeSessionStampProvider.overrideWith(
            () => _FixedSessionScope(stamp),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const AccountSecurityScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('admin_username_field')),
      'new_admin',
    );
    await tester.tap(find.byKey(const Key('account_save_button')));
    await tester.pumpAndSettle();

    expect(repo.lastPayload, isNotNull);
    expect(repo.lastPayload!['ADMIN_USERNAME'], 'new_admin');
    expect(repo.lastPayload!.containsKey('ADMIN_PASSWORD'), isFalse);
  });

  testWidgets('password mismatch blocks submit and shows inline error',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeConfigRepository();
    const stamp = SessionStamp(serverId: 'srv-1', epoch: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          configRepositoryProvider.overrideWithValue(repo),
          authControllerProvider.overrideWith(_FakeAuth.new),
          bootstrapControllerProvider.overrideWith(_FakeBootstrap.new),
          activeSessionStampProvider.overrideWith(
            () => _FixedSessionScope(stamp),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const AccountSecurityScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('admin_password_field')),
      'secret-1',
    );
    await tester.enterText(
      find.byKey(const Key('admin_confirm_field')),
      'secret-2',
    );
    await tester.tap(find.byKey(const Key('account_save_button')));
    await tester.pumpAndSettle();

    expect(find.text('两次输入的密码不一致'), findsOneWidget);
    expect(repo.callCount, 0);
  });
}
