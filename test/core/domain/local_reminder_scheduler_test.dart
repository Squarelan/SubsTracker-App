import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/local_reminder_scheduler.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/subscription.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 0, 0);

  test('buildLocalReminderPlan handles HH:mm slots, dedupe, and active filter', () {
    final subs = [
      const Subscription(
        id: 'sub-1',
        name: 'iCloud+',
        expiryDate: '2026-12-30T08:00:00Z',
        amount: 21,
        currency: 'CNY',
        isActive: true,
        reminderRules: [
          ReminderRule(
            id: 'r1',
            type: 'before_expiry',
            value: 2,
            unit: 'days',
            matchMode: 'exact',
          ),
          ReminderRule(
            id: 'r2',
            type: 'on_expiry',
            value: 0,
            unit: 'days',
          ),
        ],
      ),
      const Subscription(
        id: 'sub-inactive',
        name: 'Paused',
        expiryDate: '2026-12-28T08:00:00Z',
        isActive: false,
      ),
      const Subscription(
        id: 'sub-muted',
        name: 'Muted',
        expiryDate: '2026-12-29T08:00:00Z',
        isActive: true,
        reminderRules: [
          ReminderRule(
            id: 'rm',
            type: 'before_expiry',
            value: 1,
            unit: 'days',
            isEnabled: false,
          ),
        ],
      ),
    ];

    final plan = buildLocalReminderPlan(
      subscriptions: subs,
      notificationHours: const ['09:30', '9', '09:30'],
      timezone: 'Asia/Shanghai',
      now: now,
      maxSlots: 60,
    );

    expect(plan.length, 4);
    expect(plan.every((e) => e.subscriptionId == 'sub-1'), isTrue);
    expect(plan.first.deepLink, 'substracker://sub/sub-1');
    // 09:00 Asia/Shanghai == 01:00 UTC, sorted ascending before 09:30
    expect(plan.first.scheduledAtUtc, DateTime.utc(2026, 12, 28, 1, 0));
    expect(plan[1].scheduledAtUtc, DateTime.utc(2026, 12, 28, 1, 30));
    expect(plan[2].scheduledAtUtc, DateTime.utc(2026, 12, 30, 1, 0));
  });

  test('buildLocalReminderPlan defaults empty or wildcard hours to 09:00 and caps slots', () {
    final subs = List.generate(
      15,
      (i) => Subscription(
        id: 's-$i',
        name: 'Sub $i',
        expiryDate: '2027-01-10T08:00:00Z',
        isActive: true,
        reminderRules: const [
          ReminderRule(
            id: 'range',
            type: 'before_expiry',
            value: 10,
            unit: 'days',
            matchMode: 'range',
          ),
        ],
      ),
    );

    final plan = buildLocalReminderPlan(
      subscriptions: subs,
      notificationHours: const ['*'],
      timezone: 'UTC',
      now: now,
      maxSlots: 60,
    );

    expect(plan.length, 60);
    expect(plan.first.scheduledAtUtc.hour, 9);
    expect(plan.first.scheduledAtUtc.minute, 0);
    for (var i = 1; i < plan.length; i++) {
      expect(
        plan[i].scheduledAtUtc.isBefore(plan[i - 1].scheduledAtUtc),
        isFalse,
      );
    }
  });

  test('buildLocalReminderPlan skips acknowledged after_expiry rules and supports legacy hours', () {
    final subs = [
      const Subscription(
        id: 'overdue-acked',
        name: 'Acked',
        expiryDate: '2026-12-26T00:00:00Z',
        isActive: true,
        reminderRules: [
          ReminderRule(
            id: 'a1',
            type: 'after_expiry',
            value: 1,
            unit: 'days',
            acknowledgedAt: '2026-12-26T05:00:00Z',
          ),
        ],
      ),
      const Subscription(
        id: 'overdue-active',
        name: 'Overdue',
        expiryDate: '2026-12-26T00:00:00Z',
        isActive: true,
        reminderRules: [
          ReminderRule(
            id: 'a2',
            type: 'after_expiry',
            value: 1,
            unit: 'days',
          ),
        ],
      ),
      const Subscription(
        id: 'legacy-h',
        name: 'LegacyHours',
        expiryDate: '2026-12-27T12:00:00Z',
        isActive: true,
        reminderUnit: 'hours',
        reminderValue: 6,
      ),
    ];

    final plan = buildLocalReminderPlan(
      subscriptions: subs,
      notificationHours: const ['08:00'],
      timezone: 'UTC',
      now: now,
      maxSlots: 60,
    );

    expect(plan.any((e) => e.subscriptionId == 'overdue-acked'), isFalse);
    expect(
      plan.any(
        (e) =>
            e.subscriptionId == 'legacy-h' &&
            e.scheduledAtUtc == DateTime.utc(2026, 12, 27, 6, 0),
      ),
      isTrue,
    );
    expect(
      plan.where((e) => e.subscriptionId == 'overdue-active').length,
      lessThanOrEqualTo(7),
    );
  });
}
