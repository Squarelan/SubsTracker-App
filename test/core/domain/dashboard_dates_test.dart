import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/dashboard_dates.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/storage/snapshot_cache.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/subscription.dart';

void main() {
  setUpAll(ensureTimeZonesInitialized);

  test('Worker dashboard retains real renewal and payment field names', () {
    final fixture = jsonDecode(
      File('test/fixtures/dashboard-wire.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final stats =
        DashboardStats.fromJson(fixture['wire']['data'] as Map<String, dynamic>);
    final now = DateTime.parse(fixture['now'] as String);
    final tz = fixture['timezone'] as String;
    final expectedDays = [0, 1, 5, 7];
    final expectedSubtitles = [
      '2026-12-31 · 今天到期',
      '2027-01-01 · 明天到期',
      '2027-01-05 · 剩余 5 天',
      '2027-01-07 · 剩余 7 天',
    ];

    expect(stats.upcomingEntries, hasLength(4));
    for (final entry in stats.upcomingEntries.indexed) {
      final item = entry.$2;
      final date = DateTime.parse(item.rawRenewalDate!);
      expect(daysBetweenInTimezone(now, date, tz), expectedDays[entry.$1]);
      expect(item.rawDaysUntilRenewal, expectedDays[entry.$1]);
      final resolved = resolveUpcomingDisplay(item, timezone: tz, now: now);
      expect(resolved.subtitle, expectedSubtitles[entry.$1]);
      expect(resolved.subtitle, isNot(contains('— ·')));
      expect(resolved.dateDisagreesWithServer, isFalse);
      expect(resolved.isOutOfWindow, isFalse);
    }

    expect(stats.paymentEntries.single.rawPaymentDate, fixture['now']);
    expect(
      formatPaymentSubtitle(stats.paymentEntries.single, timezone: tz),
      '2026-12-31',
    );
  });

  test('Missing fields never produce pseudo-zero or bare separator', () {
    final now = DateTime.parse('2026-12-31T04:00:00.000Z');
    final missing = DashboardUpcomingEntry.fromJson({
      'name': 'Mystery',
      'amount': '',
      'currency': 'CNY',
    });
    expect(missing.rawRenewalDate, isNull);
    expect(missing.rawDaysUntilRenewal, isNull);
    expect(missing.amount, isNull);
    final resolved =
        resolveUpcomingDisplay(missing, timezone: 'Asia/Shanghai', now: now);
    expect(resolved.subtitle, '到期日待确认');
    expect(resolved.subtitle, isNot(contains('今天到期')));
    expect(resolved.subtitle, isNot(contains('— ·')));
    expect(
      formatDashboardPrice(
        priceState: missing.priceState,
        amount: missing.amount,
        currency: missing.currency,
      ),
      '价格待确认',
    );

    // Stale snapshot cannot trust days-only fallback
    final daysOnly = DashboardUpcomingEntry.fromJson({
      'name': 'DaysOnly',
      'daysUntilRenewal': '3',
    });
    expect(
      resolveUpcomingDisplay(
        daysOnly,
        timezone: 'Asia/Shanghai',
        now: now,
        snapshotFreshSameDay: true,
      ).subtitle,
      '剩余 3 天',
    );
    expect(
      resolveUpcomingDisplay(
        daysOnly,
        timezone: 'Asia/Shanghai',
        now: now,
        snapshotFreshSameDay: false,
      ).subtitle,
      '到期日待确认',
    );

    // Reject bool / float / blank string for daysUntilRenewal
    for (final invalid in [null, '', ' ', true, false, 1.5, '1.5', double.nan]) {
      expect(strictIntOrNull(invalid), isNull);
    }
    expect(strictIntOrNull(0), 0);
    expect(strictIntOrNull('0'), 0);
    expect(strictIntOrNull(5.0), 5);
  });

  test('DST, cross-year, leap day, and plain YYYY-MM-DD calendar math', () {
    // New York fall-back (2026-11-01): 25-hour local day still equals 1 calendar day.
    final nyBefore = DateTime.parse('2026-11-01T04:00:00.000Z'); // 2026-11-01 00:00 EDT
    final nyNext = DateTime.parse('2026-11-02T05:00:00.000Z'); // 2026-11-02 00:00 EST
    final entryFall = DashboardUpcomingEntry.fromJson({
      'name': 'NY Fall',
      'renewalDate': nyNext.toIso8601String(),
      'daysUntilRenewal': 0, // intentionally wrong server count
    });
    final resolvedFall = resolveUpcomingDisplay(
      entryFall,
      timezone: 'America/New_York',
      now: nyBefore,
    );
    expect(resolvedFall.days, 1);
    expect(resolvedFall.subtitle, '2026-11-02 · 明天到期');
    expect(resolvedFall.dateDisagreesWithServer, isTrue);

    // New York spring-forward (2026-03-08): 23-hour local day still equals 1 calendar day.
    final nySpringA = DateTime.parse('2026-03-08T05:00:00.000Z'); // 2026-03-08 00:00 EST
    final nySpringB = DateTime.parse('2026-03-09T04:00:00.000Z'); // 2026-03-09 00:00 EDT
    expect(
      resolveUpcomingDisplay(
        DashboardUpcomingEntry.fromJson({
          'name': 'NY Spring',
          'renewalDate': nySpringB.toIso8601String(),
        }),
        timezone: 'America/New_York',
        now: nySpringA,
      ).days,
      1,
    );

    // Leap day 2028-02-29 & invalid calendar date 2026-02-30
    expect(parsePlainCalendarDay('2028-02-29')?.formatted, '2028-02-29');
    expect(parsePlainCalendarDay('2026-02-30'), isNull);
    expect(
      resolveUpcomingDisplay(
        DashboardUpcomingEntry.fromJson({
          'name': 'Leap',
          'renewalDate': '2028-02-29',
        }),
        timezone: 'UTC',
        now: DateTime.parse('2028-02-28T23:59:00.000Z'),
      ).subtitle,
      '2028-02-29 · 明天到期',
    );
  });

  test('priceState separates unpriced, zero, and priced values', () {
    expect(
      formatDashboardPrice(
        priceState: DashboardPriceState.unpriced,
        amount: 0,
        currency: 'CNY',
      ),
      '未定价',
    );
    expect(
      formatDashboardPrice(
        priceState: DashboardPriceState.zero,
        amount: 0,
        currency: 'CNY',
      ),
      '¥0.00',
    );
    expect(
      formatDashboardPrice(
        priceState: DashboardPriceState.priced,
        amount: 12,
        currency: 'CNY',
      ),
      '¥12.00',
    );
    expect(
      formatDashboardPrice(
        priceState: null,
        amount: 0,
        currency: 'CNY',
      ),
      '价格待确认',
    );
  });

  test('Subscription matching ignores payment id and flags ambiguous names', () {
    final subs = [
      const Subscription(id: 'sub-a', name: 'Dup', expiryDate: '2027-01-02'),
      const Subscription(id: 'sub-b', name: 'Dup', expiryDate: '2027-01-05'),
      const Subscription(id: 'sub-u', name: 'Unique', expiryDate: '2027-01-03'),
    ];

    final payment = DashboardPaymentEntry.fromJson({
      'id': 'pay-1',
      'paymentId': 'pay-1',
      'name': 'Dup',
      'paymentDate': '2026-12-31T04:00:00.000Z',
    });
    expect(payment.subscriptionId, isNull);
    expect(payment.paymentId, 'pay-1');

    expect(
      resolveSubscriptionMatch(
        subscriptionId: payment.subscriptionId,
        name: payment.name,
        subscriptions: subs,
      ),
      isA<SubscriptionAmbiguous>(),
    );
    expect(
      resolveSubscriptionMatch(
        subscriptionId: 'sub-b',
        name: 'Dup',
        subscriptions: subs,
      ),
      isA<SubscriptionMatched>().having(
        (m) => m.subscription.id,
        'id',
        'sub-b',
      ),
    );
    expect(
      resolveSubscriptionMatch(
        subscriptionId: null,
        name: 'Unique',
        subscriptions: subs,
      ),
      isA<SubscriptionMatched>().having(
        (m) => m.subscription.id,
        'id',
        'sub-u',
      ),
    );
  });

  test('SnapshotCache v2 ignores legacy dashboard snapshot', () async {
    SharedPreferences.setMockInitialValues({
      'cache_dashboard_srv1': jsonEncode({
        'upcomingRenewals': [
          {'name': 'Legacy', 'expiryDate': '', 'daysRemaining': 0},
        ],
      }),
      'cache_dashboard_ts_srv1': '2026-12-31T00:00:00.000Z',
    });
    final prefs = await SharedPreferences.getInstance();
    final cache = SnapshotCache(prefs);
    expect(cache.loadDashboard('srv1'), isNull);

    await cache.saveDashboard(
      'srv1',
      DashboardStats.fromJson({
        'timezone': 'Asia/Shanghai',
        'asOf': '2026-12-31T04:00:00.000Z',
        'upcomingRenewals': [],
        'recentPayments': [],
      }),
    );
    expect(cache.loadDashboard('srv1')?.data.asOf, '2026-12-31T04:00:00.000Z');
  });
}
