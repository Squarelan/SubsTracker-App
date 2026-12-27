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

  test('day-level before_expiry range includes expiry day and yields to on_expiry', () {
    final planRangeOnly = buildLocalReminderPlan(
      subscriptions: const [
        Subscription(
          id: 'r-only',
          name: 'RangeOnly',
          expiryDate: '2026-12-10T12:00:00Z',
          reminderRules: [
            ReminderRule(
              id: 'r3',
              type: 'before_expiry',
              value: 3,
              unit: 'days',
              matchMode: 'range',
              repeatInWindow: 'once',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: DateTime.utc(2026, 12, 10, 8),
    );
    expect(planRangeOnly.length, 1);
    expect(planRangeOnly.single.scheduledAtUtc, DateTime.utc(2026, 12, 10, 9));
    expect(planRangeOnly.single.title, '今日到期提醒');
    expect(planRangeOnly.single.body, contains(' 今天到期'));

    final planWithOnExpiry = buildLocalReminderPlan(
      subscriptions: const [
        Subscription(
          id: 'r-both',
          name: 'RangeAndOn',
          expiryDate: '2026-12-10T12:00:00Z',
          reminderRules: [
            ReminderRule(
              id: 'r3',
              type: 'before_expiry',
              value: 3,
              unit: 'days',
              matchMode: 'range',
              repeatInWindow: 'once',
            ),
            ReminderRule(
              id: 'r0',
              type: 'on_expiry',
              value: 0,
              unit: 'days',
              repeatInWindow: 'once',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: DateTime.utc(2026, 12, 10, 8),
    );
    expect(planWithOnExpiry.length, 1);
    expect(planWithOnExpiry.single.ruleId, 'r0');
    expect(planWithOnExpiry.single.title, '今日到期提醒');
    expect(planWithOnExpiry.single.body, contains(' 今天到期'));
  });

  test('huge day-level range (value 3650) is bounded to horizon and maxSlots', () {
    final plan = buildLocalReminderPlan(
      subscriptions: [
        Subscription(
          id: 'huge',
          name: 'HugeRange',
          expiryDate: DateTime.utc(2026, 12, 10, 9)
              .add(const Duration(days: 1000))
              .toIso8601String(),
          reminderRules: const [
            ReminderRule(
              id: 'r-huge',
              type: 'before_expiry',
              value: 3650,
              unit: 'days',
              matchMode: 'range',
              repeatInWindow: 'once',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: DateTime.utc(2026, 12, 10, 8),
      horizonDays: 30,
      maxSlots: 20,
    );
    expect(plan.length, 20);
    expect(plan.first.scheduledAtUtc, DateTime.utc(2026, 12, 10, 9));
    expect(plan.last.scheduledAtUtc, DateTime.utc(2026, 12, 29, 9));
  });

  test('hour-level before_expiry range honors explicit slots vs wildcard', () {
    final expiry = DateTime.utc(2026, 12, 12, 8);
    final baseSub = Subscription(
      id: 'h48',
      name: 'HourRange48',
      expiryDate: expiry.toIso8601String(),
      reminderRules: const [
        ReminderRule(
          id: 'rh',
          type: 'before_expiry',
          value: 48,
          unit: 'hours',
          matchMode: 'range',
        ),
      ],
    );

    final explicitPlan = buildLocalReminderPlan(
      subscriptions: [baseSub],
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      now: DateTime.utc(2026, 12, 10, 8),
      maxSlots: 60,
    );
    expect(
      explicitPlan.map((e) => e.scheduledAtUtc).toList(),
      [
        DateTime.utc(2026, 12, 10, 9),
        DateTime.utc(2026, 12, 10, 18),
        DateTime.utc(2026, 12, 11, 9),
        DateTime.utc(2026, 12, 11, 18),
      ],
    );

    final wildcardPlan = buildLocalReminderPlan(
      subscriptions: [baseSub],
      notificationHours: const ['*'],
      timezone: 'UTC',
      now: DateTime.utc(2026, 12, 10, 8),
      maxSlots: 5,
    );
    expect(
      wildcardPlan.map((e) => e.scheduledAtUtc).toList(),
      [
        DateTime.utc(2026, 12, 10, 9),
        DateTime.utc(2026, 12, 10, 10),
        DateTime.utc(2026, 12, 10, 11),
        DateTime.utc(2026, 12, 10, 12),
        DateTime.utc(2026, 12, 10, 13),
      ],
    );
  });

  test('day 60 and day 61 fixed-date rules schedule while range stays bounded to horizon', () {
    final anchor = DateTime.utc(2026, 12, 10, 8);
    final day60 = DateTime.utc(2026, 12, 10).add(const Duration(days: 60));
    final day61 = DateTime.utc(2026, 12, 10).add(const Duration(days: 61));
    final day90 = DateTime.utc(2026, 12, 10).add(const Duration(days: 90));

    final plan = buildLocalReminderPlan(
      subscriptions: [
        Subscription(
          id: 'd60-exact',
          name: 'D60',
          expiryDate: day60.add(const Duration(days: 3)).toIso8601String(),
          reminderRules: const [
            ReminderRule(
              id: 'r60',
              type: 'before_expiry',
              value: 3,
              unit: 'days',
              matchMode: 'exact',
              repeatInWindow: 'once',
            ),
          ],
        ),
        Subscription(
          id: 'd61-on',
          name: 'D61',
          expiryDate: day61.toIso8601String(),
          reminderRules: const [
            ReminderRule(
              id: 'r61',
              type: 'on_expiry',
              value: 0,
              unit: 'days',
              repeatInWindow: 'once',
            ),
          ],
        ),
        Subscription(
          id: 'd90-range',
          name: 'D90Range',
          expiryDate: day90.toIso8601String(),
          reminderRules: const [
            ReminderRule(
              id: 'rr',
              type: 'before_expiry',
              value: 100,
              unit: 'days',
              matchMode: 'range',
              repeatInWindow: 'once',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: anchor,
      horizonDays: 60,
      maxSlots: 120,
    );

    expect(
      plan
          .where((e) => e.subscriptionId == 'd60-exact')
          .map((e) => e.scheduledAtUtc)
          .toList(),
      [day60.add(const Duration(hours: 9))],
    );
    expect(
      plan
          .where((e) => e.subscriptionId == 'd61-on')
          .map((e) => e.scheduledAtUtc)
          .toList(),
      [day61.add(const Duration(hours: 9))],
    );
    final rangeDates = plan
        .where((e) => e.subscriptionId == 'd90-range')
        .map((e) => e.scheduledAtUtc)
        .toList();
    expect(rangeDates, isNotEmpty);
    expect(rangeDates.last, day60.add(const Duration(hours: 9)));
  });

  test('annual fixed-date reminders, non-UTC DST timezones, and distant coincident dedupe', () {
    final anchor = DateTime.utc(2026, 12, 10, 8);
    final annualExpiry = DateTime.utc(2027, 12, 10);

    final annualPlan = buildLocalReminderPlan(
      subscriptions: [
        Subscription(
          id: 'annual',
          name: 'Annual',
          expiryDate: annualExpiry.toIso8601String(),
          reminderRules: const [
            ReminderRule(
              id: 'r7',
              type: 'before_expiry',
              value: 7,
              unit: 'days',
              matchMode: 'exact',
              repeatInWindow: 'once',
            ),
            ReminderRule(
              id: 'r0',
              type: 'on_expiry',
              value: 0,
              unit: 'days',
              repeatInWindow: 'once',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00'],
      timezone: 'Asia/Shanghai',
      now: anchor,
      maxSlots: 60,
    );
    // Asia/Shanghai is UTC+8: 09:00 local == 01:00 UTC
    expect(
      annualPlan.map((e) => e.scheduledAtUtc).toList(),
      [
        DateTime.utc(2027, 12, 3, 1),
        DateTime.utc(2027, 12, 10, 1),
      ],
    );

    // 2027-03-15 America/New_York is EDT (UTC-4) after spring-forward on 2027-03-14.
    final dstDistantPlan = buildLocalReminderPlan(
      subscriptions: const [
        Subscription(
          id: 'ny',
          name: 'NY Distant',
          expiryDate: '2027-03-15T12:00:00Z',
          reminderRules: [
            ReminderRule(
              id: 'r-on',
              type: 'on_expiry',
              value: 0,
              unit: 'days',
              repeatInWindow: 'once',
            ),
            ReminderRule(
              id: 'r-ex0',
              type: 'before_expiry',
              value: 0,
              unit: 'days',
              matchMode: 'exact',
              repeatInWindow: 'once',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00'],
      timezone: 'America/New_York',
      now: anchor,
      maxSlots: 60,
    );
    expect(dstDistantPlan.length, 1);
    // rank=0 与 exactPriority=0 平局时按 rule.id 字典序稳定选出 r-ex0
    expect(dstDistantPlan.single.ruleId, 'r-ex0');
    expect(dstDistantPlan.single.scheduledAtUtc, DateTime.utc(2027, 3, 15, 13));
  });

  test('distant fixed-date reminder yields to nearer items when maxSlots is full', () {
    final anchor = DateTime.utc(2026, 12, 10, 8);
    final day90 = DateTime.utc(2026, 12, 10).add(const Duration(days: 90));
    final distant = Subscription(
      id: 'distant',
      name: 'Distant',
      expiryDate: day90.toIso8601String(),
      reminderRules: const [
        ReminderRule(
          id: 'r-far',
          type: 'on_expiry',
          value: 0,
          unit: 'days',
          repeatInWindow: 'once',
        ),
      ],
    );

    List<Subscription> makeNearSubs(int count) => List.generate(
          count,
          (i) => Subscription(
            id: 'near-$i',
            name: 'Near $i',
            expiryDate: DateTime.utc(2026, 12, 11 + i).toIso8601String(),
            reminderRules: const [
              ReminderRule(
                id: 'r-near',
                type: 'on_expiry',
                value: 0,
                unit: 'days',
                repeatInWindow: 'once',
              ),
            ],
          ),
        );

    final fullPlan = buildLocalReminderPlan(
      subscriptions: [...makeNearSubs(5), distant],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: anchor,
      maxSlots: 5,
    );
    expect(fullPlan.length, 5);
    expect(fullPlan.any((e) => e.subscriptionId == 'distant'), isFalse);

    final roomPlan = buildLocalReminderPlan(
      subscriptions: [...makeNearSubs(3), distant],
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      now: anchor,
      maxSlots: 5,
    );
    expect(roomPlan.length, 4);
    expect(roomPlan.last.subscriptionId, 'distant');
    expect(roomPlan.last.scheduledAtUtc, day90.add(const Duration(hours: 9)));
  });
}
