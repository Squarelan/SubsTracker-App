import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/dashboard/dashboard_screen.dart';
import 'package:substracker_app/features/dashboard/widgets/activity_timeline.dart';

class _FakeDashboard extends DashboardController {
  _FakeDashboard(this._stats);
  final DashboardStats _stats;

  @override
  DashboardViewState build() => DashboardViewState(stats: _stats);

  @override
  Future<void> refresh() async {}
}

class _FakeBootstrap extends BootstrapController {
  _FakeBootstrap(this._subs);
  final List<Subscription> _subs;

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: BootstrapData(
          version: '1.0.0',
          serverTime: '2026-12-31T04:00:00.000Z',
          timezone: 'Asia/Shanghai',
          config: const SafeConfig({}),
          categories: const [],
          subscriptions: _subs,
        ),
      );

  @override
  Future<void> refresh() async {}
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  test('safePercentageLabel never returns NaN on zero total', () {
    expect(safePercentageLabel(0, 0, 0), '0%');
    expect(safePercentageLabel(50, 200, 25), '25%');
  });

  testWidgets('drills down to /subscriptions?quick=due7 and toggles legend',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    String? navigatedTo;

    final stats = DashboardStats(
      monthlyExpense: const MonthlyExpense(amount: 210.50),
      yearlyExpense: const YearlyExpense(amount: 2526.00, monthlyAverage: 210.5),
      recurringExpense: const RecurringExpense(
        monthly: 188.20,
        yearly: 2258.40,
        pricedCount: 5,
      ),
      exchangeRatesMeta: const ExchangeRatesMeta(
        source: 'stale-cache',
        provider: 'fixture',
      ),
      activeSubscriptions: const ActiveSubscriptionsSummary(
        active: 5,
        total: 6,
        expiringSoon: 2,
      ),
      recentPayments: const [],
      upcomingRenewals: const [],
      expenseByType: const [],
      expenseByCategory: const [
        ExpenseSlice(label: 'Cloud', amount: 100, percentage: 100),
      ],
    );

    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (_, _) => const DashboardScreen(),
        ),
        GoRoute(
          path: '/subscriptions',
          builder: (_, state) {
            navigatedTo = state.uri.toString();
            return const Scaffold(body: Text('SUBS_TARGET'));
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          dashboardControllerProvider
              .overrideWith(() => _FakeDashboard(stats)),
        ],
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

    expect(find.text('¥210.50'), findsOneWidget);
    expect(find.text('¥188.20'), findsOneWidget);
    expect(find.text('过期缓存'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('pie_legend_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pie_legend_0')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('pie_legend_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pie_legend_0')));
    await tester.pump();

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('dashboard_due_soon_pill')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dashboard_due_soon_pill')));
    await tester.pumpAndSettle();
    expect(navigatedTo, '/subscriptions?quick=due7');
  });

  testWidgets('ambiguous same-name item opens picker instead of first match',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    String? pushedRoute;

    final stats = DashboardStats(
      monthlyExpense: const MonthlyExpense(amount: 100),
      yearlyExpense: const YearlyExpense(amount: 1200, monthlyAverage: 100),
      recurringExpense: const RecurringExpense(
        monthly: 100,
        yearly: 1200,
        pricedCount: 2,
      ),
      exchangeRatesMeta: const ExchangeRatesMeta(source: 'live'),
      activeSubscriptions: const ActiveSubscriptionsSummary(
        active: 2,
        total: 2,
        expiringSoon: 1,
      ),
      recentPayments: const [],
      upcomingRenewals: const [
        {
          'id': 'pay-or-row-99',
          'name': 'SharedName',
          'amount': 12,
          'currency': 'CNY',
          'priceState': 'priced',
          'renewalDate': '2027-01-02T00:00:00.000Z',
        },
      ],
      expenseByType: const [],
      expenseByCategory: const [],
    );

    final subs = const [
      Subscription(id: 'sub-1', name: 'SharedName', expiryDate: '2027-01-02'),
      Subscription(id: 'sub-2', name: 'SharedName', expiryDate: '2027-01-05'),
    ];

    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (_, _) => const DashboardScreen(),
        ),
        GoRoute(
          path: '/subscriptions/:id',
          builder: (_, state) {
            pushedRoute = state.uri.toString();
            return Scaffold(body: Text('DETAIL_${state.pathParameters['id']}'));
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          dashboardControllerProvider.overrideWith(() => _FakeDashboard(stats)),
          bootstrapControllerProvider.overrideWith(() => _FakeBootstrap(subs)),
        ],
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

    await tester.scrollUntilVisible(
      find.byKey(const Key('dashboard_upcoming_row_0')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('dashboard_upcoming_row_0')));
    await tester.pumpAndSettle();

    expect(find.text('存在同名订阅，请选择一项'), findsOneWidget);
    await tester.tap(find.text('ID sub-2 · 2027-01-05'));
    await tester.pumpAndSettle();
    expect(pushedRoute, '/subscriptions/sub-2');
    expect(find.text('DETAIL_sub-2'), findsOneWidget);
  });
}
