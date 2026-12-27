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
import 'package:substracker_app/features/shell/floating_liquid_side_rail.dart';
import 'package:substracker_app/features/subscriptions/subscription_workspace.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _FakeAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-a',
            name: 'Server A',
            baseUrl: 'https://a.example.invalid',
            username: 'admin',
          ),
          ServerProfile(
            id: 'srv-b',
            name: 'Server B',
            baseUrl: 'https://b.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-a',
          name: 'Server A',
          baseUrl: 'https://a.example.invalid',
          username: 'admin',
        ),
      );
}

class _MutableBootstrap extends BootstrapController {
  _MutableBootstrap(this._data);
  BootstrapData _data;

  void setData(BootstrapData next) {
    _data = next;
    state = BootstrapViewState(data: next);
  }

  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);

  @override
  Future<void> refresh() async {
    state = BootstrapViewState(data: _data);
  }
}

class _FakeSubRepo extends SubscriptionRepository {
  _FakeSubRepo(this._subs) : super(_FakeApiClient());
  final Map<String, Subscription> _subs;
  final List<(String, Map<String, dynamic>)> updateCalls = [];
  int createCalls = 0;

  @override
  Future<Subscription> getById(String id) async {
    final s = _subs[id];
    if (s == null) throw const ApiException(statusCode: 404, message: 'Not found');
    return s;
  }

  @override
  Future<List<ReminderRule>> getReminders(String subId) async =>
      _subs[subId]?.reminderRules ?? const [];

  @override
  Future<Subscription> create(Map<String, dynamic> payload) async {
    createCalls++;
    throw UnimplementedError();
  }

  @override
  Future<Subscription> update(String id, Map<String, dynamic> payload) async {
    updateCalls.add((id, Map<String, dynamic>.from(payload)));
    final s = _subs[id]!;
    final updated = Subscription(
      id: s.id,
      name: payload['name'] as String? ?? s.name,
      category: payload['category'] as String? ?? s.category,
      expiryDate: payload['expiryDate'] as String? ?? s.expiryDate,
      amount: (payload['amount'] as num?)?.toDouble() ?? s.amount,
      currency: payload['currency'] as String? ?? s.currency,
      isActive: payload['isActive'] as bool? ?? s.isActive,
      periodValue: (payload['periodValue'] as num?)?.toInt() ?? s.periodValue,
      periodUnit: payload['periodUnit'] as String? ?? s.periodUnit,
      notes: payload['notes'] as String? ?? s.notes,
    );
    _subs[id] = updated;
    return updated;
  }

  @override
  Future<void> delete(String id) async {
    _subs.remove(id);
  }
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  BootstrapData makeData(List<Subscription> subs) => BootstrapData(
        version: '3.1.0',
        serverTime: DateTime.now().toUtc().toIso8601String(),
        timezone: 'Asia/Shanghai',
        config: const SafeConfig({}),
        categories: const ['Cloud', 'Media'],
        subscriptions: subs,
      );

  testWidgets(
      'single live router tree preserves id, filter, drilldown, resize, out-of-filter hint, delete and server switch',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();

    final sub1 = Subscription(
      id: 'sub-1',
      name: 'Workspace Alpha',
      category: 'Cloud',
      expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
      amount: 30,
      currency: 'CNY',
      isActive: true,
    );
    final sub2 = Subscription(
      id: 'sub-2',
      name: 'Workspace Beta',
      category: 'Media',
      expiryDate: now.add(const Duration(days: 20)).toIso8601String(),
      amount: 60,
      currency: 'CNY',
      isActive: true,
    );

    final subRepo = _FakeSubRepo({'sub-1': sub1, 'sub-2': sub2});
    final bootstrapCtrl = _MutableBootstrap(makeData([sub1, sub2]));

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrapCtrl),
        subscriptionRepositoryProvider.overrideWithValue(subRepo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);

    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    // 1. Start wide (1280x800) and deep-link to /subscriptions/sub-1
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
            brightness: Brightness.dark,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    router.go('/subscriptions/sub-1');
    await tester.pumpAndSettle();

    expect(find.byType(FloatingLiquidSideRail), findsOneWidget);
    expect(find.byType(FloatingLiquidBottomBar), findsNothing);
    expect(find.text('Workspace Alpha'), findsWidgets);
    expect(find.text('属性信息'), findsOneWidget);

    // 2. Search hides selected sub-1 -> accurate outOfFilterHint appears
    await tester.tap(find.byKey(const Key('subscriptions_search_field')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      'Beta',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('当前订阅不在筛选结果中'), findsOneWidget);

    // Clear search -> hint disappears
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('当前订阅不在筛选结果中'), findsNothing);

    // 3. Resize wide -> narrow (390x844) while viewing sub-1 -> phone detail with no bottom bar
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingLiquidSideRail), findsNothing);
    expect(find.byType(FloatingLiquidBottomBar), findsNothing);
    expect(find.byTooltip('返回'), findsOneWidget);

    // Tap back -> returns to /subscriptions list with bottom bar visible
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/subscriptions');
    expect(find.byType(FloatingLiquidBottomBar), findsOneWidget);

    // 4. Filter/search on narrow -> tap sub-2 -> widen back to 1280x800 -> preserves sub-2 & search!
    await tester.tap(find.byKey(const Key('subscriptions_search_field')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      'Beta',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workspace Beta'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/subscriptions/sub-2');

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingLiquidSideRail), findsOneWidget);
    expect(
      container.read(subscriptionWorkspaceControllerProvider).searchQuery,
      'Beta',
    );
    expect(find.text('Workspace Beta'), findsWidgets);

    // 5. Quick drilldown /subscriptions?quick=due7 saves prior filter/query and restores on exit
    router.go('/subscriptions?quick=due7');
    await tester.pumpAndSettle();
    expect(find.textContaining('临期钻取'), findsOneWidget);
    await tester.tap(find.text('恢复原筛选'));
    await tester.pumpAndSettle();
    expect(
      container.read(subscriptionWorkspaceControllerProvider).searchQuery,
      'Beta',
    );
    expect(
      container.read(subscriptionWorkspaceControllerProvider).isQuickDrilldown,
      isFalse,
    );

    // 6. Server switch A -> B clears filter, query, selection and exits detail route
    router.go('/subscriptions/sub-2');
    await tester.pumpAndSettle();
    container.read(activeSessionStampProvider.notifier).activate('srv-b');
    container.read(sessionEffectsHandlerProvider)(
      const SessionEffectEvent(
        kind: SessionEventKind.switched,
        previousServerId: 'srv-a',
        stamp: SessionStamp(serverId: 'srv-b', epoch: 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/subscriptions');
    expect(
      container.read(subscriptionWorkspaceControllerProvider).searchQuery,
      isEmpty,
    );
    expect(find.text('选择一条订阅查看详情'), findsOneWidget);
  });

  testWidgets(
      'scroll offset survives detail round-trip and resize, resets on switch, and deleting selected clears pane',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();

    final items = <Subscription>[
      for (var i = 1; i <= 20; i++)
        Subscription(
          id: 'item-$i',
          name: 'Sub Item $i',
          category: 'Cloud',
          expiryDate: now.add(Duration(days: i + 1)).toIso8601String(),
          amount: 10.0 * i,
          currency: 'CNY',
          isActive: true,
        ),
    ];

    final subRepo = _FakeSubRepo({for (final s in items) s.id: s});
    final bootstrapCtrl = _MutableBootstrap(makeData(items));

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrapCtrl),
        subscriptionRepositoryProvider.overrideWithValue(subRepo),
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
            brightness: Brightness.dark,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll down on narrow list and verify offset recorded
    final scrollable = find.byType(CustomScrollView).first;
    await tester.drag(scrollable, const Offset(0, -400));
    await tester.pumpAndSettle();
    final offsetAfterDrag =
        container.read(subscriptionWorkspaceControllerProvider).scrollOffset;
    expect(offsetAfterDrag, greaterThan(100));

    // Open a visible item -> resize wide -> verify scroll offset survives
    final visibleText = find.text('Sub Item 5');
    await tester.scrollUntilVisible(visibleText, 120, scrollable: find.byType(Scrollable).first);
    await tester.tap(visibleText);
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions/item-5',
    );
    final offsetBeforeResize =
        container.read(subscriptionWorkspaceControllerProvider).scrollOffset;
    expect(offsetBeforeResize, greaterThan(0));

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(
      container.read(subscriptionWorkspaceControllerProvider).scrollOffset,
      greaterThan(0),
    );

    // Delete selected item via 更多操作 -> 删除订阅 -> confirm -> detail pane clears & route resets to /subscriptions
    await tester.tap(find.text('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除订阅'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除订阅'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/subscriptions');
    expect(find.text('选择一条订阅查看详情'), findsOneWidget);

    // Switch server A -> B resets scrollOffset to 0
    container.read(activeSessionStampProvider.notifier).activate('srv-b');
    container.read(sessionEffectsHandlerProvider)(
      const SessionEffectEvent(
        kind: SessionEventKind.switched,
        previousServerId: 'srv-a',
        stamp: SessionStamp(serverId: 'srv-b', epoch: 2),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(subscriptionWorkspaceControllerProvider).scrollOffset,
      0,
    );
  });

  testWidgets(
      'J06 UI-driven: due7 + same-name cross-currency sort disabled + resize + real edit + back restores filter',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();

    final subCny = Subscription(
      id: 'sub-cny',
      name: 'Cloud Drive',
      category: 'Cloud',
      expiryDate: now.add(const Duration(days: 2)).toIso8601String(),
      amount: 100,
      currency: 'CNY',
      isActive: true,
    );
    final subUsd = Subscription(
      id: 'sub-usd',
      name: 'Cloud Drive',
      category: 'Cloud',
      expiryDate: now.add(const Duration(days: 5)).toIso8601String(),
      amount: 20,
      currency: 'USD',
      isActive: true,
    );
    final subLater = Subscription(
      id: 'sub-later',
      name: 'Archive',
      category: 'Cloud',
      expiryDate: now.add(const Duration(days: 25)).toIso8601String(),
      amount: 10,
      currency: 'CNY',
      isActive: true,
    );

    final subRepo = _FakeSubRepo({
      'sub-cny': subCny,
      'sub-usd': subUsd,
      'sub-later': subLater,
    });
    final bootstrapCtrl = _MutableBootstrap(
      makeData([subCny, subUsd, subLater]),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrapCtrl),
        subscriptionRepositoryProvider.overrideWithValue(subRepo),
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

    // 1. Enter /subscriptions?quick=due7 on narrow screen
    router.go('/subscriptions?quick=due7');
    await tester.pumpAndSettle();
    expect(find.textContaining('临期钻取'), findsOneWidget);
    expect(find.textContaining('¥100.00'), findsOneWidget);
    expect(find.textContaining(r'$20.00'), findsOneWidget);
    expect(find.text('Archive'), findsNothing);

    // 2. Open filter sheet: cross-currency disables amount sort with notice
    await tester.tap(find.byTooltip('筛选与排序'));
    await tester.pumpAndSettle();
    final amountChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '金额高到低'),
    );
    expect(amountChip.onSelected, isNull);
    expect(
      find.text('当前包含多种币种且无统一本地换算汇率，已禁用金额排序以免误导。'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(GlassCapsuleButton, '取消'));
    await tester.pumpAndSettle();

    // 3. Open USD same-name row -> resize to wide -> stays on sub-usd
    await tester.tap(find.textContaining(r'$20.00'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions/sub-usd',
    );
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions/sub-usd',
    );
    expect(find.textContaining(r'$20.00'), findsWidgets);

    // 4. Edit selected item via real SubscriptionFormScreen (PUT, zero POST)
    await tester.tap(find.widgetWithText(GlassCapsuleButton, '编辑'));
    await tester.pumpAndSettle();
    expect(find.text('编辑订阅'), findsOneWidget);
    final notesField = find.widgetWithText(TextField, '备注');
    await tester.scrollUntilVisible(
      notesField,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(notesField, 'J06 USD Updated');
    await tester.tap(find.byKey(const Key('sub_form_save_button')));
    await tester.pumpAndSettle();
    expect(subRepo.createCalls, 0);
    expect(subRepo.updateCalls.length, 1);
    expect(subRepo.updateCalls.single.$1, 'sub-usd');
    expect(find.text('J06 USD Updated'), findsOneWidget);

    // 5. Resize back to narrow -> back button restores due7 drilldown banner -> exit restores filter
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/subscriptions',
    );
    expect(find.textContaining('临期钻取'), findsOneWidget);
    await tester.tap(find.text('恢复原筛选'));
    await tester.pumpAndSettle();
    expect(
      container.read(subscriptionWorkspaceControllerProvider).isQuickDrilldown,
      isFalse,
    );
  });
}
