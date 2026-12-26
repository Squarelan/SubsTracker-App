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

    // 默认每天仅一次：2 条规则 -> 2 条提醒（选最早 09:00）
    final oncePlan = buildLocalReminderPlan(
      subscriptions: subs,
      notificationHours: const ['09:30', '9', '09:30'],
      timezone: 'Asia/Shanghai',
      now: now,
      maxSlots: 60,
      serverId: 'srv-a',
    );
    expect(oncePlan.length, 2);
    expect(oncePlan.every((e) => e.subscriptionId == 'sub-1'), isTrue);
    expect(oncePlan.first.deepLink, 'substracker://sub/sub-1?serverId=srv-a');
    expect(oncePlan.first.scheduledAtUtc, DateTime.utc(2026, 12, 28, 1, 0));
    expect(oncePlan[1].scheduledAtUtc, DateTime.utc(2026, 12, 30, 1, 0));

    // 全局开启每时段重复：2 条规则 × 2 个时段 -> 4 条提醒
    final everyHourPlan = buildLocalReminderPlan(
      subscriptions: subs,
      notificationHours: const ['09:30', '9', '09:30'],
      timezone: 'Asia/Shanghai',
      now: now,
      maxSlots: 60,
      notifyEveryAllowedHour: true,
    );
    expect(everyHourPlan.length, 4);
    expect(everyHourPlan.first.deepLink, 'substracker://sub/sub-1');
    expect(everyHourPlan.first.scheduledAtUtc, DateTime.utc(2026, 12, 28, 1, 0));
    expect(everyHourPlan[1].scheduledAtUtc, DateTime.utc(2026, 12, 28, 1, 30));
    expect(everyHourPlan[2].scheduledAtUtc, DateTime.utc(2026, 12, 30, 1, 0));
  });

  test('repeatInWindow overrides global setting accurately', () {
    final expiry = DateTime.utc(2026, 12, 10, 8);
    final subs = [
      Subscription(
        id: 'a',
        name: 'a',
        expiryDate: expiry.toIso8601String(),
        reminderRules: const [
          ReminderRule(
            id: 'r',
            type: 'on_expiry',
            unit: 'days',
            value: 0,
            repeatInWindow: 'once',
          ),
        ],
      ),
    ];

    final pOnce = buildLocalReminderPlan(
      subscriptions: subs,
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      now: expiry,
      notifyEveryAllowedHour: true,
    );
    expect(pOnce.length, 1);
    expect(pOnce.first.scheduledAtUtc, DateTime.utc(2026, 12, 10, 9, 0));

    final pEvery = buildLocalReminderPlan(
      subscriptions: [
        Subscription(
          id: 'b',
          name: 'b',
          expiryDate: expiry.toIso8601String(),
          reminderRules: const [
            ReminderRule(
              id: 'r',
              type: 'on_expiry',
              unit: 'days',
              value: 0,
              repeatInWindow: 'every_hour',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      now: expiry,
      notifyEveryAllowedHour: false,
    );
    expect(pEvery.length, 2);
  });

  test('overdue after_expiry treats repeatInterval as hours and rolls past day 7', () {
    final expiry = DateTime.utc(2026, 12, 10, 8);
    final sub = Subscription(
      id: 'ov',
      name: 'Overdue',
      expiryDate: expiry.toIso8601String(),
      reminderRules: const [
        ReminderRule(
          id: 'r',
          type: 'after_expiry',
          unit: 'days',
          value: 0,
          repeatInterval: 24,
        ),
      ],
    );

    final plan2DaysLate = buildLocalReminderPlan(
      subscriptions: [sub],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: expiry.add(const Duration(days: 2)),
      maxSlots: 10,
    );
    expect(plan2DaysLate, isNotEmpty);
    expect(plan2DaysLate.length, 10);
    expect(plan2DaysLate.first.scheduledAtUtc, DateTime.utc(2026, 12, 12, 9, 0));

    final plan10DaysLate = buildLocalReminderPlan(
      subscriptions: [sub],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: expiry.add(const Duration(days: 10)),
      maxSlots: 5,
    );
    expect(plan10DaysLate.length, 5);
    expect(plan10DaysLate.first.scheduledAtUtc, DateTime.utc(2026, 12, 20, 9, 0));

    // repeatInterval=6h with single daily 09:00 slot fires every day (not day 1 & day 7)
    final plan6h = buildLocalReminderPlan(
      subscriptions: [
        Subscription(
          id: 'ov6',
          name: 'Overdue6',
          expiryDate: expiry.toIso8601String(),
          reminderRules: const [
            ReminderRule(
              id: 'r6',
              type: 'after_expiry',
              unit: 'days',
              value: 0,
              repeatInterval: 6,
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: expiry,
      maxSlots: 3,
    );
    expect(
      plan6h.map((e) => e.scheduledAtUtc).toList(),
      [
        DateTime.utc(2026, 12, 10, 9, 0),
        DateTime.utc(2026, 12, 11, 9, 0),
        DateTime.utc(2026, 12, 12, 9, 0),
      ],
    );
  });

  test('DST spring-forward and fall-back produce no duplicate timestamps', () {
    // 2026-11-01 America/New_York fall-back
    final plan = buildLocalReminderPlan(
      subscriptions: const [
        Subscription(
          id: 'dst',
          name: 'DST Sub',
          expiryDate: '2026-11-02T12:00:00Z',
          reminderRules: [
            ReminderRule(
              id: 'r',
              type: 'before_expiry',
              value: 3,
              unit: 'days',
              matchMode: 'range',
            ),
          ],
        ),
      ],
      notificationHours: const ['01:30'],
      timezone: 'America/New_York',
      now: DateTime.utc(2026, 10, 29, 0, 0),
      maxSlots: 20,
    );
    final minutes = plan.map((e) => e.scheduledAtUtc.millisecondsSinceEpoch ~/ 60000).toSet();
    expect(minutes.length, plan.length);
    expect(plan, isNotEmpty);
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
      plan.where((e) => e.subscriptionId == 'overdue-active'),
      isNotEmpty,
    );
  });
}
