import 'dart:io' show pid;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/app_update.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/log_entries.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/logs/logs_controller.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';
import 'package:substracker_app/features/update/update_service.dart';

class _MockAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-v05',
            name: '家庭节点',
            baseUrl: 'https://demo.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-v05',
          name: '家庭节点',
          baseUrl: 'https://demo.example.invalid',
          username: 'admin',
        ),
      );
}

class _MockBootstrap extends BootstrapController {
  @override
  BootstrapViewState build() {
    final now = DateTime.now().toUtc();
    return BootstrapViewState(
      data: BootstrapData(
        version: '3.2.0',
        serverTime: now.toIso8601String(),
        timezone: 'Asia/Shanghai',
        config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
        categories: const ['云服务'],
        subscriptions: [
          Subscription(
            id: 's1',
            name: 'iCloud+ 家庭',
            category: '云服务',
            expiryDate: now.add(const Duration(days: 2)).toIso8601String(),
            amount: 21,
            currency: 'CNY',
            isActive: true,
          ),
        ],
      ),
      lastSyncedAt: DateTime(2026, 12, 28, 3, 0),
    );
  }

  @override
  Future<void> refresh() async {}
}

class _MockDashboard extends DashboardController {
  @override
  DashboardViewState build() => const DashboardViewState(
        stats: DashboardStats(
          monthlyExpense: MonthlyExpense(amount: 21),
          yearlyExpense: YearlyExpense(amount: 252, monthlyAverage: 21),
          recurringExpense: RecurringExpense(monthly: 21, yearly: 252, pricedCount: 1),
          exchangeRatesMeta: ExchangeRatesMeta(source: 'live', provider: 'demo'),
          activeSubscriptions: ActiveSubscriptionsSummary(active: 1, total: 1, expiringSoon: 1),
          recentPayments: [],
          upcomingRenewals: [],
          expenseByType: [],
          expenseByCategory: [],
        ),
      );

  @override
  Future<void> refresh() async {}
}

class _MockLogs extends LogsController {
  @override
  LogsState build() => const LogsState(
        notifyLogs: [
          NotifyLogEntry(
            key: 'n1',
            timestamp: '2026-12-28T01:00:00Z',
            subId: 's1',
            channel: 'bark',
            status: 'success',
            title: '测试通知',
          ),
        ],
      );

  @override
  Future<void> loadNotifyLogs({bool reset = true}) async {}

  @override
  Future<void> loadSchedulerLogs() async {}
}

class _UpdateAvailableController extends UpdateController {
  @override
  UpdateState build() => const UpdateState(
        info: AppUpdateInfo(
          currentVersion: '1.1.0',
          latestVersion: '1.2.0',
          hasUpdate: true,
          releaseTitle: 'v1.2.0',
          releaseNotes: 'mock update',
          releaseUrl: 'https://example.invalid/releases/v1.2.0',
        ),
      );
}

Future<ProviderContainer> _pumpDiskApp(
  WidgetTester tester, {
  bool withUpdateBadge = false,
}) async {
  // REAL on-disk SharedPreferences (NO setMockInitialValues!)
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authControllerProvider.overrideWith(_MockAuth.new),
      bootstrapControllerProvider.overrideWith(_MockBootstrap.new),
      dashboardControllerProvider.overrideWith(_MockDashboard.new),
      logsControllerProvider.overrideWith(_MockLogs.new),
      if (withUpdateBadge)
        updateControllerProvider.overrideWith(_UpdateAvailableController.new),
      sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
    ],
  );
  container.read(activeSessionStampProvider.notifier).activate('srv-v05');
  final router = container.read(appRouterProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          final ts = ref.watch(themeControllerProvider);
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(preset: ts.preset, brightness: Brightness.light),
            darkTheme: AppTheme.build(preset: ts.preset, brightness: Brightness.dark),
            themeMode: ts.themeMode,
            routerConfig: router,
          );
        },
      ),
    ),
  );
  await _pause(tester, 700);
  return container;
}

Future<void> _pause(WidgetTester tester, [int ms = 550]) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
  } catch (_) {
    await tester.pump();
  }
  await Future<void>.delayed(Duration(milliseconds: ms));
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTimeZonesInitialized);
  const v05Phase = String.fromEnvironment('V05_PHASE', defaultValue: 'all');

  if (v05Phase == 'auto') {
    testWidgets('batch_f_auto_persistence_phase', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final phase1Done = prefs.getBool('r2_v05_phase1_done') == true;
      // ignore: avoid_print
      print('V05_OS_PID=$pid');
      // ignore: avoid_print
      print('V05_SENTINEL_PRESENT=$phase1Done');
      if (!phase1Done) {
        final container = await _pumpDiskApp(tester);
        addTearDown(container.dispose);

        await tester.tap(find.descendant(
          of: find.byType(FloatingLiquidBottomBar),
          matching: find.text('设置'),
        ));
        await _pause(tester, 650);

        final entry = find.byKey(const Key('nav_glass_settings_entry'));
        await tester.scrollUntilVisible(entry, 250);
        await _pause(tester, 400);
        await tester.tap(entry);
        await _pause(tester, 700);

        await tester.tap(find.byKey(const Key('nav_dynamic_preset_button')));
        await _pause(tester, 550);

        await tester.tap(find.text('项目管理'));
        await _pause(tester, 550);

        final logsTile = find.byKey(const ValueKey('dock_item_logs'));
        final subTile = find.byKey(const ValueKey('dock_item_subscriptions'));
        final handle = find.descendant(
          of: logsTile,
          matching: find.byIcon(Icons.drag_handle_rounded),
        );
        final startPos = tester.getCenter(handle);
        final targetTop = tester.getRect(subTile).top - 12;

        final drag = await tester.startGesture(startPos);
        await tester.pump(const Duration(milliseconds: 650));
        const steps = 12;
        for (var i = 1; i <= steps; i++) {
          final y = startPos.dy + (targetTop - startPos.dy) * (i / steps);
          await drag.moveTo(Offset(startPos.dx, y));
          await tester.pump(const Duration(milliseconds: 35));
        }
        await drag.up();
        await _pause(tester, 650);

        await tester.tap(
          find.descendant(of: logsTile, matching: find.byTooltip('重命名')),
        );
        await _pause(tester, 450);
        await tester.enterText(find.byType(TextField).last, '动态');
        await _pause(tester, 350);
        await tester.tap(find.text('确定'));
        await _pause(tester, 500);
        FocusManager.instance.primaryFocus?.unfocus();
        await _pause(tester, 900);

        final dashSwitch = find.byKey(const Key('dock_visible_dashboard'));
        await tester.ensureVisible(dashSwitch);
        await _pause(tester, 300);
        await tester.tap(dashSwitch);
        await _pause(tester, 500);
        expect(tester.widget<Switch>(dashSwitch).value, isFalse);

        final applyBtn = find.byKey(const Key('nav_settings_apply_button'));
        await tester.tap(applyBtn);
        await _pause(tester, 900);

        await prefs.setBool('r2_v05_phase1_done', true);
        final saved = container.read(navigationPreferencesProvider);
        expect(saved.order.first, DockId.logs);
        expect(saved.labelsById[DockId.logs], '动态');
        expect(saved.hidden, contains(DockId.dashboard));
        // ignore: avoid_print
        print('V05_PHASE1_PERSISTED=${saved.encode()}');
      } else {
        final container = await _pumpDiskApp(tester, withUpdateBadge: true);
        addTearDown(container.dispose);

        final restored = container.read(navigationPreferencesProvider);
        // ignore: avoid_print
        print('V05_PHASE2_RESTORED=${restored.encode()}');
        expect(restored.order.first, DockId.logs);
        expect(restored.labelsById[DockId.logs], '动态');
        expect(restored.hidden, contains(DockId.dashboard));
        expect(restored.search, DockSearch.detached);

        final dock = find.byType(FloatingLiquidBottomBar);
        expect(find.descendant(of: dock, matching: find.text('动态')), findsOneWidget);
        expect(find.descendant(of: dock, matching: find.text('仪表盘')), findsNothing);
        expect(find.byKey(const Key('dock_detached_search_button')), findsOneWidget);
      }
    });
    return;
  }

  if (v05Phase == 'all' || v05Phase == '1') {
  // Phase 1: Real long-press drag reorder + rename + hide dashboard + apply to real disk XML.
  testWidgets('batch_f_phase1_drag_reorder_rename_hide_apply', (tester) async {
    final container = await _pumpDiskApp(tester);
    addTearDown(container.dispose);

    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('设置'),
    ));
    await _pause(tester, 650);

    final entry = find.byKey(const Key('nav_glass_settings_entry'));
    await tester.scrollUntilVisible(entry, 250);
    await _pause(tester, 400);
    await tester.tap(entry);
    await _pause(tester, 700);

    // Apply dynamic preset (detached search + compact scroll)
    await tester.tap(find.byKey(const Key('nav_dynamic_preset_button')));
    await _pause(tester, 550);

    // Items tab: REAL long-press drag handle on '日志' to move to slot 0
    await tester.tap(find.text('项目管理'));
    await _pause(tester, 550);

    final logsTile = find.byKey(const ValueKey('dock_item_logs'));
    final subTile = find.byKey(const ValueKey('dock_item_subscriptions'));
    final handle = find.descendant(
      of: logsTile,
      matching: find.byIcon(Icons.drag_handle_rounded),
    );
    final startPos = tester.getCenter(handle);
    final targetTop = tester.getRect(subTile).top - 12;

    final drag = await tester.startGesture(startPos);
    await tester.pump(const Duration(milliseconds: 650)); // long-press trigger
    final steps = 12;
    for (var i = 1; i <= steps; i++) {
      final y = startPos.dy + (targetTop - startPos.dy) * (i / steps);
      await drag.moveTo(Offset(startPos.dx, y));
      await tester.pump(const Duration(milliseconds: 35));
    }
    await drag.up();
    await _pause(tester, 650);

    // Rename '日志' -> '动态'
    await tester.tap(
      find.descendant(of: logsTile, matching: find.byTooltip('重命名')),
    );
    await _pause(tester, 450);
    await tester.enterText(find.byType(TextField).last, '动态');
    await _pause(tester, 350);
    await tester.tap(find.text('确定'));
    await _pause(tester, 500);

    // Hide '仪表盘'
    await tester.tap(find.byKey(const Key('dock_visible_dashboard')));
    await _pause(tester, 500);

    // Persist to real on-disk SharedPreferences
    await tester.tap(find.byKey(const Key('nav_settings_apply_button')));
    await _pause(tester, 900);

    final saved = container.read(navigationPreferencesProvider);
    expect(saved.order.first, DockId.logs);
    expect(saved.labelsById[DockId.logs], '动态');
    expect(saved.hidden, contains(DockId.dashboard));
    // ignore: avoid_print
    print('V05_PHASE1_PERSISTED=${saved.encode()}');
  });
  }

  if (v05Phase == 'all' || v05Phase == '2') {
  // Phase 2: Executed in a BRAND-NEW OS PROCESS after `am force-stop` (no uninstall/pm clear!).
  testWidgets('batch_f_phase2_cold_restart_verify', (tester) async {
    final container = await _pumpDiskApp(tester, withUpdateBadge: true);
    addTearDown(container.dispose);

    final restored = container.read(navigationPreferencesProvider);
    // ignore: avoid_print
    print('V05_PHASE2_RESTORED=${restored.encode()}');
    expect(restored.order.first, DockId.logs);
    expect(restored.labelsById[DockId.logs], '动态');
    expect(restored.hidden, contains(DockId.dashboard));
    expect(restored.search, DockSearch.detached);

    // Verify bottom bar displays '动态' at slot 0 and hides '仪表盘'
    final dock = find.byType(FloatingLiquidBottomBar);
    expect(find.descendant(of: dock, matching: find.text('动态')), findsOneWidget);
    expect(find.descendant(of: dock, matching: find.text('仪表盘')), findsNothing);
    expect(find.byKey(const Key('dock_detached_search_button')), findsOneWidget);

    // Verify update red badge stays strictly attached to '设置' (DockId.settings)
    final settingsLabel = find.descendant(of: dock, matching: find.text('设置'));
    expect(settingsLabel, findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('设置.*有可用更新')),
      findsOneWidget,
    );

    // Tap '动态' -> opens Logs branch (NOT Subscriptions!)
    await tester.tap(find.descendant(of: dock, matching: find.text('动态')));
    await _pause(tester, 750);
    expect(find.text('测试通知'), findsOneWidget);

    // Navigate back to '订阅' -> open hidden '仪表盘' from top `⋯` menu
    await tester.tap(find.descendant(of: dock, matching: find.text('订阅')));
    await _pause(tester, 650);
    await tester.tap(find.byTooltip('更多操作'));
    await _pause(tester, 600);
    expect(find.text('仪表盘'), findsOneWidget);
    await tester.tap(find.text('仪表盘'));
    await _pause(tester, 800);
    expect(find.byTooltip('返回订阅'), findsOneWidget);
  });
  }
}
