import 'package:substracker_app/core/routing/app_router.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/domain/widget_snapshot.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/storage/snapshot_cache.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/repositories/bootstrap_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/notifications/local_notification_service.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_body.dart';
import 'package:substracker_app/features/widgets/widget_sync_service.dart';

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

class _SignedIn extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _Widgets extends Fake implements WidgetSyncService {
  @override
  Future<bool> sync(WidgetSnapshot snapshot) async => true;
}

class _Backend extends Fake
    implements SubscriptionRepository, BootstrapRepository {
  final writeGate = Completer<void>();
  bool enabled = true;
  ReminderRule get rule => ReminderRule(
    id: 'r',
    type: 'on_expiry',
    unit: 'days',
    value: 0,
    isEnabled: enabled,
  );
  Subscription get sub => Subscription(
    id: 's',
    name: 'Demo',
    expiryDate: '2026-12-11T00:00:00Z',
    reminderRules: [rule],
  );
  @override
  CachedSnapshot<BootstrapData>? loadCached() => null;
  @override
  Future<BootstrapData> fetch({CancelToken? cancelToken}) async =>
      fetchAndCache(cancelToken: cancelToken);
  @override
  Future<void> saveCached(BootstrapData data) async {}
  @override
  Future<BootstrapData> fetchAndCache({CancelToken? cancelToken}) async =>
      BootstrapData(
        version: '3',
        serverTime: '2026-12-10T08:00:00Z',
        timezone: 'UTC',
        config: const SafeConfig({
          'NOTIFICATION_HOURS': ['09:00'],
        }),
        categories: const [],
        subscriptions: [sub],
      );
  @override
  Future<Subscription> getById(String id) async => sub;
  @override
  Future<List<ReminderRule>> getReminders(String subId) async => [rule];
  @override
  Future<ReminderRule> updateReminderRule(
    String subId,
    String ruleId,
    Map<String, dynamic> payload,
  ) async {
    await writeGate.future;
    enabled = payload['isEnabled'] as bool;
    return rule;
  }
}

void main() {
  setUpAll(ensureTimeZonesInitialized);
  testWidgets('同一实例关闭提醒后立即退出详情，写入完成时仍应自动撤销通知', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final gw = _FakeGateway();
    final backend = _Backend();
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
        widgetSyncServiceProvider.overrideWithValue(_Widgets()),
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
    expect(gw.pending.length, 1);
    await tester.tap(find.text('Demo'));
    await tester.pumpAndSettle();
    final toggle = find.byType(Switch);
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(
      c.read(appRouterProvider).routerDelegate.currentConfiguration.uri.path,
      '/subscriptions',
    );
    expect(find.byType(SubscriptionDetailBody), findsNothing);
    expect(gw.pending.length, 1);
    backend.writeGate.complete();
    await tester.pumpAndSettle();
    expect(backend.enabled, isFalse);
    expect(c.read(activeSessionStampProvider)?.serverId, 'A');
    expect(
      gw.pending.keys.toList(),
      isEmpty,
      reason: '写入成功且仍是同一会话，不应依赖原页面留在前台',
    );
  });
}
