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
  final fixedNow = DateTime.utc(2026, 12, 10, 8, 0);

  List<Subscription> makeSubs(String id, String name) => [
        Subscription(
          id: id,
          name: name,
          expiryDate: '2026-12-12T08:00:00Z',
          isActive: true,
          reminderRules: const [
            ReminderRule(
              id: 'r1',
              type: 'on_expiry',
              value: 0,
              unit: 'days',
            ),
          ],
        ),
      ];

  test('reconcile replaces old server schedules on switch', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => fixedNow,
    );

    reconciler.setActiveSession('A', 1);
    final resA = await reconciler.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: makeSubs('s-1', 'Cloud A'),
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(resA.scheduledCount, 1);
    expect(gw.pending.values.single.subscriptionName, 'Cloud A');

    reconciler.setActiveSession('B', 2);
    final resB = await reconciler.reconcile(
      serverId: 'B',
      epoch: 2,
      subscriptions: makeSubs('s-1', 'Cloud B'),
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(resB.scheduledCount, 1);
    expect(resB.cancelledCount, 1);
    expect(gw.pending.values.single.subscriptionName, 'Cloud B');
    expect(gw.pending.values.single.deepLink, contains('serverId=B'));
  });

  test('disableAndClearAll racing with in-flight reconcile ends with zero pending',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway()..scheduleGate = Completer<void>();
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => fixedNow,
    );

    reconciler.setActiveSession('A', 1);
    final syncFuture = reconciler.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: makeSubs('s-1', 'Cloud A'),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final disableFuture = reconciler.disableAndClearAll();
    gw.scheduleGate!.complete();

    final res = await syncFuture;
    await disableFuture;

    expect(res.skipped, isTrue);
    expect(gw.pending, isEmpty);
    expect(reconciler.lastScheduledCount, 0);
  });

  test('force reconcile never bypasses disabled switch', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway()..enabled = false;
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => fixedNow,
    );

    reconciler.setActiveSession('A', 1);
    final res = await reconciler.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: makeSubs('s-1', 'Cloud A'),
      notificationHours: const ['09:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
      force: true,
    );
    expect(res.skipped, isTrue);
    expect(gw.pending, isEmpty);
  });
}
