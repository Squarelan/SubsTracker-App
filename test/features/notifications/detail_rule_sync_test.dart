import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/domain/local_reminder_scheduler.dart';
import 'package:substracker_app/core/domain/widget_snapshot.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/storage/snapshot_cache.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/bootstrap_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/notifications/local_notification_service.dart';
import 'package:substracker_app/features/notifications/schedule_reconciler.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_body.dart';
import 'package:substracker_app/features/widgets/widget_sync_service.dart';

class _FakeGateway implements LocalNotificationGateway {
  bool enabled = true;
  bool supported = true;
  final Map<int, ScheduledLocalReminder> pending = {};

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
    pending.remove(id);
  }

  @override
  Future<void> cancelAllPending() async {
    pending.clear();
  }

  @override
  Future<bool> scheduleReminder(ScheduledLocalReminder reminder) async {
    pending[reminder.id] = reminder;
    return true;
  }
}

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _NoopWidgets extends Fake implements WidgetSyncService {
  @override
  Future<bool> sync(WidgetSnapshot snapshot) async => true;

  @override
  Future<bool> clear() async => true;
}

class _ServerBackend extends Fake
    implements SubscriptionRepository, BootstrapRepository {
  _ServerBackend({
    required Map<String, Subscription> subs,
    required this.onBootstrap,
  }) : _subs = subs;

  final Map<String, Subscription> _subs;
  final Future<BootstrapData> Function(Map<String, Subscription> subs) onBootstrap;
  int writeCalls = 0;
  int bootstrapCalls = 0;
  bool failNextWrite = false;
  Completer<void>? writeGate;

  @override
  CachedSnapshot<BootstrapData>? loadCached() => null;

  @override
  Future<BootstrapData> fetchAndCache({CancelToken? cancelToken}) {
    bootstrapCalls++;
    return onBootstrap(_subs);
  }

  @override
  Future<Subscription> getById(String id) async => _subs[id]!;

  @override
  Future<List<ReminderRule>> getReminders(String subId) async =>
      List<ReminderRule>.from(_subs[subId]!.reminderRules);

  @override
  Future<ReminderRule> updateReminderRule(
    String subId,
    String ruleId,
    Map<String, dynamic> payload,
  ) async {
    writeCalls++;
    if (writeGate != null) {
      final gate = writeGate!;
      writeGate = null;
      await gate.future;
    }
    if (failNextWrite) {
      failNextWrite = false;
      throw const ApiException(statusCode: 500, message: 'write failed');
    }
    final sub = _subs[subId]!;
    final nextEnabled = payload['isEnabled'] as bool;
    late ReminderRule updatedRule;
    final nextRules = sub.reminderRules.map((r) {
      if (r.id != ruleId) return r;
      updatedRule = ReminderRule(
        id: r.id,
        type: r.type,
        value: r.value,
        unit: r.unit,
        matchMode: r.matchMode,
        repeatInWindow: r.repeatInWindow,
        repeatInterval: r.repeatInterval,
        repeatUntil: r.repeatUntil,
        isEnabled: nextEnabled,
        createdAt: r.createdAt,
        acknowledgedAt: r.acknowledgedAt,
      );
      return updatedRule;
    }).toList();
    _subs[subId] = Subscription(
      id: sub.id,
      name: sub.name,
      expiryDate: sub.expiryDate,
      isActive: sub.isActive,
      reminderRules: nextRules,
    );
    return updatedRule;
  }
}

BootstrapData _makeBootstrap(Map<String, Subscription> subs) => BootstrapData(
      version: '3.1.0',
      serverTime: '2026-12-10T08:00:00Z',
      timezone: 'UTC',
      config: const SafeConfig({
        'NOTIFICATION_HOURS': ['09:00'],
      }),
      categories: const [],
      subscriptions: subs.values.toList(),
    );

Subscription _makeSub(String id, String name, {bool ruleEnabled = true}) =>
    Subscription(
      id: id,
      name: name,
      expiryDate: '2026-12-11T00:00:00Z',
      isActive: true,
      reminderRules: [
        ReminderRule(
          id: 'r-$id',
          type: 'on_expiry',
          unit: 'days',
          value: 0,
          isEnabled: ruleEnabled,
        ),
      ],
    );

Future<void> _pumpDetail(
  WidgetTester tester,
  ProviderContainer container,
  String subId,
) async {
  tester.view.physicalSize = const Size(420, 1250);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.build(
          preset: AppThemePreset.vercelBlack,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: SubscriptionDetailBody(subscriptionId: subId),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('toggling rule OFF then ON automatically clears and restores pending notifications',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final backend = _ServerBackend(
      subs: {'s1': _makeSub('s1', 'Demo')},
      onBootstrap: (subs) async => _makeBootstrap(subs),
    );
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => DateTime.utc(2026, 12, 10, 8),
    )..setActiveSession('A', 1);

    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_SignedIn.new),
        subscriptionRepositoryProvider.overrideWithValue(backend),
        bootstrapRepositoryProvider.overrideWithValue(backend),
        dashboardRepositoryProvider.overrideWithValue(null),
        widgetSyncServiceProvider.overrideWithValue(_NoopWidgets()),
        appScheduleReconcilerProvider.overrideWithValue(reconciler),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(c.dispose);
    c.read(activeSessionStampProvider.notifier).activate('A');

    await _pumpDetail(tester, c, 's1');
    expect(gw.pending.length, 1);

    final toggle = find.byType(Switch);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(gw.pending, isEmpty);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(gw.pending.length, 1);
    expect(gw.pending.values.single.subscriptionId, 's1');
  });

  testWidgets('write failure leaves rule enabled and pending notification untouched',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final backend = _ServerBackend(
      subs: {'s1': _makeSub('s1', 'Demo')},
      onBootstrap: (subs) async => _makeBootstrap(subs),
    );
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => DateTime.utc(2026, 12, 10, 8),
    )..setActiveSession('A', 1);

    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_SignedIn.new),
        subscriptionRepositoryProvider.overrideWithValue(backend),
        bootstrapRepositoryProvider.overrideWithValue(backend),
        dashboardRepositoryProvider.overrideWithValue(null),
        widgetSyncServiceProvider.overrideWithValue(_NoopWidgets()),
        appScheduleReconcilerProvider.overrideWithValue(reconciler),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(c.dispose);
    c.read(activeSessionStampProvider.notifier).activate('A');

    await _pumpDetail(tester, c, 's1');
    expect(gw.pending.length, 1);

    backend.failNextWrite = true;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.textContaining('更新规则失败'), findsOneWidget);
    expect(gw.pending.length, 1);
  });

  testWidgets('sync failure shows read-only retry banner and clears pending without re-writing',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    var failBootstrap = false;
    final backend = _ServerBackend(
      subs: {'s1': _makeSub('s1', 'Demo')},
      onBootstrap: (subs) async {
        if (failBootstrap) {
          failBootstrap = false;
          throw Exception('network offline');
        }
        return _makeBootstrap(subs);
      },
    );
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => DateTime.utc(2026, 12, 10, 8),
    )..setActiveSession('A', 1);

    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_SignedIn.new),
        subscriptionRepositoryProvider.overrideWithValue(backend),
        bootstrapRepositoryProvider.overrideWithValue(backend),
        dashboardRepositoryProvider.overrideWithValue(null),
        widgetSyncServiceProvider.overrideWithValue(_NoopWidgets()),
        appScheduleReconcilerProvider.overrideWithValue(reconciler),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(c.dispose);
    c.read(activeSessionStampProvider.notifier).activate('A');

    await _pumpDetail(tester, c, 's1');
    expect(gw.pending.length, 1);

    failBootstrap = true;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(backend.writeCalls, 1);
    expect(find.text('已保存，提醒同步失败'), findsWidgets);
    // Sync failed so pending schedule has not reconciled yet.
    expect(gw.pending.length, 1);

    // Retry sync from the warning banner: strictly read-only, zero extra writes.
    final retryBtn = find.widgetWithText(TextButton, '重试同步').first;
    await tester.tap(retryBtn);
    await tester.pumpAndSettle();
    expect(backend.writeCalls, 1);
    expect(gw.pending, isEmpty);
  });

  testWidgets('late toggle response from server A after switching to B never disrupts B schedule',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final gateA = Completer<void>();
    final backend = _ServerBackend(
      subs: {'s1': _makeSub('s1', 'Server Sub')},
      onBootstrap: (subs) async => _makeBootstrap(subs),
    );
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => DateTime.utc(2026, 12, 10, 8),
    )..setActiveSession('A', 1);

    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_SignedIn.new),
        subscriptionRepositoryProvider.overrideWithValue(backend),
        bootstrapRepositoryProvider.overrideWithValue(backend),
        dashboardRepositoryProvider.overrideWithValue(null),
        widgetSyncServiceProvider.overrideWithValue(_NoopWidgets()),
        appScheduleReconcilerProvider.overrideWithValue(reconciler),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(c.dispose);
    c.read(activeSessionStampProvider.notifier).activate('A');

    await _pumpDetail(tester, c, 's1');
    expect(gw.pending.values.single.serverId, 'A');

    backend.writeGate = gateA;
    await tester.tap(find.byType(Switch));
    await tester.pump();

    // Switch active session A -> B before A's write resolves.
    final stampB = c.read(activeSessionStampProvider.notifier).activate('B');
    backend._subs['s1'] = _makeSub('s1', 'Server B Sub', ruleEnabled: true);
    c.read(sessionEffectsHandlerProvider)(
      SessionEffectEvent(
        kind: SessionEventKind.switched,
        previousServerId: 'A',
        stamp: stampB,
      ),
    );
    await tester.pumpAndSettle();
    final bootstrapBeforeComplete = backend.bootstrapCalls;
    expect(gw.pending.length, 1);
    expect(gw.pending.values.single.serverId, 'B');

    // Now complete A's late write response: must NOT refresh or disturb B!
    gateA.complete();
    await tester.pumpAndSettle();
    expect(backend.bootstrapCalls, bootstrapBeforeComplete);
    expect(gw.pending.length, 1);
    expect(gw.pending.values.single.serverId, 'B');
  });

  testWidgets('disabling one subscription rule preserves pending notifications for other subscriptions',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final backend = _ServerBackend(
      subs: {
        'sub-1': _makeSub('sub-1', 'Target Sub'),
        'sub-other': _makeSub('sub-other', 'Other Sub'),
      },
      onBootstrap: (subs) async => _makeBootstrap(subs),
    );
    final reconciler = ScheduleReconciler(
      prefs: prefs,
      gateway: gw,
      nowProvider: () => DateTime.utc(2026, 12, 10, 8),
    )..setActiveSession('A', 1);

    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_SignedIn.new),
        subscriptionRepositoryProvider.overrideWithValue(backend),
        bootstrapRepositoryProvider.overrideWithValue(backend),
        dashboardRepositoryProvider.overrideWithValue(null),
        widgetSyncServiceProvider.overrideWithValue(_NoopWidgets()),
        appScheduleReconcilerProvider.overrideWithValue(reconciler),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(c.dispose);
    c.read(activeSessionStampProvider.notifier).activate('A');

    await _pumpDetail(tester, c, 'sub-1');
    expect(gw.pending.length, 2);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(gw.pending.length, 1);
    expect(gw.pending.values.single.subscriptionId, 'sub-other');
  });
}
