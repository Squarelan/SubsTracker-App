import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/subscription_form_screen.dart';
import 'package:substracker_app/core/widgets/brand_icon.dart';
import 'package:substracker_app/core/widgets/responsive_layout.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/dashboard/dashboard_screen.dart';
import 'package:substracker_app/features/settings/settings_screen.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';
import 'package:substracker_app/features/shell/floating_liquid_side_rail.dart';
import 'package:substracker_app/features/subscriptions/subscriptions_screen.dart';

class _FakeBootstrapController extends BootstrapController {
  _FakeBootstrapController(this._data);
  final BootstrapData _data;

  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);

  @override
  Future<void> refresh() async {}
}

class _FakeDashboardController extends DashboardController {
  _FakeDashboardController(this._stats);
  final DashboardStats _stats;

  @override
  DashboardViewState build() => DashboardViewState(stats: _stats);

  @override
  Future<void> refresh() async {}
}

const _items = [
  FloatingDockItem(
    icon: Icons.layers_outlined,
    selectedIcon: Icons.layers_rounded,
    label: '订阅',
  ),
  FloatingDockItem(
    icon: Icons.analytics_outlined,
    selectedIcon: Icons.analytics_rounded,
    label: '仪表盘',
  ),
  FloatingDockItem(
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long_rounded,
    label: '日志',
  ),
  FloatingDockItem(
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings_rounded,
    label: '设置',
    showBadge: true,
  ),
];

BootstrapData _makeBootstrap() {
  final now = DateTime.now().toUtc();
  return BootstrapData(
    version: '3.0.0',
    serverTime: now.toIso8601String(),
    timezone: 'Asia/Shanghai',
    config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
    categories: const ['云服务', '流媒体', 'AI服务'],
    subscriptions: [
      Subscription(
        id: 's1',
        name: 'iCloud+',
        category: '云服务',
        amount: 21,
        currency: 'CNY',
        expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
        isActive: true,
      ),
      Subscription(
        id: 's2',
        name: 'Netflix',
        category: '流媒体',
        amount: 15.99,
        currency: 'USD',
        expiryDate: now.add(const Duration(days: 20)).toIso8601String(),
        isActive: true,
      ),
      Subscription(
        id: 's3',
        name: 'ChatGPT Plus',
        category: 'AI服务',
        amount: 20,
        currency: 'USD',
        expiryDate: now.subtract(const Duration(days: 1)).toIso8601String(),
        isActive: true,
      ),
    ],
  );
}

DashboardStats _makeStats() {
  return DashboardStats(
    monthlyExpense: const MonthlyExpense(
      amount: 210.50,
      trend: 8,
      trendDirection: 'up',
    ),
    yearlyExpense: const YearlyExpense(amount: 2400.0, monthlyAverage: 200.0),
    recurringExpense: const RecurringExpense(
      monthly: 188.20,
      yearly: 2258.40,
      pricedCount: 3,
    ),
    exchangeRatesMeta: const ExchangeRatesMeta(
      source: 'live',
      provider: 'open.er-api',
      date: '2026-12-26',
    ),
    activeSubscriptions: const ActiveSubscriptionsSummary(
      active: 3,
      total: 3,
      expiringSoon: 1,
    ),
    recentPayments: const [
      {
        'subscriptionName': 'iCloud+',
        'amount': 21.0,
        'currency': 'CNY',
        'date': '2026-12-20T00:00:00.000Z',
      }
    ],
    upcomingRenewals: const [
      {
        'name': 'ChatGPT Plus',
        'amount': 20.0,
        'currency': 'USD',
        'amountCNY': 142.86,
        'daysUntilRenewal': 2,
      }
    ],
    expenseByType: const [
      ExpenseSlice(label: 'AI服务', amount: 1428.6, percentage: 60),
      ExpenseSlice(label: '云服务', amount: 971.4, percentage: 40),
    ],
    expenseByCategory: const [
      ExpenseSlice(label: '生产力', amount: 1600, percentage: 67),
      ExpenseSlice(label: '娱乐', amount: 800, percentage: 33),
    ],
    schedulerStatus: const {
      'sent': true,
      'checkedSubscriptions': 3,
      'expiringMatched': 1,
      'lastRunAt': '2026-12-26T14:00:00.000Z',
      'timezone': 'Asia/Shanghai',
    },
    timezone: 'Asia/Shanghai',
  );
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('FloatingLiquidSideRail supports compact and expanded modes',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    var selected = 0;

    Widget buildRail(bool expanded) => ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.build(
              preset: AppThemePreset.classicBlueBlack,
              brightness: Brightness.dark,
            ),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: FloatingLiquidSideRail(
                        items: _items,
                        selectedIndex: selected,
                        expanded: expanded,
                        onSelected: (i) => setState(() => selected = i),
                      ),
                    ),
                    const Expanded(child: SizedBox()),
                  ],
                ),
              ),
            ),
          ),
        );

    // Compact 80dp
    await tester.pumpWidget(buildRail(false));
    await tester.pumpAndSettle();
    expect(find.byType(BrandIcon), findsOneWidget);
    expect(find.text('SubsTracker'), findsNothing);
    final compactSize = tester.getSize(find.byType(FloatingLiquidSideRail));
    expect(compactSize.width, 80.0);

    await tester.tap(find.text('仪表盘'));
    await tester.pumpAndSettle();
    expect(selected, 1);

    // Expanded 196dp
    await tester.pumpWidget(buildRail(true));
    await tester.pumpAndSettle();
    expect(find.byType(BrandIcon), findsOneWidget);
    expect(find.text('SubsTracker'), findsOneWidget);
    final expandedSize = tester.getSize(find.byType(FloatingLiquidSideRail));
    expect(expandedSize.width, 196.0);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(selected, 3);
  });

  testWidgets('AppResponsiveX classifies phone, tablet portrait, and landscape',
      (tester) async {
    Future<void> checkViewport(
      Size size, {
      required AppLayoutClass expectedClass,
      required bool expectedRail,
      required bool expectedExpanded,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      late AppLayoutClass actualClass;
      late bool actualRail;
      late bool actualExpanded;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              actualClass = context.layoutClass;
              actualRail = context.useSideRail;
              actualExpanded = context.isExpandedRail;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(actualClass, expectedClass);
      expect(actualRail, expectedRail);
      expect(actualExpanded, expectedExpanded);
    }

    await checkViewport(
      const Size(390, 844),
      expectedClass: AppLayoutClass.compact,
      expectedRail: false,
      expectedExpanded: false,
    );
    await checkViewport(
      const Size(820, 1180),
      expectedClass: AppLayoutClass.medium,
      expectedRail: true,
      expectedExpanded: false,
    );
    await checkViewport(
      const Size(1280, 800),
      expectedClass: AppLayoutClass.expanded,
      expectedRail: true,
      expectedExpanded: true,
    );
  });

  for (final size in const [
    Size(390, 844),
    Size(820, 1180),
    Size(1280, 800),
  ]) {
    testWidgets(
        'Primary screens render cleanly without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final bootstrap = _makeBootstrap();
      final stats = _makeStats();

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Future<void> pumpScreen(Widget child) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              bootstrapControllerProvider
                  .overrideWith(() => _FakeBootstrapController(bootstrap)),
              dashboardControllerProvider
                  .overrideWith(() => _FakeDashboardController(stats)),
            ],
            child: MaterialApp(
              theme: AppTheme.build(
                preset: AppThemePreset.vercelBlack,
                brightness: Brightness.dark,
              ),
              home: child,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await pumpScreen(const DashboardScreen());
      await pumpScreen(const SubscriptionsScreen());
      await pumpScreen(const SettingsScreen());
    });
  }

  testWidgets(
      'V14 reordered rail <-> phone dock switch preserves selected ID & edit draft across rotation and saves once',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    final bootstrap = _makeBootstrap();
    final repo = _CountingSubRepo(bootstrap.subscriptions.first);
    final customNav = const NavigationPreferences(
      order: [
        DockId.logs,
        DockId.subscriptions,
        DockId.dashboard,
        DockId.settings,
      ],
      labelsById: {DockId.logs: '动态'},
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        bootstrapControllerProvider
            .overrideWith(() => _FakeBootstrapController(bootstrap)),
        subscriptionRepositoryProvider.overrideWithValue(repo),
        activeSessionStampProvider
            .overrideWith(() => _FixedSessionStamp(const SessionStamp(serverId: 's1', epoch: 1))),
      ],
    );
    addTearDown(container.dispose);
    await container.read(navigationPreferencesProvider.notifier).apply(customNav);

    // Start in tablet landscape (rail visible)
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    DockId activeId = DockId.subscriptions;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: StatefulBuilder(
            builder: (context, setState) {
              final navPrefs = container.read(navigationPreferencesProvider);
              final isRail = useRailFor(MediaQuery.sizeOf(context));
              return Scaffold(
                body: Row(
                  children: [
                    if (isRail)
                      FloatingLiquidSideRail(
                        items: buildAllOrderedNavigationItems(
                          prefs: navPrefs,
                          hasUpdate: false,
                        ),
                        selectedId: activeId,
                        expanded: true,
                        onSelectedId: (id) => setState(() => activeId = id),
                      ),
                    Expanded(
                      child: SubscriptionFormScreen(
                        key: const ValueKey('v14_form'),
                        editingSubscription: bootstrap.subscriptions.first,
                      ),
                    ),
                  ],
                ),
                bottomNavigationBar: isRail
                    ? null
                    : FloatingLiquidBottomBar(
                        items: buildConfiguredNavigationItems(
                          prefs: navPrefs,
                          hasUpdate: false,
                        ),
                        selectedId: activeId,
                        onSelectedId: (id) => setState(() => activeId = id),
                      ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FloatingLiquidSideRail), findsOneWidget);
    expect(find.text('动态'), findsOneWidget);

    // Edit draft name in tablet rail layout
    final nameField = find.byKey(const Key('sub_form_name_field'));
    expect(nameField, findsOneWidget);
    await tester.enterText(nameField, 'iCloud+ 家庭版');
    await tester.pumpAndSettle();

    // Rotate to phone portrait (switches rail -> bottom dock!)
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingLiquidBottomBar), findsOneWidget);
    expect(activeId, DockId.subscriptions);
    expect(find.text('iCloud+ 家庭版'), findsOneWidget);

    // Rotate back to tablet landscape & save once
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingLiquidSideRail), findsOneWidget);
    expect(find.text('iCloud+ 家庭版'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sub_form_save_button')));
    await tester.pumpAndSettle();
    expect(repo.updateCalls, 1);
    expect(repo.lastPayload?['name'], 'iCloud+ 家庭版');
  });
}

class _FixedSessionStamp extends SessionScopeController {
  _FixedSessionStamp(this._stamp);
  final SessionStamp _stamp;
  @override
  SessionStamp? build() => _stamp;
}

class _FakeApiClient extends Fake implements ApiClient {}

class _CountingSubRepo extends SubscriptionRepository {
  _CountingSubRepo(this._sub) : super(_FakeApiClient());
  final Subscription _sub;
  int updateCalls = 0;
  Map<String, dynamic>? lastPayload;

  @override
  Future<Subscription> getById(String id) async => _sub;

  @override
  Future<Subscription> update(String id, Map<String, dynamic> payload) async {
    updateCalls++;
    lastPayload = Map<String, dynamic>.from(payload);
    return Subscription(
      id: _sub.id,
      name: payload['name'] as String? ?? _sub.name,
      category: payload['category'] as String? ?? _sub.category,
      expiryDate: payload['expiryDate'] as String? ?? _sub.expiryDate,
      amount: (payload['amount'] as num?)?.toDouble() ?? _sub.amount,
      currency: payload['currency'] as String? ?? _sub.currency,
      isActive: true,
    );
  }
}
