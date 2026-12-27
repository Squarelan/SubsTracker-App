import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/local_reminder_scheduler.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/notifications/schedule_reconciler.dart';

class _FakeGateway implements LocalNotificationGateway {
  bool enabled = true;
  bool supported = true;
  final Map<int, ScheduledLocalReminder> pending = {};
  final List<int> cancelledIds = [];
  Completer<void>? scheduleGate;
  bool failAllSchedules = false;

  @override
  bool get isEnabled => enabled;

  @override
  bool get isSupported => supported;

  @override
  int get platformMaxSlots => 60;

  @override
  Future<void> setEnabledFlag(bool value) async {
    enabled = value;
  }

  @override
  Future<void> ensureInitialized() async {}

  @override
  Future<void> cancelById(int id) async {
    cancelledIds.add(id);
    pending.remove(id);
  }

  @override
  Future<void> cancelAllPending() async {
    pending.clear();
  }

  @override
  Future<bool> scheduleReminder(ScheduledLocalReminder reminder) async {
    if (scheduleGate != null) {
      await scheduleGate!.future;
    }
    if (failAllSchedules) return false;
    pending[reminder.id] = reminder;
    return true;
  }
}

void main() {
  for (final hours in [6, 48]) {
    test('逾期规则每 $hours 小时，刷新后仍需遵守间隔', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gateway = _FakeGateway();
      var now = DateTime.utc(2026, 12, 10, 8);
      final scheduler = ScheduleReconciler(
        prefs: prefs,
        gateway: gateway,
        nowProvider: () => now,
      )..setActiveSession('A', 1);
      Future<ReconcileResult> sync() => scheduler.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: '2026-12-08T00:00:00Z',
            reminderRules: [
              ReminderRule(
                id: 'r1',
                type: 'after_expiry',
                value: 0,
                unit: 'days',
                repeatInterval: hours,
              ),
            ],
          ),
        ],
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      DateTime next() =>
          (gateway.pending.values.map((e) => e.scheduledAtUtc).toList()..sort())
              .first;
      await sync();
      final first = DateTime.utc(2026, 12, 10, 9);
      expect(next(), first);
      gateway.pending.removeWhere(
        (_, r) => r.scheduledAtUtc.isAtSameMomentAs(first),
      );
      final plannedNext = next();
      expect(
        plannedNext.difference(first).inHours,
        greaterThanOrEqualTo(hours),
      );
      now = DateTime.utc(2026, 12, 10, 10);
      await sync();
      expect(
        next().difference(first).inHours,
        greaterThanOrEqualTo(hours),
        reason: '投递 $first，刷新前下一次为 $plannedNext，刷新后变成 ${next()}',
      );
    });
  }
}
