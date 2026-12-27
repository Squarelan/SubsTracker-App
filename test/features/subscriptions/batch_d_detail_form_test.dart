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
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/payment_record.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_form_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_list_model.dart';
import 'package:substracker_app/features/subscriptions/subscription_workspace.dart';
import 'package:substracker_app/features/subscriptions/widgets/lunar_date_picker_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/payment_editor_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/reminder_rules_editor.dart';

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

class _LiveDashboard extends DashboardController {
  _LiveDashboard(this._stats);
  final DashboardStats _stats;

  @override
  DashboardViewState build() => DashboardViewState(stats: _stats);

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
}

DashboardStats _sampleStats() => const DashboardStats(
      monthlyExpense: MonthlyExpense(amount: 128.00),
      yearlyExpense: YearlyExpense(amount: 1536.00, monthlyAverage: 128.00),
      recurringExpense: RecurringExpense(
        monthly: 128.00,
        yearly: 1536.00,
        pricedCount: 2,
      ),
      exchangeRatesMeta: ExchangeRatesMeta(
        source: 'live',
        provider: 'fixture',
      ),
      activeSubscriptions: ActiveSubscriptionsSummary(
        active: 2,
        total: 2,
        expiringSoon: 1,
      ),
      recentPayments: [],
      upcomingRenewals: [],
      expenseByType: [],
      expenseByCategory: [],
    );

BootstrapData _makeData(List<Subscription> subs) => BootstrapData(
      version: '3.1.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
      categories: const ['云服务', '流媒体'],
      subscriptions: subs,
    );

void main() {
  testWidgets('公历农历往返后，滚轮高亮与返回日期相同', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.build(preset: AppThemePreset.vercelBlack, brightness: Brightness.light),
        home: const Scaffold(body: Text('open')),
      ),
    ));
    final initial = DateTime.utc(2027, 1, 31);
    final result = showLunarDatePickerSheet(tester.element(find.text('open')), initialDate: initial);
    await tester.pumpAndSettle();
    int highlightedDay() {
      final dayWheel = tester.widget<ListWheelScrollView>(find.byType(ListWheelScrollView).last);
      return (dayWheel.controller! as FixedExtentScrollController).selectedItem + 1;
    }
    expect(highlightedDay(), 31);
    await tester.tap(find.text('农历'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('公历'));
    await tester.pumpAndSettle();
    final day = highlightedDay();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    final confirmed = await result;
    expect([day, confirmed], [31, initial]);
  });
  setUpAll(ensureTimeZonesInitialized);

  testWidgets(
      'Batch D review: single search exit, no standalone delete button on detail, and unified post-renew feedback',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();
    final dueSub = Subscription(
      id: 'sub-due',
      name: 'Cloud Drive Pro',
      category: '云服务',
      expiryDate: now.add(const Duration(days: 2)).toIso8601String(),
      amount: 30,
      currency: 'CNY',
      isActive: true,
    );
    final laterSub = Subscription(
      id: 'sub-later',
      name: 'Music Plus',
      category: '流媒体',
      expiryDate: now.add(const Duration(days: 20)).toIso8601String(),
      amount: 18,
      currency: 'CNY',
      isActive: true,
    );
    final subMap = {dueSub.id: dueSub, laterSub.id: laterSub};
    final bootstrap = _LiveBootstrap(_makeData(subMap.values.toList()));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider
            .overrideWith(() => _LiveDashboard(_sampleStats())),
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

    // 1. Search header exposes only ONE exit control (no duplicate '取消' button).
    final field = find.byKey(const Key('subscriptions_search_field'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search_cancel_button')), findsOneWidget);
    expect(find.byTooltip('取消搜索'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '取消'), findsNothing);

    await tester.enterText(field, 'Cloud');
    await tester.pumpAndSettle();
    expect(find.byTooltip('清空搜索'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search_cancel_button')));
    await tester.pumpAndSettle();

    // 2. Detail page hides standalone '删除' button while keeping '更多操作' -> '删除订阅'.
    await tester.tap(find.text('Music Plus'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(GlassCapsuleButton, '续订'), findsOneWidget);
    expect(find.widgetWithText(GlassCapsuleButton, '编辑'), findsOneWidget);
    expect(find.widgetWithText(GlassCapsuleButton, '更多操作'), findsOneWidget);
    expect(find.widgetWithText(GlassCapsuleButton, '删除'), findsNothing);

    await tester.tap(find.widgetWithText(GlassCapsuleButton, '更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('删除订阅'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Non-due7 renew shows single '续订成功，新到期日：' SnackBar and no left-due7 banner on return.
    await tester.tap(find.widgetWithText(GlassCapsuleButton, '续订'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('续订成功，新到期日：'), findsOneWidget);
    expect(find.textContaining('已移出临期列表'), findsNothing);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已移出临期列表'), findsNothing);
  });

  testWidgets(
      'Batch D dashboard 7-day drilldown UI round-trip merges renew feedback and restores filter',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();
    final dueSub = Subscription(
      id: 'sub-due',
      name: 'VPS Node',
      category: '云服务',
      expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
      amount: 55,
      currency: 'CNY',
      isActive: true,
    );
    final subMap = {dueSub.id: dueSub};
    final bootstrap = _LiveBootstrap(_makeData(subMap.values.toList()));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider
            .overrideWith(() => _LiveDashboard(_sampleStats())),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    // Pre-existing query & filter on Subscriptions tab.
    container
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .setSearchQuery('VPS');
    container
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .setFilter(const SubscriptionFilterState(
          tab: SubscriptionQuickTab.allActive,
          category: '云服务',
        ));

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

    // Tap Dashboard tab -> tap '7 天内' pill (real UI, no router.go).
    await tester.tap(find.text('仪表盘'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dashboard_due_soon_pill')));
    await tester.pumpAndSettle();
    expect(find.text('来自仪表盘 · 临期钻取（7 天内到期）'), findsOneWidget);

    // Open due item -> renew -> ONE merged SnackBar while staying on detail.
    await tester.tap(find.text('VPS Node'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(GlassCapsuleButton, '续订'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已续订至 '), findsOneWidget);
    expect(find.textContaining('已移出临期列表'), findsOneWidget);
    expect(find.textContaining('续订成功，新到期日：'), findsNothing);

    // Back clears SnackBar and leaves ONE merged return banner + drilldown banner.
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('已移出临期列表'), findsOneWidget);
    expect(find.text('来自仪表盘 · 临期钻取（7 天内到期）'), findsOneWidget);

    // System back from due7 drilldown returns to Dashboard and restores prior query/filter.
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/dashboard',
    );

    // Switching back to Subscriptions tab confirms original filter restored.
    await tester.tap(find.text('订阅'));
    await tester.pumpAndSettle();
    final ws = container.read(subscriptionWorkspaceControllerProvider);
    expect(ws.isQuickDrilldown, isFalse);
    expect(ws.searchQuery, 'VPS');
    expect(ws.filter.category, '云服务');
    expect(ws.filter.tab, SubscriptionQuickTab.allActive);
    expect(find.textContaining('已移出临期列表'), findsNothing,
        reason: '临期钻取已经退出，普通订阅列表应清除本次临期反馈');
  });

  testWidgets(
      'Batch D 1.5x text scale + 300px keyboard inset on Form, PaymentEditor, MathKeypad and LunarDatePicker without overflow',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final sub = Subscription(
      id: 'sub-scale',
      name: 'Cloud Backup Ultra',
      category: '云服务',
      expiryDate: DateTime.now()
          .toUtc()
          .add(const Duration(days: 10))
          .toIso8601String(),
      amount: 99.9,
      currency: 'CNY',
      isActive: true,
    );
    final bootstrap = _LiveBootstrap(_makeData([sub]));

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_FakeAuth.new),
          bootstrapControllerProvider.overrideWith(() => bootstrap),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: SubscriptionFormScreen(editingSubscription: sub),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sub_form_save_button')), findsOneWidget);
    expect(find.byTooltip('返回'), findsOneWidget);

    // MathKeypadSheet at 1.5x scale + 300px keyboard.
    await tester.tap(find.byKey(const Key('math_keypad_button')));
    await tester.pumpAndSettle();
    expect(find.text('算式键盘'), findsOneWidget);
    expect(find.text('完成'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    // LunarDatePickerSheet at 1.5x scale + 300px keyboard.
    final hostCtx = tester.element(find.byType(SubscriptionFormScreen));
    showLunarDatePickerSheet(
      hostCtx,
      initialDate: DateTime.utc(2026, 12, 27),
      title: '选择到期日期',
    );
    await tester.pumpAndSettle();
    expect(find.text('确定'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // PaymentEditorSheet at 1.5x scale + 300px keyboard.
    showPaymentEditorSheet(
      hostCtx,
      payment: const PaymentRecord(
        id: 'pay-1',
        date: '2026-12-20T00:00:00Z',
        amount: 99.9,
        currency: 'CNY',
        note: '年度续费',
      ),
      timezone: 'Asia/Shanghai',
    );
    await tester.pumpAndSettle();
    expect(find.text('保存修改'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Batch D 1.5x text scale + 300px keyboard inset on RuleEditorSheet without overflow',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ReminderRulesEditor(
                rules: const [],
                templates: const [],
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加规则'));
    await tester.pumpAndSettle();
    expect(find.text('保存规则'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
  });

  testWidgets(
      'Batch D 1.5x text scale + 300px keyboard inset on SubscriptionDetailScreen without overflow',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final sub = Subscription(
      id: 'sub-detail-scale',
      name: 'Cloud Backup Ultra',
      category: '云服务',
      expiryDate: DateTime.now()
          .toUtc()
          .add(const Duration(days: 10))
          .toIso8601String(),
      amount: 99.9,
      currency: 'CNY',
      isActive: true,
    );
    final subMap = {sub.id: sub};
    final bootstrap = _LiveBootstrap(_makeData([sub]));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_FakeAuth.new),
          bootstrapControllerProvider.overrideWith(() => bootstrap),
          subscriptionRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: SubscriptionDetailScreen(subscriptionId: sub.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(GlassCapsuleButton, '续订'), findsOneWidget);
    expect(find.widgetWithText(GlassCapsuleButton, '编辑'), findsOneWidget);
    expect(find.widgetWithText(GlassCapsuleButton, '更多操作'), findsOneWidget);
    expect(find.widgetWithText(GlassCapsuleButton, '删除'), findsNothing);
  });

  testWidgets(
      'Batch D tablet rotation preserves same subscription ID and unsaved edit draft',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final sub = Subscription(
      id: 'sub-rot',
      name: 'Original Name',
      category: '云服务',
      expiryDate: DateTime.now()
          .toUtc()
          .add(const Duration(days: 15))
          .toIso8601String(),
      amount: 42,
      currency: 'CNY',
      isActive: true,
    );
    final subMap = {sub.id: sub};
    final bootstrap = _LiveBootstrap(_makeData([sub]));
    final repo = _FakeSubRepo(
      subMap,
      () => bootstrap.setSubs(subMap.values.toList()),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
        dashboardControllerProvider
            .overrideWith(() => _LiveDashboard(_sampleStats())),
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
    router.go('/subscriptions/sub-rot/edit');
    await tester.pumpAndSettle();

    final nameField = find.widgetWithText(TextField, 'Original Name');
    expect(nameField, findsOneWidget);
    await tester.enterText(nameField, '云盘改名草稿');
    await tester.pumpAndSettle();

    for (final size in const [
      Size(800, 1280),
      Size(390, 844),
      Size(1280, 800),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '/subscriptions/sub-rot/edit',
      );
      expect(find.widgetWithText(TextField, '云盘改名草稿'), findsOneWidget);
    }
  });
}
