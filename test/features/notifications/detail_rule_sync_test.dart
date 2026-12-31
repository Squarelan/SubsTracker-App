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
import 'package:substracker_app/core/routing/app_router.dart';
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
  String? rejectId;
  bool failInitialization = false;
  int attemptsForS1 = 0;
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
  Future<void> ensureInitialized() async {
    if (failInitialization) throw StateError('device scheduling unavailable');
  }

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
    if (reminder.subscriptionId == 's1') attemptsForS1++;
    if (reminder.subscriptionId == rejectId) return false;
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
    required this.subs,
    required this.onBootstrap,
  });

  final Map<String, Subscription> subs;
  final Future<BootstrapData> Function(Map<String, Subscription> subs) onBootstrap;
  int writeCalls = 0;
  int bootstrapCalls = 0;
  bool failNextWrite = false;
  Completer<void>? writeGate;
  Completer<void>? ackGate;

  @override
  CachedSnapshot<BootstrapData>? loadCached() => null;

  @override
  Future<BootstrapData> fetch({CancelToken? cancelToken}) =>
      fetchAndCache(cancelToken: cancelToken);

  @override
  Future<void> saveCached(BootstrapData data) async {}

  @override
  Future<BootstrapData> fetchAndCache({CancelToken? cancelToken}) {
    bootstrapCalls++;
    return onBootstrap(subs);
  }

  @override
  Future<Subscription> getById(String id) async => subs[id]!;

  @override
  Future<List<ReminderRule>> getReminders(String subId) async =>
      List<ReminderRule>.from(subs[subId]!.reminderRules);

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
    final sub = subs[subId]!;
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
    subs[subId] = Subscription(
      id: sub.id,
      name: sub.name,
      expiryDate: sub.expiryDate,
      isActive: sub.isActive,
      reminderRules: nextRules,
    );
    return updatedRule;
  }

  @override
  Future<void> acknowledgeRule(String subId, String ruleId) async {
    writeCalls++;
    if (ackGate != null) {
      final gate = ackGate!;
      ackGate = null;
      await gate.future;
    }
    final sub = subs[subId]!;
    final nextRules = sub.reminderRules.map((r) {
      if (r.id != ruleId) return r;
      return ReminderRule(
        id: r.id,
        type: r.type,
        value: r.value,
        unit: r.unit,
        matchMode: r.matchMode,
        repeatInWindow: r.repeatInWindow,
        repeatInterval: r.repeatInterval,
        repeatUntil: r.repeatUntil,
        isEnabled: r.isEnabled,
        createdAt: r.createdAt,
        acknowledgedAt: '2026-12-10T08:01:00Z',
      );
    }).toList();
    subs[subId] = Subscription(
      id: sub.id,
      name: sub.name,
      expiryDate: sub.expiryDate,
      isActive: sub.isActive,
      reminderRules: nextRules,
    );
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

  for (final failure in ['rejected', 'partial', 'exception', 'disabled']) {
    testWidgets('device scheduling: $failure, retries without repeating the write', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gw = _FakeGateway();
      final backend = _ServerBackend(
        subs: {
          's1': _makeSub('s1', 'Demo', ruleEnabled: false),
          if (failure == 'partial') 's2': _makeSub('s2', 'Other'),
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

      await _pumpDetail(tester, c, 's1');

      gw.enabled = failure != 'disabled';
      gw.rejectId = failure == 'exception' ? null : 's1';
      gw.failInitialization = failure == 'exception';
      final toggle = find.byType(Switch);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(backend.writeCalls, 1);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      if (failure == 'disabled') {
        expect(gw.pending, isEmpty);
        expect(find.text('重试同步'), findsNothing);
        return;
      }
      if (failure == 'partial') {
        expect(gw.pending.values.single.subscriptionId, 's2');
      } else {
        expect(gw.pending, isEmpty);
      }
      expect(find.text('已保存，提醒同步失败'), findsWidgets);
      expect(backend.bootstrapCalls, 2);
      gw.rejectId = null;
      gw.failInitialization = false;
      await tester.tap(find.widgetWithText(TextButton, '重试同步').first);
      await tester.pumpAndSettle();
      expect(backend.writeCalls, 1);
      expect(backend.bootstrapCalls, 3);
      expect(gw.pending.values.map((r) => r.subscriptionId), contains('s1'));
      expect(gw.attemptsForS1, failure == 'exception' ? 1 : 2);
      expect(find.text('提醒状态已同步'), findsOneWidget);
    });
  }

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
    backend.subs['s1'] = _makeSub('s1', 'Server B Sub', ruleEnabled: true);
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

  testWidgets('acknowledging overdue rule then immediately leaving detail clears only overdue pending',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final ackGate = Completer<void>();
    final backend = _ServerBackend(
      subs: {
        'sub-ov': const Subscription(
          id: 'sub-ov',
          name: 'Overdue Sub',
          expiryDate: '2026-12-08T00:00:00Z',
          isActive: true,
          reminderRules: [
            ReminderRule(
              id: 'r-ov',
              type: 'after_expiry',
              value: 24,
              unit: 'hours',
              repeatInterval: 24,
              repeatUntil: 'acknowledged',
            ),
          ],
        ),
        'sub-keep': _makeSub('sub-keep', 'Keep Sub'),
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

    tester.view.physicalSize = const Size(420, 1250);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          routerConfig: c.read(appRouterProvider),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      gw.pending.values.where((r) => r.subscriptionId == 'sub-ov'),
      isNotEmpty,
    );
    expect(
      gw.pending.values.where((r) => r.subscriptionId == 'sub-keep').length,
      1,
    );

    await tester.tap(find.text('Overdue Sub'));
    await tester.pumpAndSettle();

    final ackBtn = find.text('确认逾期不再催促');
    await tester.scrollUntilVisible(
      ackBtn,
      150,
      scrollable: find
          .descendant(
            of: find.byType(SubscriptionDetailBody),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    backend.ackGate = ackGate;
    await tester.tap(ackBtn);
    await tester.pump();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();

    expect(
      c.read(appRouterProvider).routerDelegate.currentConfiguration.uri.path,
      '/subscriptions',
    );
    expect(find.byType(SubscriptionDetailBody), findsNothing);
    expect(
      gw.pending.values.where((r) => r.subscriptionId == 'sub-ov'),
      isNotEmpty,
    );

    ackGate.complete();
    await tester.pumpAndSettle();

    expect(
      gw.pending.values.where((r) => r.subscriptionId == 'sub-ov'),
      isEmpty,
    );
    expect(
      gw.pending.values.where((r) => r.subscriptionId == 'sub-keep').length,
      1,
    );
  });

  testWidgets('switching tablet master-detail subscription mid-toggle still clears old sub and keeps new sub clean',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final gate = Completer<void>();
    final selectedId = ValueNotifier<String>('sub-1');
    addTearDown(selectedId.dispose);
    final backend = _ServerBackend(
      subs: {
        'sub-1': _makeSub('sub-1', 'First Sub'),
        'sub-2': _makeSub('sub-2', 'Second Sub'),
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

    tester.view.physicalSize = const Size(420, 1250);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: ValueListenableBuilder<String>(
              valueListenable: selectedId,
              builder: (_, id, _) => SubscriptionDetailBody(
                subscriptionId: id,
                embedded: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(gw.pending.length, 2);

    backend.writeGate = gate;
    await tester.tap(find.byType(Switch));
    await tester.pump();

    // Switch tablet detail pane from sub-1 -> sub-2 before sub-1 write completes.
    selectedId.value = 'sub-2';
    await tester.pumpAndSettle();
    expect(find.text('Second Sub'), findsWidgets);

    gate.complete();
    await tester.pumpAndSettle();

    expect(
      gw.pending.values.where((r) => r.subscriptionId == 'sub-1'),
      isEmpty,
    );
    expect(
      gw.pending.values.where((r) => r.subscriptionId == 'sub-2').length,
      1,
    );
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text('已保存，提醒同步失败'), findsNothing);
    expect(find.textContaining('更新规则失败'), findsNothing);
  });

  testWidgets('logging out while toggle write is in flight skips post-write refresh and keeps queue empty',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final gate = Completer<void>();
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

    backend.writeGate = gate;
    await tester.tap(find.byType(Switch));
    await tester.pump();

    final bootstrapBeforeLogout = backend.bootstrapCalls;
    c.read(activeSessionStampProvider.notifier).clear();
    c.read(sessionEffectsHandlerProvider)(
      const SessionEffectEvent(
        kind: SessionEventKind.loggedOut,
        previousServerId: 'A',
      ),
    );
    await tester.pumpAndSettle();
    expect(gw.pending, isEmpty);

    gate.complete();
    await tester.pumpAndSettle();

    expect(backend.bootstrapCalls, bootstrapBeforeLogout);
    expect(gw.pending, isEmpty);
  });
}
