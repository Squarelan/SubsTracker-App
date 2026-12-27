import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/subscriptions/subscription_list_model.dart';

void main() {
  setUpAll(ensureTimeZonesInitialized);

  test('isDueSoon enforces 0..7 active boundary strictly', () {
    expect(
      <int?>[-1, 0, 7, 8, null]
          .map((n) => isDueSoon(active: true, daysLeft: n))
          .toList(),
      [false, true, true, false, false],
    );
    expect(isDueSoon(active: false, daysLeft: 2), isFalse);
  });

  test('snapshot computes counts, disables mixed-currency amount sort, and puts invalid dates last',
      () {
    final now = DateTime.utc(2026, 12, 10, 8, 0);
    final subs = [
      const Subscription(
        id: 'overdue',
        name: 'Overdue',
        expiryDate: '2026-12-09T08:00:00Z',
        amount: 10,
        currency: 'CNY',
        isActive: true,
      ),
      const Subscription(
        id: 'today',
        name: 'Today',
        expiryDate: '2026-12-10T20:00:00Z',
        amount: 0,
        currency: 'CNY',
        isActive: true,
      ),
      const Subscription(
        id: 'day7',
        name: 'Day7',
        expiryDate: '2026-12-17T08:00:00Z',
        amount: 20,
        currency: 'USD',
        isActive: true,
      ),
      const Subscription(
        id: 'day8',
        name: 'Day8',
        expiryDate: '2026-12-18T08:00:00Z',
        amount: null,
        currency: 'CNY',
        isActive: true,
      ),
      const Subscription(
        id: 'invalid',
        name: 'InvalidDate',
        expiryDate: 'not-a-date',
        currency: 'CNY',
        isActive: true,
      ),
      const Subscription(
        id: 'paused',
        name: 'Paused',
        expiryDate: '2026-12-11T08:00:00Z',
        isActive: false,
      ),
    ];

    final snap = SubscriptionListSnapshot.build(
      subscriptions: subs,
      serverCategories: const [],
      timezone: 'UTC',
      nowUtc: now,
    );

    expect(snap.activeCount, 5);
    expect(snap.dueSoonCount, 2);
    expect(snap.overdueCount, 1);
    expect(snap.inactiveCount, 1);
    expect(snap.canSortByAmount, isFalse);

    final activeSorted = snap.filterAndSort(
      filter: const SubscriptionFilterState(tab: SubscriptionQuickTab.allActive),
      query: '',
    );
    expect(activeSorted.last.subscription.id, 'invalid');
  });

  test('1000-item single-pass filter and same-currency amount sort completes quickly',
      () {
    final now = DateTime.utc(2026, 12, 10, 8, 0);
    final subs = List.generate(
      1000,
      (i) => Subscription(
        id: 'id-$i',
        name: 'Sub $i',
        category: i % 2 == 0 ? 'Cloud' : 'Media',
        expiryDate: now.add(Duration(days: i % 30)).toIso8601String(),
        amount: (i * 1.5),
        currency: 'CNY',
        isActive: true,
      ),
    );

    final sw = Stopwatch()..start();
    final snap = SubscriptionListSnapshot.build(
      subscriptions: subs,
      serverCategories: const [],
      timezone: 'UTC',
      nowUtc: now,
    );
    expect(snap.canSortByAmount, isTrue);
    final sorted = snap.filterAndSort(
      filter: const SubscriptionFilterState(
        category: 'Cloud',
        sortOrder: SubscriptionSortOrder.amountDesc,
      ),
      query: 'Sub 9',
    );
    sw.stop();

    expect(sorted, isNotEmpty);
    expect(sorted.first.subscription.amount! >= sorted.last.subscription.amount!, isTrue);
    expect(sw.elapsedMilliseconds, lessThan(200));
  });
}
