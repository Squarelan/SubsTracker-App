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
  test('每天一次：首个时段已触发，刷新后不应再安排当天第二个时段', () async {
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
      subscriptions: const [
        Subscription(
          id: 's1',
          name: 'Demo',
          expiryDate: '2026-12-10T00:00:00Z',
          reminderRules: [
            ReminderRule(
              id: 'r1',
              type: 'on_expiry',
              value: 0,
              unit: 'days',
              repeatInWindow: 'once',
            ),
          ],
        ),
      ],
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );

    await sync();
    expect(
      gateway.pending.values.single.scheduledAtUtc,
      DateTime.utc(2026, 12, 10, 9),
    );
    // 模拟系统在 09:00 投递完毕，已触发的通知不再属于待发队列。
    gateway.pending.clear();
    now = DateTime.utc(2026, 12, 10, 10);
    await sync();
    expect(
      gateway.pending.values.map((r) => r.scheduledAtUtc).toList(),
      isEmpty,
    );
  });
}
