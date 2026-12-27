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
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/subscription_workspace.dart';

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
      lastSyncedAt: DateTime(2026, 12, 27, 9, 0),
    );
  }

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: _data,
        lastSyncedAt: DateTime(2026, 12, 27, 9, 0),
      );

  @override
  Future<void> refresh() async {
    state = BootstrapViewState(
      data: _data,
      lastSyncedAt: DateTime(2026, 12, 27, 9, 0),
    );
  }
}

class _MockDashboard extends DashboardController {
  @override
  DashboardViewState build() => const DashboardViewState(
        stats: DashboardStats(
          monthlyExpense: MonthlyExpense(amount: 186.00),
          yearlyExpense: YearlyExpense(amount: 2232.00, monthlyAverage: 186.0),
          recurringExpense: RecurringExpense(
            monthly: 186.00,
            yearly: 2232.00,
            pricedCount: 40,
          ),
          exchangeRatesMeta: ExchangeRatesMeta(
            source: 'live',
            provider: 'demo',
          ),
          activeSubscriptions: ActiveSubscriptionsSummary(
            active: 40,
            total: 40,
            expiringSoon: 3,
          ),
          recentPayments: [],
          upcomingRenewals: [],
          expenseByType: [],
          expenseByCategory: [
            ExpenseSlice(label: '云服务', amount: 96, percentage: 52),
            ExpenseSlice(label: '流媒体', amount: 52, percentage: 28),
            ExpenseSlice(label: 'AI工具', amount: 38, percentage: 20),
          ],
        ),
      );

  @override
  Future<void> refresh() async {}
}

class _MockSubRepo extends SubscriptionRepository {
  _MockSubRepo(this.subs, this.onUpdated) : super(_FakeApiClient());
  final Map<String, Subscription> subs;
  final VoidCallback onUpdated;
  int renewCalls = 0;
  int updateCalls = 0;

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
        DateTime.now().toUtc().add(const Duration(days: 35)).toIso8601String();
    final updated = Subscription(
      id: s.id,
      name: s.name,
      category: s.category,
      expiryDate: nextExp,
      amount: amount ?? s.amount,
      currency: s.currency,
      periodValue: s.periodValue,
      periodUnit: s.periodUnit,
      isActive: true,
    );
    subs[id] = updated;
    onUpdated();
    return updated;
  }

  @override
  Future<Subscription> update(String id, Map<String, dynamic> payload) async {
    updateCalls++;
    final s = subs[id]!;
    final updated = Subscription(
      id: s.id,
      name: payload['name'] as String? ?? s.name,
      category: payload['category'] as String? ?? s.category,
      expiryDate: payload['expiryDate'] as String? ?? s.expiryDate,
      amount: (payload['amount'] as num?)?.toDouble() ?? s.amount,
      currency: payload['currency'] as String? ?? s.currency,
      periodValue: (payload['periodValue'] as num?)?.toInt() ?? s.periodValue,
      periodUnit: payload['periodUnit'] as String? ?? s.periodUnit,
      useLunar: payload['useLunar'] as bool? ?? s.useLunar,
      isActive: payload['isActive'] as bool? ?? s.isActive,
      notes: payload['notes'] as String? ?? s.notes,
    );
    subs[id] = updated;
    onUpdated();
    return updated;
  }
}

Future<void> _pause(WidgetTester tester, [int ms = 800]) async {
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
        expiryDate: now
            .add(Duration(days: i == 3 ? 2 : (i <= 2 ? i + 2 : i + 6)))
            .toIso8601String(),
        amount: 12.0 + i,
        currency: 'CNY',
        isActive: true,
      ),
  ];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('path1_search_filter_detail_renew_edit', (tester) async {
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

    // 1. Scroll down to collapse header smoothly.
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -520));
    await _pause(tester, 700);

    // 2. Enter search via compact search icon (single exit header).
    await tester.tap(find.byKey(const Key('compact_search_button')));
    await _pause(tester, 800);
    final searchField = find.byKey(const Key('subscriptions_search_field'));
    await tester.enterText(searchField, '云盘');
    await _pause(tester, 800);

    // 3. Apply category filter inside AdaptiveSheet.
    await tester.tap(find.byTooltip('筛选与排序'));
    await _pause(tester, 800);
    await tester.tap(find.widgetWithText(ChoiceChip, '云服务'));
    await _pause(tester, 700);
    await tester.tap(find.textContaining('应用筛选'));
    await _pause(tester, 800);

    // 4. Submit search from keyboard action.
    await tester.tap(searchField);
    await _pause(tester, 500);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _pause(tester, 900);

    // 5. Open search result detail directly (no router.go!).
    await tester.tap(find.text('云盘节点 3'));
    await _pause(tester, 900);

    // 6. Renew once from detail (single merged SnackBar).
    await tester.tap(find.widgetWithText(FilledButton, '续订'));
    await _pause(tester, 800);
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await _pause(tester, 1000);
    expect(repo.renewCalls, 1);

    // 7. Open Edit form via collapsing header action.
    await tester.tap(find.byTooltip('编辑'));
    await _pause(tester, 900);

    // 8. Use MathKeypadSheet (AdaptiveSheet) to compute 20+5=25.00.
    await tester.tap(find.byKey(const Key('math_keypad_button')));
    await _pause(tester, 700);
    await tester.tap(find.text('C').last);
    await _pause(tester, 250);
    for (final key in ['2', '0', '＋', '5']) {
      await tester.tap(find.text(key).last);
      await _pause(tester, 180);
    }
    await _pause(tester, 500);
    await tester.tap(find.text('完成'));
    await _pause(tester, 800);

    // 9. Open LunarDatePickerSheet (AdaptiveSheet), toggle lunar/solar, confirm.
    await tester.scrollUntilVisible(
      find.text('到期日期 *'),
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await _pause(tester, 500);
    await tester.tap(find.text('到期日期 *'));
    await _pause(tester, 800);
    await tester.tap(find.text('农历'));
    await _pause(tester, 800);
    await tester.tap(find.text('公历'));
    await _pause(tester, 600);
    await tester.tap(find.text('确定'));
    await _pause(tester, 700);

    // 10. Save edit -> returns to Detail -> Back to search results.
    await tester.tap(find.byKey(const Key('sub_form_save_button')));
    await _pause(tester, 900);
    expect(repo.updateCalls, 1);

    await tester.tap(find.byTooltip('返回'));
    await _pause(tester, 1100);
    final ws = container.read(subscriptionWorkspaceControllerProvider);
    expect(ws.searchQuery, '云盘');
    expect(ws.filter.category, '云服务');
    expect(find.text('云盘节点 3'), findsOneWidget);
  });

  testWidgets('path2_dashboard_due7_renew_back', (tester) async {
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
    await _pause(tester, 800);

    // 1. Tap '仪表盘' tab directly (real UI, no router.go!).
    await tester.tap(find.text('仪表盘'));
    await _pause(tester, 1000);

    // 2. Tap '7 天内' pill on Dashboard.
    await tester.tap(find.byKey(const Key('dashboard_due_soon_pill')));
    await _pause(tester, 1000);
    expect(find.text('来自仪表盘 · 临期钻取（7 天内到期）'), findsOneWidget);

    // 3. Open due item -> renew once -> ONE merged SnackBar on detail.
    await tester.tap(find.text('云盘节点 3'));
    await _pause(tester, 900);
    await tester.tap(find.widgetWithText(FilledButton, '续订'));
    await _pause(tester, 800);
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await _pause(tester, 1000);
    expect(repo.renewCalls, 1);

    // 4. Back clears SnackBar; list shows ONE merged return banner + drilldown banner.
    await tester.tap(find.byTooltip('返回'));
    await _pause(tester, 1100);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('已移出临期列表'), findsOneWidget);

    // 5. System back exits drilldown and returns to Dashboard.
    await tester.binding.handlePopRoute();
    await _pause(tester, 1000);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/dashboard',
    );

    // 6. Tap '订阅' tab confirms original filter restored.
    await tester.tap(find.text('订阅'));
    await _pause(tester, 900);
    expect(
      container.read(subscriptionWorkspaceControllerProvider).isQuickDrilldown,
      isFalse,
    );
  });
}
