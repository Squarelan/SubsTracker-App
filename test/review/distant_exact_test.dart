import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/local_reminder_scheduler.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/subscription.dart';

void main() {
  for (final type in ['on_expiry', 'before_expiry']) {
    test('仅有一个远期固定提醒且容量充足，保留上一版行为 $type', () {
      final now = DateTime.utc(2026, 12, 10, 8);
      final expiry = DateTime.utc(2027, 3, 10);
      final lead = type == 'on_expiry' ? 0 : 3;
      final plan = buildLocalReminderPlan(
        subscriptions: [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: expiry.toIso8601String(),
            reminderRules: [
              ReminderRule(
                id: 'r1',
                type: type,
                unit: 'days',
                value: lead,
                matchMode: 'exact',
                repeatInWindow: 'once',
              ),
            ],
          ),
        ],
        notificationHours: const ['09:00'],
        timezone: 'UTC',
        now: now,
        maxSlots: 60,
      );
      expect(plan.map((it) => it.scheduledAtUtc.toUtc()).toList(), [
        expiry.subtract(Duration(days: lead)).add(const Duration(hours: 9)),
      ]);
    });
  }
}
