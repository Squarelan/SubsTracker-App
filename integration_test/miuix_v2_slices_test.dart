import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/glass_action.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _MockAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-demo',
            name: '家庭节点',
            baseUrl: 'https://demo.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-demo',
          name: '家庭节点',
          baseUrl: 'https://demo.example.invalid',
          username: 'admin',
        ),
      );
}

class _LiveBootstrap extends BootstrapController {
  _LiveBootstrap(this._data);
  BootstrapData _data;

  void updateSubs(List<Subscription> subs) {
    _data = BootstrapData(
      version: _data.version,
      serverTime: _data.serverTime,
      timezone: _data.timezone,
      config: _data.config,
      categories: _data.categories,
      subscriptions: subs,
    );
    state = BootstrapViewState(
      data: _data,
      lastSyncedAt: DateTime(2026, 12, 27, 8, 30),
    );
  }

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: _data,
        lastSyncedAt: DateTime(2026, 12, 27, 8, 30),
      );

  @override
  Future<void> refresh() async {
    state = BootstrapViewState(
      data: _data,
      lastSyncedAt: DateTime(2026, 12, 27, 8, 30),
    );
  }
}

class _MockDashboard extends DashboardController {
  @override
  DashboardViewState build() => const DashboardViewState();

  @override
  Future<void> refresh() async {}
}

class _MockSubRepo extends SubscriptionRepository {
  _MockSubRepo(this.subs, this.onUpdated) : super(_FakeApiClient());
  final Map<String, Subscription> subs;
  final VoidCallback onUpdated;
  int renewCalls = 0;

  @override
  Future<Subscription> getById(String id) async => subs[id]!;

  @override
  Future<List<ReminderRule>> getReminders(String subId) async =>
      subs[subId]?.reminderRules ?? const [];

  @override
  Future<Subscription> renew(
    String id, {
    String? paymentDate,
    double? amount,
    int periodMultiplier = 1,
    String? note,
  }) async {
    renewCalls++;
    final s = subs[id]!;
    final nextExp =
        DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String();
    final updated = Subscription(
      id: s.id,
      name: s.name,
      category: s.category,
      expiryDate: nextExp,
      amount: s.amount,
      currency: s.currency,
      periodValue: s.periodValue,
      periodUnit: s.periodUnit,
      isActive: true,
    );
    subs[id] = updated;
    onUpdated();
    return updated;
  }
}

class _MockConfigRepo extends ConfigRepository {
  _MockConfigRepo() : super(_FakeApiClient());
  bool failNext = false;

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    if (failNext) {
      failNext = false;
      throw const ApiException(statusCode: 500, message: '模拟保存失败');
    }
    return const ConfigUpdateResult(success: true);
  }
}

Future<void> _pause(WidgetTester tester, [int ms = 700]) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
  } catch (_) {
    await tester.pump();
  }
  await Future<void>.delayed(Duration(milliseconds: ms));
  await tester.pump();
}

List<Subscription> _fortyDemoSubs() {
  final now = DateTime.now().toUtc();
  return [
    for (var i = 1; i <= 40; i++)
      Subscription(
        id: 'sub-$i',
        name: i == 3 || i == 20 ? '云盘节点 $i' : '订阅服务 $i',
        category: i % 3 == 0 ? '云服务' : (i % 3 == 1 ? '流媒体' : 'AI工具'),
        expiryDate: now.add(Duration(days: i == 3 ? 2 : i + 1)).toIso8601String(),
        amount: 12.0 + i,
        currency: 'CNY',
        isActive: true,
      ),
  ];
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('slice1_subscriptions_flow', (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': true});
    final prefs = await SharedPreferences.getInstance();
    final subs = _fortyDemoSubs();
    final subMap = {for (final s in subs) s.id: s};
    final bootstrap = _LiveBootstrap(
      BootstrapData(
        version: '3.1.0',
        serverTime: DateTime.now().toUtc().toIso8601String(),
        timezone: 'Asia/Shanghai',
        config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
        categories: const ['云服务', '流媒体', 'AI工具'],
        subscriptions: subs,
      ),
    );
    final repo = _MockSubRepo(
      subMap,
      () => bootstrap.updateSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_MockAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_MockDashboard.new),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-demo');

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          routerConfig: router,
        ),
      ),
    );
    await _pause(tester, 900);

    // 1. Scroll down to collapse header smoothly
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -600));
    await _pause(tester, 700);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -600));
    await _pause(tester, 800);
    expect(find.byKey(const Key('compact_search_button')), findsOneWidget);
    await binding.convertFlutterSurfaceToImage();
    await tester.pump();
    await binding.takeScreenshot('S01-scrolled');

    // 2. Enter search via compact icon button
    await tester.tap(find.byKey(const Key('compact_search_button')));
    await _pause(tester, 800);
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      '云',
    );
    await _pause(tester, 900);
    expect(find.byKey(const Key('subscriptions_search_field')), findsOneWidget);
    await tester.pump();
    await binding.takeScreenshot('S02-search');

    // 3. Open filter sheet, select category, cancel keeps query '云'
    await tester.tap(find.byTooltip('筛选与排序'));
    await _pause(tester, 800);
    await tester.tap(find.widgetWithText(ChoiceChip, '流媒体'));
    await _pause(tester, 700);
    await tester.tap(find.widgetWithText(GlassCapsuleButton, '取消'));
    await _pause(tester, 800);

    // 4. Cancel search to restore original anchor position
    await tester.tap(find.byKey(const Key('search_cancel_button')));
    await _pause(tester, 900);

    // 5. Enter due7 drilldown, open 云盘节点 3, renew once, return with feedback
    router.go('/subscriptions?quick=due7');
    await _pause(tester, 900);
    await tester.tap(find.text('云盘节点 3'));
    await _pause(tester, 900);
    await tester.tap(find.byKey(const Key('detail_renew_button')));
    await _pause(tester, 900);
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await _pause(tester, 900);
    expect(repo.renewCalls, 1);

    await tester.tap(find.byTooltip('返回'));
    await _pause(tester, 1100);
    expect(find.textContaining('已移出临期列表'), findsOneWidget);
  });

  testWidgets('slice2_settings_bark_flow', (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': true});
    final prefs = await SharedPreferences.getInstance();
    final configRepo = _MockConfigRepo();
    final bootstrap = _LiveBootstrap(
      const BootstrapData(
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
      ),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_MockAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_MockDashboard.new),
        configRepositoryProvider.overrideWithValue(configRepo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-demo');

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          routerConfig: router,
        ),
      ),
    );
    await _pause(tester, 700);

    // 1. Go to Settings and scroll slightly so collapsing header animates
    router.go('/settings');
    await _pause(tester, 800);
    await tester.scrollUntilVisible(
      find.text('通知渠道'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await _pause(tester, 800);

    // 2. Open Channels -> Bark detail
    await tester.tap(find.text('通知渠道'));
    await _pause(tester, 900);
    await tester.tap(find.text('Bark（iOS）'));
    await _pause(tester, 900);

    // 3. Edit device key -> Back -> Continue editing preserves value
    await tester.enterText(
      find.byKey(const Key('field_BARK_DEVICE_KEY')),
      'unsaved-bark-demo-key',
    );
    await _pause(tester, 800);
    await tester.tap(find.byTooltip('返回'));
    await _pause(tester, 900);
    expect(find.text('放弃未保存的更改？'), findsOneWidget);
    await tester.tap(find.text('继续编辑'));
    await _pause(tester, 800);
    expect(find.text('unsaved-bark-demo-key'), findsOneWidget);

    // 4. Back again -> Discard -> return to Channels list
    await tester.tap(find.byTooltip('返回'));
    await _pause(tester, 800);
    await tester.tap(find.text('放弃'));
    await _pause(tester, 900);

    // 5. Toggle Bark switch with simulated failure -> rolls back in place
    configRepo.failNext = true;
    final barkSwitch = find.byKey(const Key('toggle_bark'));
    await tester.tap(barkSwitch);
    await _pause(tester, 1200);
    expect(find.textContaining('切换失败，已回滚'), findsOneWidget);
    expect(tester.widget<Switch>(barkSwitch).value, isTrue);
  });
}
