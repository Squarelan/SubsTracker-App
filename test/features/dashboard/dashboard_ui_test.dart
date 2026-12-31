import 'dart:convert';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/dashboard/dashboard_screen.dart';
import 'package:substracker_app/features/dashboard/widgets/activity_timeline.dart';

class _FakeDashboardController extends DashboardController {
  _FakeDashboardController(this._stats);
  final DashboardStats _stats;

  @override
  DashboardViewState build() => DashboardViewState(stats: _stats);

  @override
  Future<void> refresh() async {}
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('DashboardScreen renders Bento metrics, PieChart, and CNY hint',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final fakeStats = DashboardStats(
      monthlyExpense: const MonthlyExpense(
        amount: 210.50,
        trend: 12,
        trendDirection: 'up',
      ),
      yearlyExpense: const YearlyExpense(amount: 2400.0, monthlyAverage: 200.0),
      recurringExpense: const RecurringExpense(
        monthly: 188.20,
        yearly: 2258.40,
        pricedCount: 10,
      ),
      exchangeRatesMeta: const ExchangeRatesMeta(
        source: 'live',
        provider: 'open.er-api',
        date: '2026-12-26',
      ),
      activeSubscriptions: const ActiveSubscriptionsSummary(
        active: 12,
        total: 14,
        expiringSoon: 2,
      ),
      recentPayments: const [],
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
        'checkedSubscriptions': 12,
        'expiringMatched': 2,
        'lastRunAt': '2026-12-26T14:00:00.000Z',
        'timezone': 'Asia/Shanghai',
      },
      timezone: 'Asia/Shanghai',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          dashboardControllerProvider
              .overrideWith(() => _FakeDashboardController(fakeStats)),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const DashboardScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('¥210.50'), findsOneWidget);
    expect(find.text('¥188.20'), findsOneWidget);
    expect(find.text('↑ 12%'), findsOneWidget);
    expect(find.text('实时汇率'), findsOneWidget);
    expect(find.byType(PieChart), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('ChatGPT Plus'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('ChatGPT Plus'), findsOneWidget);
    expect(find.text('\$20.00'), findsOneWidget);
    expect(find.text('≈ ¥142.86'), findsOneWidget);
    expect(find.text('剩余 2 天'), findsOneWidget);
    expect(find.textContaining('— ·'), findsNothing);
  });

  testWidgets('ActivityTimelineList renders real Worker wire dates and safe missing states',
      (tester) async {
    final fixture = jsonDecode(
      File('test/fixtures/dashboard-wire.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final stats =
        DashboardStats.fromJson(fixture['wire']['data'] as Map<String, dynamic>);
    final now = DateTime.parse(fixture['now'] as String);
    final tz = fixture['timezone'] as String;
    Map<String, dynamic>? tapped;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(
          preset: AppThemePreset.vercelBlack,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ActivityTimelineList(
              items: [
                ...stats.upcomingRenewals,
                {'name': 'MissingSub', 'amount': 0, 'currency': 'CNY'},
              ],
              emptyText: '空',
              timezone: tz,
              now: now,
              isUpcoming: true,
              onOpenItem: (item) => tapped = item,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2026-12-31 · 今天到期'), findsOneWidget);
    expect(find.text('2027-01-01 · 明天到期'), findsOneWidget);
    expect(find.text('2027-01-05 · 剩余 5 天'), findsOneWidget);
    expect(find.text('2027-01-07 · 剩余 7 天'), findsOneWidget);
    expect(find.text('到期日待确认'), findsOneWidget);
    expect(find.text('价格待确认'), findsWidgets);
    expect(find.textContaining('— ·'), findsNothing);

    await tester.tap(find.byKey(const Key('dashboard_upcoming_row_2')));
    expect(tapped?['name'], 'Demo-3');
  });
}
