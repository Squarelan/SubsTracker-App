import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _FakeAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-a',
            name: '家庭节点',
            baseUrl: 'https://a.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-a',
          name: '家庭节点',
          baseUrl: 'https://a.example.invalid',
          username: 'admin',
        ),
      );
}

class _FakeBootstrap extends BootstrapController {
  _FakeBootstrap(this._data);
  final BootstrapData _data;

  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);

  @override
  Future<void> refresh() async {}
}

class _ToggleFailConfigRepo extends ConfigRepository {
  _ToggleFailConfigRepo() : super(_FakeApiClient());
  bool failNext = false;
  final List<Map<String, dynamic>> payloads = [];

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    payloads.add(Map<String, dynamic>.from(payload));
    if (failNext) {
      failNext = false;
      throw const ApiException(statusCode: 500, message: '模拟保存失败');
    }
    return const ConfigUpdateResult(success: true);
  }
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  BootstrapData makeData() => const BootstrapData(
        version: '3.1.0',
        serverTime: '2026-12-27T08:00:00Z',
        timezone: 'Asia/Shanghai',
        config: SafeConfig({
          'ENABLED_NOTIFIERS': ['bark'],
          'BARK_SERVER': 'https://api.day.app',
          'BARK_DEVICE_KEY': '',
          'BARK_DEVICE_KEY_CONFIGURED': true,
          'BARK_DEEPLINK_ENABLED': true,
        }),
        categories: [],
        subscriptions: [],
      );

  testWidgets(
      'Script 5: Settings -> Channels -> Bark dirty back (continue/discard) -> failed switch rolls back in place',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final repo = _ToggleFailConfigRepo();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider
            .overrideWith(() => _FakeBootstrap(makeData())),
        configRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to Settings -> scroll slightly -> tap 通知渠道.
    router.go('/settings');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('通知渠道'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('通知渠道'));
    await tester.pumpAndSettle();

    // Summary distinguishes enabled vs configured count.
    expect(
      tester.widget<Text>(find.byKey(const Key('channels_enabled_summary'))).data,
      contains('已启用 1 / 11 · 已配置 1 / 11'),
    );

    // Open Bark detail, edit device key.
    await tester.tap(find.text('Bark（iOS）'));
    await tester.pumpAndSettle();
    final keyField = find.byKey(const Key('field_BARK_DEVICE_KEY'));
    await tester.enterText(keyField, 'new-unsaved-device-key');
    await tester.pumpAndSettle();

    // Tap Back -> dirty confirmation dialog -> tap 继续编辑 preserves input.
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的更改？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('new-unsaved-device-key'), findsOneWidget);

    // Tap Back again -> tap 放弃 returns to channels list.
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃'));
    await tester.pumpAndSettle();
    expect(find.text('通知渠道'), findsWidgets);

    // Toggle Bark switch with simulated failure -> rolls back in place without leaving page.
    repo.failNext = true;
    final barkSwitch = find.byKey(const Key('toggle_bark'));
    expect(tester.widget<Switch>(barkSwitch).value, isTrue);
    await tester.tap(barkSwitch);
    await tester.pumpAndSettle();
    expect(find.textContaining('切换失败，已回滚'), findsOneWidget);
    expect(tester.widget<Switch>(barkSwitch).value, isTrue);
    expect(find.text('通知渠道'), findsWidgets);
  });

  testWidgets('Bark detail clears dirty flag after successful save and keeps footer reachable with keyboard',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final repo = _ToggleFailConfigRepo();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider
            .overrideWith(() => _FakeBootstrap(makeData())),
        configRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    router.go('/settings/channels');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bark（iOS）'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('field_BARK_DEVICE_KEY')),
      'saved-key-123',
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();

    // Save & Test remain clickable above software keyboard.
    final saveBtn = find.byKey(const Key('channel_save_button'));
    expect(tester.getRect(saveBtn).bottom, lessThanOrEqualTo(844 - 280));
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    expect(repo.payloads.last['BARK_DEVICE_KEY'], 'saved-key-123');
    tester.view.viewInsets = FakeViewPadding.zero;

    // Leaving right after save pops cleanly with no dirty dialog.
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的更改？'), findsNothing);
    expect(find.text('通知渠道'), findsWidgets);
  });
}
