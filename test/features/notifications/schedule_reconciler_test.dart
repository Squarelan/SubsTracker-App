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

  test('once ledger covers post-slot sync, failure, cancel, restart, rule edit, tz change and cross-day',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    var now = DateTime.utc(2026, 12, 10, 10);

    List<Subscription> onceSubs({
      String expiry = '2026-12-10T00:00:00Z',
      String repeatMode = 'once',
    }) =>
        [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: expiry,
            isActive: true,
            reminderRules: [
              ReminderRule(
                id: 'r1',
                type: 'on_expiry',
                value: 0,
                unit: 'days',
                repeatInWindow: repeatMode,
              ),
            ],
          ),
        ];

    // 1. 首次同步在首个时段之后：仍应安排当天第二个时段 18:00
    final r1 = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => now,
    )..setActiveSession('A', 1);
    await r1.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: onceSubs(),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(
      gw.pending.values.map((e) => e.scheduledAtUtc).toList(),
      [DateTime.utc(2026, 12, 10, 18)],
    );

    // 2. 排程失败不标为已消费：08:00 失败后 10:00 重试应安排 18:00
    final prefsFail = await SharedPreferences.getInstance();
    await prefsFail.clear();
    final gwFail = _FakeGateway()..failAllSchedules = true;
    now = DateTime.utc(2026, 12, 10, 8);
    final rFail = ScheduleReconciler(
      prefs: prefsFail,
      gateway: gwFail,
      nowProvider: () => now,
    )..setActiveSession('A', 1);
    await rFail.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: onceSubs(),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(gwFail.pending, isEmpty);
    expect(
      rFail.readLedgerSnapshot('A').single.status,
      ReminderDeliveryState.failed,
    );
    gwFail.failAllSchedules = false;
    now = DateTime.utc(2026, 12, 10, 10);
    await rFail.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: onceSubs(),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(
      gwFail.pending.values.map((e) => e.scheduledAtUtc).toList(),
      [DateTime.utc(2026, 12, 10, 18)],
    );

    // 3. 触发前取消不标为已消费：08:00 排好 09:00，08:30 关闭，10:00 重新启用应排 18:00
    await prefsFail.clear();
    final gwCancel = _FakeGateway();
    now = DateTime.utc(2026, 12, 10, 8);
    final rCancel = ScheduleReconciler(
      prefs: prefsFail,
      gateway: gwCancel,
      nowProvider: () => now,
    )..setActiveSession('A', 1);
    await rCancel.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: onceSubs(),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    now = DateTime.utc(2026, 12, 10, 8, 30);
    await rCancel.disableAndClearAll();
    expect(
      rCancel.readLedgerSnapshot('A').single.status,
      ReminderDeliveryState.cancelled,
    );
    gwCancel.enabled = true;
    now = DateTime.utc(2026, 12, 10, 10);
    await rCancel.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: onceSubs(),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(
      gwCancel.pending.values.map((e) => e.scheduledAtUtc).toList(),
      [DateTime.utc(2026, 12, 10, 18)],
    );

    // 4. 应用重启后仍抑制当天第二个时段
    await prefsFail.clear();
    final gwRestart = _FakeGateway();
    now = DateTime.utc(2026, 12, 10, 8);
    final rBefore = ScheduleReconciler(
      prefs: prefsFail,
      gateway: gwRestart,
      nowProvider: () => now,
    )..setActiveSession('A', 1);
    await rBefore.reconcile(
      serverId: 'A',
      epoch: 1,
      subscriptions: onceSubs(),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    gwRestart.pending.clear();
    now = DateTime.utc(2026, 12, 10, 10);
    final rAfterRestart = ScheduleReconciler(
      prefs: prefsFail,
      gateway: gwRestart,
      nowProvider: () => now,
    )..setActiveSession('A', 2);
    await rAfterRestart.reconcile(
      serverId: 'A',
      epoch: 2,
      subscriptions: onceSubs(),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(gwRestart.pending, isEmpty);

    // 5. 切换为 every_hour 或修改到期日（续费）或切换时区 -> 不被旧 consumed 抑制
    await rAfterRestart.reconcile(
      serverId: 'A',
      epoch: 2,
      subscriptions: onceSubs(repeatMode: 'every_hour'),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(
      gwRestart.pending.values.map((e) => e.scheduledAtUtc).toList(),
      [DateTime.utc(2026, 12, 10, 18)],
    );

    gwRestart.pending.clear();
    await rAfterRestart.reconcile(
      serverId: 'A',
      epoch: 2,
      subscriptions: onceSubs(expiry: '2026-12-10T01:00:00Z'),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(gwRestart.pending, isNotEmpty);

    gwRestart.pending.clear();
    await rAfterRestart.reconcile(
      serverId: 'A',
      epoch: 2,
      subscriptions: onceSubs(),
      notificationHours: const ['19:00', '20:00'],
      timezone: 'Asia/Shanghai',
      notifyEveryAllowedHour: false,
    );
    expect(gwRestart.pending, isNotEmpty);

    // 6. 跨日（12-11）不被 12-10 的 consumed 抑制
    gwRestart.pending.clear();
    now = DateTime.utc(2026, 12, 11, 8);
    await rAfterRestart.reconcile(
      serverId: 'A',
      epoch: 2,
      subscriptions: onceSubs(expiry: '2026-12-11T00:00:00Z'),
      notificationHours: const ['09:00', '18:00'],
      timezone: 'UTC',
      notifyEveryAllowedHour: false,
    );
    expect(
      gwRestart.pending.values.map((e) => e.scheduledAtUtc).toList(),
      [DateTime.utc(2026, 12, 11, 9)],
    );
  });

  group('overdue repeatInterval persistence', () {
    List<Subscription> overdueSubs({
      String expiry = '2026-12-08T00:00:00Z',
      int repeatHours = 6,
      String unit = 'days',
    }) =>
        [
          Subscription(
            id: 's1',
            name: 'Overdue Demo',
            expiryDate: expiry,
            isActive: true,
            reminderRules: [
              ReminderRule(
                id: 'r1',
                type: 'after_expiry',
                value: 0,
                unit: unit,
                repeatInterval: repeatHours,
              ),
            ],
          ),
        ];

    DateTime firstPending(Map<int, ScheduledLocalReminder> pending) =>
        (pending.values.map((e) => e.scheduledAtUtc).toList()..sort()).first;

    test('survives restart for 6h and 48h intervals', () async {
      for (final hours in [6, 48]) {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final gw = _FakeGateway();
        var now = DateTime.utc(2026, 12, 10, 8);

        final r1 = ScheduleReconciler(
          prefs: prefs,
          gateway: gw,
          nowProvider: () => now,
        )..setActiveSession('A', 1);
        await r1.reconcile(
          serverId: 'A',
          epoch: 1,
          subscriptions: overdueSubs(repeatHours: hours),
          notificationHours: const ['09:00', '11:00', '18:00'],
          timezone: 'UTC',
          notifyEveryAllowedHour: false,
        );
        expect(firstPending(gw.pending), DateTime.utc(2026, 12, 10, 9));

        // 模拟进程重启 + 09:00 已触发
        gw.pending.clear();
        now = DateTime.utc(2026, 12, 10, 10);
        final r2 = ScheduleReconciler(
          prefs: prefs,
          gateway: gw,
          nowProvider: () => now,
        )..setActiveSession('A', 2);
        await r2.reconcile(
          serverId: 'A',
          epoch: 2,
          subscriptions: overdueSubs(repeatHours: hours),
          notificationHours: const ['09:00', '11:00', '18:00'],
          timezone: 'UTC',
          notifyEveryAllowedHour: false,
        );
        final next = firstPending(gw.pending);
        expect(
          next.difference(DateTime.utc(2026, 12, 10, 9)).inHours,
          greaterThanOrEqualTo(hours),
        );
      }
    });

    test('retains latest consumed entry across 720h (30d) interval past 7-day prune',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gw = _FakeGateway();
      var now = DateTime.utc(2026, 12, 10, 8);
      final r = ScheduleReconciler(
        prefs: prefs,
        gateway: gw,
        nowProvider: () => now,
      )..setActiveSession('A', 1);

      await r.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 720),
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(firstPending(gw.pending), DateTime.utc(2026, 12, 10, 9));

      // 第 10 天与第 20 天刷新（远超旧 7 天清理窗口），仍必须遵守 720h 至 2027-01-09 09:00
      for (final syncDay in [20, 30]) {
        now = DateTime.utc(2026, 12, syncDay, 10);
        gw.pending.clear();
        await r.reconcile(
          serverId: 'A',
          epoch: 1,
          subscriptions: overdueSubs(repeatHours: 720),
          notificationHours: const ['09:00', '18:00'],
          timezone: 'UTC',
          notifyEveryAllowedHour: false,
        );
        expect(
          firstPending(gw.pending),
          DateTime.utc(2027, 1, 9, 9),
          reason: 'day $syncDay sync dropped 720h lastEmitted',
        );
      }
    });

    test('failed, cancelled and un-due future schedules never act as delivered',
        () async {
      // 1) 失败排程不计为已投递
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gwFail = _FakeGateway()..failAllSchedules = true;
      var now = DateTime.utc(2026, 12, 10, 8);
      final rFail = ScheduleReconciler(
        prefs: prefs,
        gateway: gwFail,
        nowProvider: () => now,
      )..setActiveSession('A', 1);
      await rFail.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 6),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      gwFail.failAllSchedules = false;
      now = DateTime.utc(2026, 12, 10, 10);
      await rFail.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 6),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(firstPending(gwFail.pending), DateTime.utc(2026, 12, 10, 11));

      // 2) 触发前撤销不计为已投递
      await prefs.clear();
      final gwCancel = _FakeGateway();
      now = DateTime.utc(2026, 12, 10, 8);
      final rCancel = ScheduleReconciler(
        prefs: prefs,
        gateway: gwCancel,
        nowProvider: () => now,
      )..setActiveSession('A', 1);
      await rCancel.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 6),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      now = DateTime.utc(2026, 12, 10, 8, 30);
      await rCancel.disableAndClearAll();
      gwCancel.enabled = true;
      now = DateTime.utc(2026, 12, 10, 10);
      await rCancel.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 6),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(firstPending(gwCancel.pending), DateTime.utc(2026, 12, 10, 11));

      // 3) 尚未到期的 scheduled（08:30 刷新 09:00）不计为已投递
      await prefs.clear();
      final gwFuture = _FakeGateway();
      now = DateTime.utc(2026, 12, 10, 8);
      final rFuture = ScheduleReconciler(
        prefs: prefs,
        gateway: gwFuture,
        nowProvider: () => now,
      )..setActiveSession('A', 1);
      await rFuture.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 6),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      now = DateTime.utc(2026, 12, 10, 8, 30);
      await rFuture.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 6),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      final sorted = gwFuture.pending.values
          .map((e) => e.scheduledAtUtc)
          .toList()
        ..sort();
      expect(sorted.take(2).toList(), [
        DateTime.utc(2026, 12, 10, 9),
        DateTime.utc(2026, 12, 10, 18),
      ]);
    });

    test('isolates server switch, honors rule edits and resets on renewal',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gw = _FakeGateway();
      var now = DateTime.utc(2026, 12, 10, 8);
      final r = ScheduleReconciler(
        prefs: prefs,
        gateway: gw,
        nowProvider: () => now,
      )..setActiveSession('A', 1);

      await r.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: overdueSubs(repeatHours: 48),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      now = DateTime.utc(2026, 12, 10, 10);

      // 切服 B：不受 A 已投递时刻影响，当天 11:00 正常排程
      r.setActiveSession('B', 2);
      await r.reconcile(
        serverId: 'B',
        epoch: 2,
        subscriptions: overdueSubs(repeatHours: 48),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(firstPending(gw.pending), DateTime.utc(2026, 12, 10, 11));

      // 切回 A，将间隔从 48h 改为 6h：基于 09:00 排 18:00
      r.setActiveSession('A', 3);
      await r.reconcile(
        serverId: 'A',
        epoch: 3,
        subscriptions: overdueSubs(repeatHours: 6),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(firstPending(gw.pending), DateTime.utc(2026, 12, 10, 18));

      // 再从 6h 改回 48h：基于 09:00 排 12-12 09:00
      await r.reconcile(
        serverId: 'A',
        epoch: 3,
        subscriptions: overdueSubs(repeatHours: 48),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(firstPending(gw.pending), DateTime.utc(2026, 12, 12, 9));

      // 续费改变 expiryDate：旧周期已消费时刻不再抑制新周期
      await r.reconcile(
        serverId: 'A',
        epoch: 3,
        subscriptions: overdueSubs(
          expiry: '2026-12-09T00:00:00Z',
          repeatHours: 48,
        ),
        notificationHours: const ['09:00', '11:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(firstPending(gw.pending), DateTime.utc(2026, 12, 10, 11));
    });
  });

  group('coincident day-level rules alignment', () {
    List<DateTime> pendingTimes(_FakeGateway gw) =>
        gw.pending.values.map((e) => e.scheduledAtUtc).toList()..sort();

    test('disabling tightest rule falls back cleanly to remaining range rule',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gw = _FakeGateway();
      var now = DateTime.utc(2026, 12, 10, 8);
      final r = ScheduleReconciler(
        prefs: prefs,
        gateway: gw,
        nowProvider: () => now,
      )..setActiveSession('A', 1);

      List<Subscription> subs() => [
            const Subscription(
              id: 's1',
              name: 'Demo',
              expiryDate: '2026-12-11T00:00:00Z',
              reminderRules: [
                ReminderRule(
                  id: 'r3',
                  type: 'before_expiry',
                  value: 3,
                  unit: 'days',
                  matchMode: 'range',
                  repeatInWindow: 'once',
                  isEnabled: true,
                ),
                ReminderRule(
                  id: 'r1',
                  type: 'before_expiry',
                  value: 1,
                  unit: 'days',
                  matchMode: 'exact',
                  repeatInWindow: 'every_hour',
                  isEnabled: false,
                ),
              ],
            ),
          ];

      await r.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: subs(),
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      // range 规则对齐 Web 语义包含到期日（12-11），同日 12-10 仅 09:00
      expect(pendingTimes(gw), [
        DateTime.utc(2026, 12, 10, 9),
        DateTime.utc(2026, 12, 11, 9),
      ]);

      gw.pending.clear();
      now = DateTime.utc(2026, 12, 10, 10);
      await r.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: subs(),
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      // 12-10 18:00 被 once 抑制，到期日 12-11 09:00 保留
      expect(pendingTimes(gw), [DateTime.utc(2026, 12, 11, 9)]);
    });

    test('tighter rule window policy wins per local day without overriding other days',
        () async {
      // 场景 A：更紧 r1 = every_hour，更宽 r3 = once
      SharedPreferences.setMockInitialValues({});
      final prefsA = await SharedPreferences.getInstance();
      final gwA = _FakeGateway();
      final rA = ScheduleReconciler(
        prefs: prefsA,
        gateway: gwA,
        nowProvider: () => DateTime.utc(2026, 12, 9, 8),
      )..setActiveSession('A', 1);
      await rA.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: const [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: '2026-12-11T00:00:00Z',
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
                id: 'r1',
                type: 'before_expiry',
                value: 1,
                unit: 'days',
                matchMode: 'exact',
                repeatInWindow: 'every_hour',
              ),
            ],
          ),
        ],
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      // 12-09 仅命中 r3(once) -> 1 条；12-10 命中 r1(every_hour) 胜出 -> 2 条；12-11 到期日命中 r3(once) -> 1 条
      expect(pendingTimes(gwA), [
        DateTime.utc(2026, 12, 9, 9),
        DateTime.utc(2026, 12, 10, 9),
        DateTime.utc(2026, 12, 10, 18),
        DateTime.utc(2026, 12, 11, 9),
      ]);

      // 场景 B：更紧 r1 = once，更宽 r3 = every_hour
      await prefsA.clear();
      final gwB = _FakeGateway();
      var nowB = DateTime.utc(2026, 12, 9, 8);
      final rB = ScheduleReconciler(
        prefs: prefsA,
        gateway: gwB,
        nowProvider: () => nowB,
      )..setActiveSession('A', 1);
      List<Subscription> subsB() => const [
            Subscription(
              id: 's1',
              name: 'Demo',
              expiryDate: '2026-12-11T00:00:00Z',
              reminderRules: [
                ReminderRule(
                  id: 'r3',
                  type: 'before_expiry',
                  value: 3,
                  unit: 'days',
                  matchMode: 'range',
                  repeatInWindow: 'every_hour',
                ),
                ReminderRule(
                  id: 'r1',
                  type: 'before_expiry',
                  value: 1,
                  unit: 'days',
                  matchMode: 'exact',
                  repeatInWindow: 'once',
                ),
              ],
            ),
          ];
      await rB.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: subsB(),
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      // 12-09 仅命中 r3(every_hour) -> 2 条；12-10 命中 r1(once) 胜出 -> 1 条；12-11 到期日命中 r3(every_hour) -> 2 条
      expect(pendingTimes(gwB), [
        DateTime.utc(2026, 12, 9, 9),
        DateTime.utc(2026, 12, 9, 18),
        DateTime.utc(2026, 12, 10, 9),
        DateTime.utc(2026, 12, 11, 9),
        DateTime.utc(2026, 12, 11, 18),
      ]);

      // 12-10 上午触发后刷新（模拟重启）：12-10 18:00 仍被 r1(once) 抑制，12-11 保留
      gwB.pending.clear();
      nowB = DateTime.utc(2026, 12, 10, 10);
      final rBRestart = ScheduleReconciler(
        prefs: prefsA,
        gateway: gwB,
        nowProvider: () => nowB,
      )..setActiveSession('A', 2);
      await rBRestart.reconcile(
        serverId: 'A',
        epoch: 2,
        subscriptions: subsB(),
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(pendingTimes(gwB), [
        DateTime.utc(2026, 12, 11, 9),
        DateTime.utc(2026, 12, 11, 18),
      ]);
    });

    test('hour-level and independent overdue rules are NOT suppressed by day-level winner',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gw = _FakeGateway();
      final r = ScheduleReconciler(
        prefs: prefs,
        gateway: gw,
        nowProvider: () => DateTime.utc(2026, 12, 10, 8),
      )..setActiveSession('A', 1);

      await r.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: const [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: '2026-12-10T14:00:00Z',
            reminderRules: [
              ReminderRule(
                id: 'rDay',
                type: 'on_expiry',
                value: 0,
                unit: 'days',
                repeatInWindow: 'once',
              ),
              ReminderRule(
                id: 'rHour',
                type: 'before_expiry',
                value: 2,
                unit: 'hours',
                matchMode: 'exact',
              ),
              ReminderRule(
                id: 'rOverdue',
                type: 'after_expiry',
                value: 0,
                unit: 'days',
                repeatInterval: 24,
              ),
            ],
          ),
        ],
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );

      final byRule = <String, List<DateTime>>{};
      for (final item in gw.pending.values) {
        byRule.putIfAbsent(item.ruleId ?? '', () => []).add(item.scheduledAtUtc.toUtc());
      }
      for (final list in byRule.values) {
        list.sort();
      }
      // 日级 on_expiry(once)：仅 12-10 09:00，不含 18:00
      expect(byRule['rDay'], [DateTime.utc(2026, 12, 10, 9)]);
      // 小时级 before_expiry 2h：12-10 12:00，未被日级 once 压制
      expect(byRule['rHour'], [DateTime.utc(2026, 12, 10, 12)]);
      // 独立逾期规则（expiry=14:00Z，18:00 已逾期 4h）：未被压制
      expect(byRule['rOverdue'], isNotEmpty);
      expect(byRule['rOverdue']!.first, DateTime.utc(2026, 12, 10, 18));
      expect(
        byRule['rOverdue']!.any((t) => t.isAtSameMomentAs(DateTime.utc(2026, 12, 11, 18))),
        isTrue,
      );
    });

    test('renewal (changed expiryDate) resets coincident rule suppression',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gw = _FakeGateway();
      var now = DateTime.utc(2026, 12, 10, 8);
      final r = ScheduleReconciler(
        prefs: prefs,
        gateway: gw,
        nowProvider: () => now,
      )..setActiveSession('A', 1);

      const rules = [
        ReminderRule(
          id: 'r3',
          type: 'before_expiry',
          value: 3,
          unit: 'days',
          matchMode: 'range',
          repeatInWindow: 'once',
        ),
        ReminderRule(
          id: 'r1',
          type: 'before_expiry',
          value: 1,
          unit: 'days',
          matchMode: 'exact',
          repeatInWindow: 'once',
        ),
      ];

      await r.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: const [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: '2026-12-11T00:00:00Z',
            reminderRules: rules,
          ),
        ],
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );

      // 续费改为 12-12 到期：12-10 命中新周期 r3(once)，不应被旧周期 12-10 consumed 抑制
      gw.pending.clear();
      now = DateTime.utc(2026, 12, 10, 10);
      await r.reconcile(
        serverId: 'A',
        epoch: 1,
        subscriptions: const [
          Subscription(
            id: 's1',
            name: 'Demo',
            expiryDate: '2026-12-12T00:00:00Z',
            reminderRules: rules,
          ),
        ],
        notificationHours: const ['09:00', '18:00'],
        timezone: 'UTC',
        notifyEveryAllowedHour: false,
      );
      expect(pendingTimes(gw), [
        DateTime.utc(2026, 12, 10, 18),
        DateTime.utc(2026, 12, 11, 9),
        DateTime.utc(2026, 12, 12, 9),
      ]);
    });
  });
}
