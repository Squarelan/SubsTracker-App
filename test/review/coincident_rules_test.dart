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
  for (final reversed in [false, true]) {
    test('两个每天一次的规则命中同一时刻，刷新后不重复；反序=$reversed', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gateway = _FakeGateway();
      var now = DateTime.utc(2026, 12, 10, 8);
      final scheduler = ScheduleReconciler(
        prefs: prefs,
        gateway: gateway,
        nowProvider: () => now,
      )..setActiveSession('A', 1);
      const rules = [
        ReminderRule(
          id: 'r3',
          type: 'before_expiry',
          unit: 'days',
          value: 3,
          matchMode: 'range',
          repeatInWindow: 'once',
        ),
        ReminderRule(
          id: 'r1',
          type: 'before_expiry',
          unit: 'days',
          value: 1,
          matchMode: 'exact',
          repeatInWindow: 'once',
        ),
      ];
      Future<ReconcileResult> sync() => scheduler.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: '2026-12-11T00:00:00Z',
            reminderRules: reversed ? rules.reversed.toList() : rules,
          ),
        ],
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      List<DateTime> pending() =>
          gateway.pending.values.map((e) => e.scheduledAtUtc).toList()..sort();
      await sync();
      final first = DateTime.utc(2026, 12, 10, 9);
      final expirySlot = DateTime.utc(2026, 12, 11, 9);
      bool isSameDay(DateTime t) =>
          t.year == 2026 && t.month == 12 && t.day == 10;
      bool isExpiryDay(DateTime t) =>
          t.year == 2026 && t.month == 12 && t.day == 11;
      final initialAll = pending();
      final initialSameDay = initialAll.where(isSameDay).toList();
      final initialExpiryDay = initialAll.where(isExpiryDay).toList();
      gateway.pending.removeWhere(
        (_, r) => r.scheduledAtUtc.isAtSameMomentAs(first),
      );
      now = DateTime.utc(2026, 12, 10, 10);
      await sync();
      final refreshedAll = pending();
      final refreshedSameDay = refreshedAll.where(isSameDay).toList();
      final refreshedExpiryDay = refreshedAll.where(isExpiryDay).toList();
      expect(
        [initialSameDay, refreshedSameDay],
        [
          [first],
          <DateTime>[],
        ],
      );
      expect(
        [initialExpiryDay, refreshedExpiryDay],
        [
          [expirySlot],
          [expirySlot],
        ],
      );
    });
  }
}
