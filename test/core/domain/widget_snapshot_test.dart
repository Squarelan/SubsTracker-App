import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/widget_snapshot.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';

void main() {
  test('WidgetSnapshot.fromAppData builds top 5 sorted snapshot and round-trips JSON', () {
    final now = DateTime.utc(2026, 12, 27, 0, 0);
    final subs = List.generate(
      7,
      (i) => Subscription(
        id: 'id-$i',
        name: 'Service $i',
        expiryDate: now.add(Duration(days: 7 - i)).toIso8601String(),
        amount: 10.0 + i,
        currency: 'USD',
        isActive: true,
      ),
    );
    subs.add(
      const Subscription(
        id: 'inactive',
        name: 'Inactive',
        expiryDate: '2026-12-27T12:00:00Z',
        isActive: false,
      ),
    );

    final bootstrap = BootstrapData(
      version: '1.0.0',
      serverTime: now.toIso8601String(),
      timezone: 'UTC',
      config: const SafeConfig({}),
      categories: const [],
      subscriptions: subs,
    );
    const dashboard = DashboardStats(
      monthlyExpense: MonthlyExpense(amount: 99.5),
      yearlyExpense: YearlyExpense(amount: 1200, monthlyAverage: 100),
      recurringExpense: RecurringExpense(monthly: 145.67, yearly: 1748),
      exchangeRatesMeta: ExchangeRatesMeta(),
      activeSubscriptions: ActiveSubscriptionsSummary(
        active: 7,
        total: 8,
        expiringSoon: 4,
      ),
      recentPayments: [],
      upcomingRenewals: [],
      expenseByType: [],
      expenseByCategory: [],
      timezone: 'UTC',
    );

    final snapshot = WidgetSnapshot.fromAppData(
      bootstrap: bootstrap,
      dashboard: dashboard,
      now: now,
    );

    expect(snapshot.schemaVersion, 1);
    expect(snapshot.currencySymbol, '¥');
    expect(snapshot.monthlyRecurring, 145.67);
    expect(snapshot.monthlyPaid, 99.5);
    expect(snapshot.activeCount, 7);
    expect(snapshot.expiringSoonCount, 4);
    expect(snapshot.upcomingItems.length, 5);
    expect(snapshot.upcomingItems.first.id, 'id-6'); // soonest: 1 day left
    expect(snapshot.upcomingItems.first.deepLink, 'substracker://sub/id-6');

    final decoded =
        WidgetSnapshot.fromJson(jsonDecode(snapshot.toJsonString()) as Map<String, dynamic>);
    expect(decoded.schemaVersion, 1);
    expect(decoded.upcomingItems.first.name, 'Service 6');
    expect(decoded.upcomingItems.first.daysRemaining, 1);
  });
}
