import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/settings/schedule_settings_screen.dart';
import 'package:substracker_app/features/settings/widgets/time_slot_editor.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _FakeConfigRepo extends ConfigRepository {
  _FakeConfigRepo() : super(_FakeApiClient());

  Map<String, dynamic>? saved;

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    saved = Map<String, dynamic>.from(payload);
    return const ConfigUpdateResult(success: true);
  }
}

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
  test('normalizeTimeSlots dedupes and sorts with minute precision', () {
    expect(
      normalizeTimeSlots(['18:30', '09:05', '18:30', '9:05']),
      ['09:05', '18:30'],
    );
    expect(normalizeTimeSlots(['*']), ['*']);
    expect(normalizeTimeSlots(const []), isEmpty);
  });

  testWidgets('blocks invalid history limit 9 and 1001 and preserves custom timezone',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeConfigRepo();
    final data = BootstrapData(
      version: '3.0.0',
      serverTime: '2026-12-20T00:00:00Z',
      timezone: 'Pacific/Auckland',
      config: const SafeConfig({
        'TIMEZONE': 'Pacific/Auckland',
        'NOTIFICATION_HOURS': ['18:30', '09:05', '09:05'],
        'PAYMENT_HISTORY_LIMIT': 100,
      }),
      categories: const [],
      subscriptions: const [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          configRepositoryProvider.overrideWithValue(repo),
          bootstrapControllerProvider.overrideWith(() => _FakeBootstrap(data)),
          activeSessionStampProvider.overrideWith(
            () => _FixedSessionScope(const SessionStamp(serverId: 's1', epoch: 1)),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const ScheduleSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pacific/Auckland'), findsOneWidget);
    expect(find.text('09:05'), findsOneWidget);
    expect(find.text('18:30'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('history_limit_field')), '9');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 10–1000 之间的整数'), findsOneWidget);
    expect(repo.saved, isNull);

    await tester.enterText(find.byKey(const Key('history_limit_field')), '1001');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 10–1000 之间的整数'), findsOneWidget);
    expect(repo.saved, isNull);

    await tester.enterText(find.byKey(const Key('history_limit_field')), '250');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(repo.saved, isNotNull);
    expect(repo.saved!['TIMEZONE'], 'Pacific/Auckland');
    expect(repo.saved!['NOTIFICATION_HOURS'], ['09:05', '18:30']);
    expect(repo.saved!['PAYMENT_HISTORY_LIMIT'], 250);
  });
}
