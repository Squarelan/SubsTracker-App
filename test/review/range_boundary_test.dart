import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/local_reminder_scheduler.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/subscription.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10, 8);
  final slot = DateTime.utc(2026, 12, 10, 9);
  for (final (unit, value, distance) in [
    ('days', 3, Duration.zero),
    ('days', 45, const Duration(days: 40)),
    ('hours', 24, const Duration(hours: 20)),
  ]) {
    test(
      'range $value $unit, distance $distance includes the next eligible slot',
      () {
        final plan = buildLocalReminderPlan(
          subscriptions: [
            Subscription(
              id: 's1',
              name: 'Demo',
              expiryDate: slot.add(distance).toIso8601String(),
              reminderRules: [
                ReminderRule(
                  id: 'r1',
                  type: 'before_expiry',
                  value: value,
                  unit: unit,
                  matchMode: 'range',
                  repeatInWindow: unit == 'days' ? 'once' : null,
                ),
              ],
            ),
          ],
          notificationHours: const ['09:00'],
          timezone: 'UTC',
          now: now,
          maxSlots: 60,
        );
        final next = plan.isEmpty ? null : plan.first.scheduledAtUtc.toUtc();
        expect(next, slot, reason: 'first eligible slot should not be skipped');
      },
    );
  }
}
