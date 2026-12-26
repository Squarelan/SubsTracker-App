import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/subscription_workspace.dart';

class _FakeBootstrap extends BootstrapController {
  _FakeBootstrap(this._data);
  final BootstrapData _data;

  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);

  @override
  Future<void> refresh() async {}
}

class _FixedSessionScope extends SessionScopeController {
  _FixedSessionScope(this._stamp);
  final SessionStamp? _stamp;

  @override
  SessionStamp? build() => _stamp;
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  BootstrapData sampleData() {
    final soon =
        DateTime.now().toUtc().add(const Duration(days: 3)).toIso8601String();
    return BootstrapData(
      version: '3.0.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({}),
      categories: const [],
      subscriptions: [
        Subscription(
          id: 'sub-1',
          name: 'Workspace Alpha',
          expiryDate: soon,
          amount: 30,
          currency: 'CNY',
          isActive: true,
        ),
      ],
    );
  }

  testWidgets('narrow viewport renders single-pane list without detail placeholder',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bootstrapControllerProvider
              .overrideWith(() => _FakeBootstrap(sampleData())),
          activeSessionStampProvider.overrideWith(
            () => _FixedSessionScope(const SessionStamp(serverId: 's1', epoch: 1)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const SubscriptionWorkspace(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Workspace Alpha'), findsOneWidget);
    expect(find.text('选择一条订阅查看详情'), findsNothing);
  });

  testWidgets('wide viewport shows master-detail workspace side by side',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bootstrapControllerProvider
              .overrideWith(() => _FakeBootstrap(sampleData())),
          activeSessionStampProvider.overrideWith(
            () => _FixedSessionScope(const SessionStamp(serverId: 's1', epoch: 1)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const SubscriptionWorkspace(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Workspace Alpha'), findsOneWidget);
    expect(find.text('选择一条订阅查看详情'), findsOneWidget);
  });
}
