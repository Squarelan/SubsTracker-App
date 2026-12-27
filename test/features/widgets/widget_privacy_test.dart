import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/widget_snapshot.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/widgets/widget_privacy.dart';
import 'package:substracker_app/features/widgets/widget_sync_service.dart';

class _FakeWidgetAdapter implements WidgetStorageAdapter {
  String? lastGroupId;
  final Map<String, String?> stored = {};
  int reloads = 0;

  @override
  Future<void> setAppGroupId(String groupId) async {
    lastGroupId = groupId;
  }

  @override
  Future<void> saveSnapshotJson(String key, String? json) async {
    stored[key] = json;
  }

  @override
  Future<void> reloadAllWidgets() async {
    reloads++;
  }
}

void main() {
  test('WidgetPrivacyPolicy masks names and amounts when locked', () {
    final now = DateTime.utc(2026, 12, 27, 0, 0);
    final bootstrap = BootstrapData(
      version: '1.0.0',
      serverTime: now.toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({}),
      categories: const [],
      subscriptions: [
        Subscription(
          id: 's1',
          name: 'Sensitive Service',
          expiryDate: now.add(const Duration(days: 2)).toIso8601String(),
          amount: 128,
          currency: 'CNY',
          isActive: true,
        ),
      ],
    );
    const dashboard = DashboardStats(
      monthlyExpense: MonthlyExpense(amount: 128),
      yearlyExpense: YearlyExpense(amount: 1536, monthlyAverage: 128),
      recurringExpense: RecurringExpense(monthly: 128, yearly: 1536),
      exchangeRatesMeta: ExchangeRatesMeta(),
      activeSubscriptions: ActiveSubscriptionsSummary(
        active: 1,
        total: 1,
        expiringSoon: 1,
      ),
      recentPayments: [],
      upcomingRenewals: [],
      expenseByType: [],
      expenseByCategory: [],
      timezone: 'Asia/Shanghai',
    );

    final snap = WidgetSnapshot.fromAppData(
      bootstrap: bootstrap,
      dashboard: dashboard,
      now: now,
      serverId: 'srv-a',
      serverName: 'Cloud A',
      privacyPolicy: const WidgetPrivacyPolicy(hideSensitiveDetails: true),
    );
    expect(snap.isPrivate, isTrue);
    expect(snap.upcomingItems.single.name, '已锁定订阅');
    expect(snap.upcomingItems.single.amountText, '***');
    expect(snap.upcomingItems.single.deepLink, 'substracker://sub/s1?serverId=srv-a');
    expect(snap.upcomingItems.single.daysRemaining, 2);

    // Backward-compatible read of legacy v1 snapshot without isPrivate/serverId
    final legacy = WidgetSnapshot.fromJson(
      jsonDecode('{"schemaVersion":1,"updatedAt":"","timezone":"UTC","upcomingItems":[]}')
          as Map<String, dynamic>,
    );
    expect(legacy.isPrivate, isFalse);
    expect(legacy.serverId, isNull);
  });

  test('WidgetSyncService sync writes JSON and clear wipes snapshot and reloads',
      () async {
    final adapter = _FakeWidgetAdapter();
    final svc = WidgetSyncService(adapter: adapter, isMobileOverride: true);

    final okSync = await svc.sync(WidgetSnapshot.empty(timezone: 'UTC'));
    expect(okSync, isTrue);
    expect(adapter.stored[kWidgetSnapshotKey], isNotNull);
    expect(adapter.reloads, 1);

    final okClear = await svc.clear();
    expect(okClear, isTrue);
    expect(adapter.stored[kWidgetSnapshotKey], isNull);
    expect(adapter.reloads, 2);
  });
}
