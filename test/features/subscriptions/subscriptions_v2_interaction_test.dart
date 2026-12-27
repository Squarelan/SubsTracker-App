import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';
import 'package:substracker_app/features/subscriptions/subscription_workspace.dart';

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

class _LiveBootstrap extends BootstrapController {
  _LiveBootstrap(this._data);
  BootstrapData _data;

  void setSubs(List<Subscription> subs) {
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

class _LiveDashboard extends DashboardController {
  @override
  DashboardViewState build() => const DashboardViewState();

  @override
  Future<void> refresh() async {}
}

class _FakeSubRepo extends SubscriptionRepository {
  _FakeSubRepo(this.subs, this.onUpdated) : super(_FakeApiClient());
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

BootstrapData _makeData(List<Subscription> subs) => BootstrapData(
      version: '3.1.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
      categories: const ['云服务', '流媒体', 'AI工具'],
      subscriptions: subs,
    );

List<Subscription> _fortySubs() {
  final now = DateTime.now().toUtc();
  return [
    for (var i = 1; i <= 40; i++)
      Subscription(
        id: 'sub-$i',
        name: i == 3 || i == 20 ? '云盘节点 $i' : '订阅服务 $i',
        category: i % 3 == 0 ? '云服务' : (i % 3 == 1 ? '流媒体' : 'AI工具'),
        expiryDate: now.add(Duration(days: i == 3 ? 2 : i + 1)).toIso8601String(),
        amount: 10.0 + i,
        currency: 'CNY',
        isActive: true,
      ),
  ];
}

class _DistantSubscription extends Subscription {
  _DistantSubscription(this.onRead)
      : super(id: 'distant', name: '远期订阅', expiryDate: '2099-12-10T00:00:00Z');

  final VoidCallback onRead;

  @override
  DateTime? get parsedExpiryDate {
    onRead();
    return super.parsedExpiryDate;
  }
}

void main() {
  setUpAll(ensureTimeZonesInitialized);
  testWidgets('滚动位置变化不重新解析屏幕外的远期订阅', (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    var reads = 0;
    final subs = _fortySubs()..add(_DistantSubscription(() => reads++));
    final subMap = {for (final s in subs) s.id: s};
    final bootstrap = _LiveBootstrap(_makeData(subs));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_LiveDashboard.new),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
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
    expect(reads, greaterThan(0));
    final before = reads;
    final controller = container.read(subscriptionWorkspaceControllerProvider.notifier);
    for (final offset in [10.0, 20.0, 30.0, 40.0]) {
      controller.setScrollOffset(offset);
      await tester.pump();
    }
    expect(container.read(subscriptionWorkspaceControllerProvider).scrollOffset, 40.0);
    expect(reads - before, 0);
  });
  testWidgets('V2 back closes phone search before leaving the list', (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final subs = _fortySubs();
    final subMap = {for (final s in subs) s.id: s};
    final bootstrap = _LiveBootstrap(_makeData(subs));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_LiveDashboard.new),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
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
    final field = find.byKey(const Key('subscriptions_search_field'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, '云盘');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(container.read(subscriptionWorkspaceControllerProvider).isSearching, isFalse);
    expect(find.byType(FloatingLiquidBottomBar), findsOneWidget);
  });
  testWidgets('V2 search result -> renew -> return to original query', (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final subs = _fortySubs();
    final subMap = {for (final s in subs) s.id: s};
    final bootstrap = _LiveBootstrap(_makeData(subs));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_LiveDashboard.new),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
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
    final field = find.byKey(const Key('subscriptions_search_field'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, '云盘');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('筛选与排序'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '云服务'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('应用筛选'));
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.text('云盘节点 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(GlassCapsuleButton, '续订'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(repo.renewCalls, 1);
    final state = container.read(subscriptionWorkspaceControllerProvider);
    expect(state.searchQuery, '云盘');
    expect(state.filter.category,'云服务');
    expect(state.isSearching, isFalse);
    expect(find.text('云盘节点 3'), findsOneWidget);
    expect(find.text('云盘节点 20'), findsNothing);
    expect(find.byType(FloatingLiquidBottomBar), findsOneWidget);
  });

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'Script 1 (${brightness.name}): collapse -> search -> filter cancel keeps query -> cancel search restores anchor <=4px',
      (tester) async {
        SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
        final prefs = await SharedPreferences.getInstance();
        final subs = _fortySubs();
        final bootstrap = _LiveBootstrap(_makeData(subs));
        final repo = _FakeSubRepo(
          {for (final s in subs) s.id: s},
          () => bootstrap.setSubs(subs),
        );

        final container = ProviderContainer(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authControllerProvider.overrideWith(_FakeAuth.new),
            bootstrapControllerProvider.overrideWith(() => bootstrap),
            dashboardControllerProvider.overrideWith(_LiveDashboard.new),
            subscriptionRepositoryProvider.overrideWithValue(repo),
            sessionEffectsHandlerProvider
                .overrideWith(buildSessionEffectsHandler),
          ],
        );
        addTearDown(container.dispose);
        container.read(activeSessionStampProvider.notifier).activate('srv-a');

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: AppTheme.build(
                preset: AppThemePreset.vercelBlack,
                brightness: brightness,
              ),
              routerConfig: container.read(appRouterProvider),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll to roughly item 20 so header collapses to 20sp compact mode.
        final scrollCtrl =
            tester.state<ScrollableState>(find.byType(Scrollable).first);
        final targetJump = (scrollCtrl.position.maxScrollExtent * 0.48)
            .clamp(400.0, scrollCtrl.position.maxScrollExtent);
        scrollCtrl.position.jumpTo(targetJump);
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(find.text('订阅').first).style?.fontSize,
          20.0,
        );
        expect(find.byKey(const Key('compact_search_button')), findsOneWidget);

        final beforeOffset =
            tester.state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .pixels;

        // Enter search via compact search icon -> bottom bar hides.
        await tester.tap(find.byKey(const Key('compact_search_button')));
        await tester.pumpAndSettle();
        expect(find.byType(FloatingLiquidBottomBar), findsNothing);

        // Type '云' -> open filter sheet -> pick category -> cancel keeps '云'.
        await tester.enterText(
          find.byKey(const Key('subscriptions_search_field')),
          '云',
        );
        await tester.pumpAndSettle();
        expect(find.text('云盘节点 3'), findsOneWidget);
        expect(find.text('云盘节点 20'), findsOneWidget);

        await tester.tap(find.byTooltip('筛选与排序'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, '流媒体'));
        await tester.pumpAndSettle();
        expect(find.textContaining('应用筛选（0）'), findsOneWidget);
        await tester.tap(find.widgetWithText(GlassCapsuleButton, '取消'));
        await tester.pumpAndSettle();

        expect(
          container.read(subscriptionWorkspaceControllerProvider).searchDraft,
          '云',
        );
        expect(
          container.read(subscriptionWorkspaceControllerProvider).filter.category,
          isNull,
        );

        // Cancel search -> restores anchor scroll within <= 4px & shows bottom bar.
        await tester.tap(find.byKey(const Key('search_cancel_button')));
        await tester.pumpAndSettle();
        expect(find.byType(FloatingLiquidBottomBar), findsOneWidget);
        final afterOffset =
            tester.state<ScrollableState>(find.byType(Scrollable).first)
                .position
                .pixels;
        expect((afterOffset - beforeOffset).abs(), lessThanOrEqualTo(4.0));
      },
    );
  }

  testWidgets(
      'Script 2: submit search -> renew leaving due7 shows feedback -> empty filter & empty repo actions',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final subs = _fortySubs();
    final subMap = {for (final s in subs) s.id: s};
    final bootstrap = _LiveBootstrap(_makeData(subs));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_LiveDashboard.new),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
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

    // Enter due7 drilldown, open 云盘节点 3, renew once -> feedback on return.
    router.go('/subscriptions?quick=due7');
    await tester.pumpAndSettle();
    await tester.tap(find.text('云盘节点 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(GlassCapsuleButton, '续订'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await tester.pumpAndSettle();
    expect(repo.renewCalls, 1);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已移出临期列表'), findsOneWidget);

    // Search producing empty result shows '清除筛选'.
    await tester.tap(find.byKey(const Key('subscriptions_search_field')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      'NONEXISTENT_XYZ',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('清除筛选'), findsOneWidget);
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();

    // Empty database shows '新建订阅'.
    bootstrap.setSubs(const []);
    await tester.pumpAndSettle();
    expect(find.text('还没有订阅'), findsOneWidget);
    expect(find.text('新建订阅'), findsOneWidget);
  });

  testWidgets(
      'Script 3: short landscape 844x390 starts compact, last row clears bar, renew footer reachable with keyboard',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final subs = _fortySubs().take(8).toList();
    final subMap = {for (final s in subs) s.id: s};
    final bootstrap = _LiveBootstrap(_makeData(subs));
    final repo = _FakeSubRepo(subMap, () => bootstrap.setSubs(subs));

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_LiveDashboard.new),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          routerConfig: container.read(appRouterProvider),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Immediately compact header in short landscape.
    expect(tester.widget<Text>(find.text('订阅').first).style?.fontSize, 20.0);

    final scrollState =
        tester.state<ScrollableState>(find.byType(Scrollable).first);
    scrollState.position.jumpTo(scrollState.position.maxScrollExtent);
    await tester.pumpAndSettle();

    final lastRowRect = tester.getRect(find.text('订阅服务 8'));
    final barRect = tester.getRect(find.byType(FloatingLiquidBottomBar));
    expect(lastRowRect.bottom, lessThan(barRect.top));

    await tester.tap(find.byTooltip('订阅服务 8 更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('续订'));
    await tester.pumpAndSettle();

    // Simulate IME open on short landscape: confirm/cancel stay reachable.
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('renew_confirm_button')), findsOneWidget);
    expect(find.widgetWithText(GlassCapsuleButton, '取消'), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.viewInsets = FakeViewPadding.zero;
  });

  testWidgets(
      'Script 6: 1.5x font scale with reduced motion renders browse & search cleanly without overflow',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': true});
    final prefs = await SharedPreferences.getInstance();
    final subs = _fortySubs().take(6).toList();
    final bootstrap = _LiveBootstrap(_makeData(subs));

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.5),
              disableAnimations: true,
            ),
            child: child!,
          ),
          routerConfig: container.read(appRouterProvider),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('subscriptions_search_field')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('search_cancel_button')), findsOneWidget);
  });

  testWidgets(
      'Script 4: wide 1280x800 same-name cross-currency selection, no stacked history, resize round-trip, clear filter',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();
    final subs = [
      Subscription(
        id: 'sub-cny',
        name: 'Cloud Storage',
        category: '云服务',
        expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
        amount: 68,
        currency: 'CNY',
        isActive: true,
      ),
      Subscription(
        id: 'sub-usd',
        name: 'Cloud Storage',
        category: '云服务',
        expiryDate: now.add(const Duration(days: 5)).toIso8601String(),
        amount: 12,
        currency: 'USD',
        isActive: true,
      ),
      Subscription(
        id: 'sub-other',
        name: 'Music Plus',
        category: '流媒体',
        expiryDate: now.add(const Duration(days: 12)).toIso8601String(),
        amount: 18,
        currency: 'CNY',
        isActive: true,
      ),
    ];
    final subMap = {for (final s in subs) s.id: s};
    final bootstrap = _LiveBootstrap(_makeData(subs));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider.overrideWith(_LiveDashboard.new),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(1280, 800);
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

    // Select 2nd same-name cross-currency row (USD), then tap another row -> no stacked history
    await tester.tap(find.textContaining(r'$12.00'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions/sub-usd',
    );
    await tester.tap(find.text('Music Plus'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions/sub-other',
    );

    // Narrow to 390 -> single back goes straight to /subscriptions
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions',
    );

    // Re-select sub-usd -> widen to 1280 -> keeps sub-usd -> search hides it -> clear filter restores
    await tester.tap(find.textContaining(r'$12.00'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions/sub-usd',
    );

    await tester.tap(find.byKey(const Key('subscriptions_search_field')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      'Music',
    );
    await tester.pumpAndSettle();
    expect(find.text('当前订阅不在筛选结果中'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '清除筛选'));
    await tester.pumpAndSettle();
    expect(find.text('当前订阅不在筛选结果中'), findsNothing);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions/sub-usd',
    );
  });
}
