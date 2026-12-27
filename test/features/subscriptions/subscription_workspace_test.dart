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
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      'Beta',
    );
    await tester.pumpAndSettle();
    expect(find.text('该条目不在当前筛选中'), findsOneWidget);

    // Clear search -> hint disappears
    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(find.text('该条目不在当前筛选中'), findsNothing);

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

    // Delete selected item -> detail pane clears back to placeholder & route resets to /subscriptions
    await tester.tap(find.text('删除'));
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
}
