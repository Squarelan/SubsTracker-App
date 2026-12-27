import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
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
}
