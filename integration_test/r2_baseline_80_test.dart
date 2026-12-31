import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/app_update.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/deep_link_controller.dart';
import 'package:substracker_app/core/routing/deep_link_parser.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/adaptive_page_scaffold.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/log_entries.dart';
import 'package:substracker_app/data/models/payment_record.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/app_lock_controller.dart';
import 'package:substracker_app/features/auth/app_lock_gate.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/login_screen.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/dashboard/dashboard_screen.dart';
import 'package:substracker_app/features/logs/logs_controller.dart';
import 'package:substracker_app/features/logs/logs_screen.dart';
import 'package:substracker_app/features/notifications/local_notification_service.dart';
import 'package:substracker_app/features/settings/account_security_screen.dart';
import 'package:substracker_app/features/settings/backup_restore_screen.dart';
import 'package:substracker_app/features/settings/channel_detail_screen.dart';
import 'package:substracker_app/features/settings/channels_list_screen.dart';
import 'package:substracker_app/features/settings/local_notify_settings_screen.dart';
import 'package:substracker_app/features/settings/mcp_api_settings_screen.dart';
import 'package:substracker_app/features/settings/navigation_settings_screen.dart';
import 'package:substracker_app/features/settings/schedule_settings_screen.dart';
import 'package:substracker_app/features/settings/settings_screen.dart';
import 'package:substracker_app/features/settings/widgets/server_picker.dart';
import 'package:substracker_app/features/subscriptions/reminder_rule_actions.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_form_screen.dart';
import 'package:substracker_app/features/subscriptions/subscriptions_screen.dart';
import 'package:substracker_app/features/subscriptions/unknown_write_tracker.dart';
import 'package:substracker_app/features/subscriptions/widgets/lunar_date_picker_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/math_amount_field.dart';
import 'package:substracker_app/features/subscriptions/widgets/payment_editor_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/reminder_rules_editor.dart';
import 'package:substracker_app/features/subscriptions/widgets/renew_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_actions_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_icon_picker_sheet.dart';
import 'package:substracker_app/features/update/update_download_controller.dart';
import 'package:substracker_app/features/update/update_service.dart';
import 'package:substracker_app/features/update/update_sheet.dart';

const String _r2Theme = String.fromEnvironment('R2_THEME', defaultValue: 'dark');
const String _r2SeedRaw = String.fromEnvironment('R2_SEED', defaultValue: '20261231');
const String _r2Part = String.fromEnvironment('R2_PART', defaultValue: 'all');

Brightness get _targetBrightness =>
    _r2Theme.toLowerCase() == 'light' ? Brightness.light : Brightness.dark;

int get _seedInt => int.tryParse(_r2SeedRaw) ?? 20261231;

List<Subscription> _seededSubs(int seed) {
  final rng = Random(seed);
  final baseNow = DateTime.utc(2026, 12, 31, 4, 0);
  final items = <Subscription>[];
  final names = ['GitHub Pro', 'Netflix', 'iCloud+', 'ChatGPT Plus', 'Spotify', 'Cloudflare'];
  final cats = ['开发工具', '流媒体', '云服务', 'AI工具', '音乐', '域名'];
  for (var i = 0; i < 24; i++) {
    final days = i < 4 ? [0, 1, 5, 7][i] : (i == 4 ? -2 : 10 + rng.nextInt(30));
    final amount = i == 5 ? null : (i == 6 ? 0.0 : (12.0 + rng.nextInt(90)));
    items.add(Subscription(
      id: 'sub-$i',
      name: '${names[i % names.length]} #${i + 1}',
      customType: cats[i % cats.length],
      category: cats[i % cats.length],
      expiryDate: baseNow.add(Duration(days: days)).toIso8601String(),
      amount: amount,
      currency: i % 4 == 0 ? 'USD' : 'CNY',
      isActive: i < 22,
      useLunar: i == 3,
      reminderRules: [
        ReminderRule(
          id: 'rule-$i',
          type: i == 4 ? 'after_expiry' : 'before_expiry',
          value: i == 4 ? 0 : 3,
          unit: 'days',
          matchMode: 'exact',
          repeatInterval: i == 4 ? 24 : null,
          repeatUntil: i == 4 ? 'acknowledged' : 'renewed',
          acknowledgedAt: i == 4 ? '2026-12-31T02:00:00Z' : null,
          isEnabled: true,
        ),
      ],
      paymentHistory: [
        PaymentRecord(
          id: 'pay-$i',
          date: baseNow.subtract(const Duration(days: 5)).toIso8601String(),
          amount: amount ?? 0,
          currency: i % 4 == 0 ? 'USD' : 'CNY',
          note: 'seed-$seed',
        ),
      ],
      iconState: i == 0
          ? const SubscriptionIconState(
              revision: 1,
              icon: SubscriptionIconPreference.symbol('code', color: 'indigo'),
            )
          : (i == 2
              ? const SubscriptionIconState(
                  revision: 2,
                  icon: SubscriptionIconPreference.character('云', color: 'blue'),
                )
              : null),
    ));
  }
  return items;
}

const _demoProfiles = [
  ServerProfile(
    id: 'srv-a',
    name: '主实例 A',
    baseUrl: 'https://a.demo.invalid',
    username: 'admin',
  ),
  ServerProfile(
    id: 'srv-b',
    name: '备用实例 B',
    baseUrl: 'https://b.demo.invalid',
    username: 'admin',
  ),
];

class _FakeApiClient extends Fake implements ApiClient {}

class _MockAuth extends AuthController {
  _MockAuth({this.errorMessage});
  final String? errorMessage;

  @override
  AuthState build() => AuthState(
        status: AuthStatus.authenticated,
        errorMessage: errorMessage,
        profiles: _demoProfiles,
        activeProfile: _demoProfiles.first,
      );
}

class _SeedBootstrap extends BootstrapController {
  _SeedBootstrap(this._data, {this.offlineError});
  final BootstrapData _data;
  final String? offlineError;

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: offlineError != null ? null : _data,
        lastSyncedAt: DateTime(2026, 12, 31, 8, 30),
        offlineError: offlineError,
      );

  @override
  Future<void> refresh() async {}

  @override
  Future<BootstrapSyncStatus> refreshAndSyncReminders() async =>
      BootstrapSyncStatus.synced;
}

class _SeedDashboard extends DashboardController {
  @override
  DashboardViewState build() => const DashboardViewState(
        stats: DashboardStats(
          monthlyExpense: MonthlyExpense(amount: 268.5),
          yearlyExpense: YearlyExpense(amount: 3222, monthlyAverage: 268.5),
          recurringExpense: RecurringExpense(monthly: 268.5, yearly: 3222, pricedCount: 20),
          exchangeRatesMeta: ExchangeRatesMeta(source: 'live', provider: 'demo', date: '2026-12-31'),
          activeSubscriptions: ActiveSubscriptionsSummary(active: 22, total: 24, expiringSoon: 4),
          recentPayments: [
            {'id': 'pay-0', 'subscriptionId': 'sub-0', 'subscriptionName': 'GitHub Pro #1', 'amount': 20, 'currency': 'USD', 'paymentDate': '2026-12-26T00:00:00Z'},
            {'id': 'pay-1', 'subscriptionId': 'sub-1', 'subscriptionName': 'Netflix #2', 'amount': 45, 'currency': 'CNY', 'paymentDate': '2026-12-25T00:00:00Z'},
          ],
          upcomingRenewals: [
            {'id': 'sub-0', 'name': 'GitHub Pro #1', 'nextRenewalDate': '2026-12-31T00:00:00Z', 'daysUntilRenewal': 0, 'amount': 20, 'currency': 'USD'},
            {'id': 'sub-1', 'name': 'Netflix #2', 'nextRenewalDate': '2027-01-01T00:00:00Z', 'daysUntilRenewal': 1, 'amount': 45, 'currency': 'CNY'},
          ],
          expenseByType: [ExpenseSlice(label: '开发工具', amount: 1200, percentage: 55), ExpenseSlice(label: '流媒体', amount: 980, percentage: 45)],
          expenseByCategory: [ExpenseSlice(label: '云服务', amount: 1000, percentage: 50), ExpenseSlice(label: 'AI工具', amount: 1000, percentage: 50)],
          timezone: 'Asia/Shanghai',
        ),
        lastSyncedAt: null,
      );

  @override
  Future<void> refresh() async {}
}

class _SeedLogs extends LogsController {
  @override
  LogsState build() => const LogsState(
        notifyLogs: [
          NotifyLogEntry(
            key: 'n1',
            timestamp: '2026-12-31T01:00:00Z',
            subId: 'sub-0',
            channel: 'bark',
            status: 'success',
            title: 'GitHub Pro 到期提醒',
          ),
          NotifyLogEntry(
            key: 'n2',
            timestamp: '2026-12-30T09:00:00Z',
            subId: 'sub-1',
            channel: 'webhook',
            status: 'failed',
            title: 'Netflix 推送失败',
            error: 'Authorization: Bearer secret-token HTTP 502 Bad Gateway',
          ),
        ],
        schedLogs: [
          SchedulerLogEntry(
            key: 'sc1',
            startedAt: '2026-12-31T01:00:00Z',
            finishedAt: '2026-12-31T01:00:05Z',
            checkedCount: 24,
            matchedCount: 4,
            sentCount: 4,
            status: 'ok',
          ),
        ],
      );

  @override
  Future<void> loadNotifyLogs({bool reset = true}) async {}

  @override
  Future<void> loadSchedulerLogs() async {}
}

class _MockSubRepo extends SubscriptionRepository {
  _MockSubRepo(this.items, {this.throwIconConflict = false})
      : super(_FakeApiClient());
  final List<Subscription> items;
  final bool throwIconConflict;

  @override
  Future<Subscription> getById(String id) async =>
      items.firstWhere((e) => e.id == id, orElse: () => items.first);

  @override
  Future<List<ReminderRule>> getReminders(String subId) async =>
      items.firstWhere((e) => e.id == subId, orElse: () => items.first).reminderRules;

  @override
  Future<ReminderRule> updateReminderRule(
    String subId,
    String ruleId,
    Map<String, dynamic> patch,
  ) async {
    final rules = await getReminders(subId);
    return rules.firstWhere((r) => r.id == ruleId, orElse: () => rules.first);
  }

  @override
  Future<SubscriptionIconState> putIcon(
    String id, {
    required int expectedRevision,
    required String mutationId,
    required SubscriptionIconPreference icon,
  }) async {
    if (throwIconConflict) {
      throw const IconConflictException(
        message: '图标已被其他设备更新',
        serverState: SubscriptionIconState(
          revision: 5,
          icon: SubscriptionIconPreference.symbol('music', color: 'green'),
        ),
      );
    }
    return SubscriptionIconState(revision: expectedRevision + 1, icon: icon);
  }
}

class _MockConfigRepo extends ConfigRepository {
  _MockConfigRepo({this.testChannelError}) : super(_FakeApiClient());
  final String? testChannelError;

  @override
  Future<SafeConfig> fetchConfig() async => const SafeConfig({
        'TIMEZONE': 'Asia/Shanghai',
        'ENABLED_NOTIFIERS': ['bark', 'telegram'],
        'NOTIFICATION_HOURS': ['09:00', '21:00'],
      });

  @override
  Future<String> testChannel(String type, [Map<String, dynamic>? overrides]) async {
    if (testChannelError != null) {
      throw ApiException(message: testChannelError!);
    }
    return 'Bark 测试通知发送成功';
  }

  @override
  Future<RestoreResult> importBackup({
    required Map<String, dynamic> backup,
    required String mode,
    bool includeSecrets = false,
  }) async =>
      const RestoreResult(
        message: '备份恢复完成',
        subscriptions: 2,
        reminderRules: 2,
        categories: 2,
        configRestored: true,
        secretsApplied: false,
        icons: IconRestoreStats(applied: 1, skipped: 1, conflicts: 0, failed: 0),
      );
}

class _MockUpdateCtrl extends UpdateController {
  @override
  UpdateState build() => const UpdateState(
        info: AppUpdateInfo(
          currentVersion: '1.1.0',
          latestVersion: '1.2.0',
          hasUpdate: true,
          releaseTitle: 'v1.2.0',
          releaseNotes: 'R2 基线演示更新日志',
          releaseUrl: 'https://example.invalid/releases/v1.2.0',
        ),
      );
}

class _FailedUpdateDownloadCtrl extends UpdateDownloadController {
  @override
  UpdateDownloadState build() => const UpdateDownloadState(
        phase: UpdateDownloadPhase.failed,
        errorMessage: 'SHA-256 校验失败，已阻断安装',
        signatureMismatch: true,
      );
}

class _FailSyncRuleActions extends ReminderRuleActions {
  _FailSyncRuleActions(super.ref);

  @override
  Future<RuleMutationOutcome> toggleRule({
    required String subscriptionId,
    required String ruleId,
    required bool enabled,
    SessionStamp? expectedStamp,
  }) async =>
      RuleMutationOutcome(
        status: RuleMutationStatus.syncFailed,
        stamp: expectedStamp,
      );
}

class _DeniedNotifyService extends LocalNotificationService {
  _DeniedNotifyService(super.prefs);

  @override
  Future<DeviceNotificationHealth> checkDeviceHealth() async =>
      const DeviceNotificationHealth(
        notificationsEnabled: false,
        exactAlarmsAllowed: false,
        ignoringBatteryOptimizations: false,
        platform: 'android',
      );
}

class _CancelledBiometricAdapter implements BiometricAuthAdapter {
  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AppLockAuthResult> authenticate(String reason) async =>
      const AppLockAuthResult(
        AppLockAuthStatus.cancelled,
        message: '已取消解锁，点击按钮重试',
      );
}

class _PendingColdLockBiometricAdapter implements BiometricAuthAdapter {
  final Completer<AppLockAuthResult> completer = Completer<AppLockAuthResult>();
  bool called = false;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<AppLockAuthResult> authenticate(String reason) {
    called = true;
    return completer.future;
  }

  void completeCancelledIfPending() {
    if (!completer.isCompleted) {
      completer.complete(
        const AppLockAuthResult(
          AppLockAuthStatus.cancelled,
          message: '测试结束',
        ),
      );
    }
  }
}

Future<void> _settle(WidgetTester tester, [int ms = 220]) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 60),
      EnginePhase.sendSemanticsUpdate,
      const Duration(milliseconds: 900),
    );
  } catch (_) {
    await tester.pump();
  }
  await Future<void>.delayed(Duration(milliseconds: ms));
  await tester.pump();
}

Future<void> _shot(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  String id,
) async {
  await _settle(tester, 180);
  await binding.takeScreenshot(id);
}

Future<ProviderContainer> _buildContainer({
  required SharedPreferences prefs,
  required List<Subscription> subs,
  bool emptySubs = false,
  String? bootstrapError,
  String? authError,
  String? testChannelError,
  bool failRuleSync = false,
  bool denyNotifications = false,
  bool failUpdateDownload = false,
  bool throwIconConflict = false,
  BiometricAuthAdapter? biometricAdapter,
  Future<BackupPickedFile?> Function()? backupPicker,
}) async {
  final data = BootstrapData(
    version: '3.2.0',
    serverTime: '2026-12-31T04:00:00Z',
    timezone: 'Asia/Shanghai',
    config: const SafeConfig({
      'TIMEZONE': 'Asia/Shanghai',
      'ENABLED_NOTIFIERS': ['bark', 'telegram'],
      'NOTIFICATION_HOURS': ['09:00', '21:00'],
    }),
    categories: const ['开发工具', '流媒体', '云服务', 'AI工具', '音乐', '域名'],
    capabilities: const {'subscriptionIcons': true},
    subscriptions: emptySubs ? const [] : subs,
  );
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authControllerProvider.overrideWith(() => _MockAuth(errorMessage: authError)),
      bootstrapControllerProvider.overrideWith(() => _SeedBootstrap(data, offlineError: bootstrapError)),
      dashboardControllerProvider.overrideWith(_SeedDashboard.new),
      logsControllerProvider.overrideWith(_SeedLogs.new),
      subscriptionRepositoryProvider.overrideWithValue(
        _MockSubRepo(subs, throwIconConflict: throwIconConflict),
      ),
      configRepositoryProvider.overrideWithValue(_MockConfigRepo(testChannelError: testChannelError)),
      updateControllerProvider.overrideWith(_MockUpdateCtrl.new),
      sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      if (failRuleSync)
        reminderRuleActionsProvider.overrideWith(_FailSyncRuleActions.new),
      if (denyNotifications)
        localNotificationServiceProvider.overrideWithValue(_DeniedNotifyService(prefs)),
      if (failUpdateDownload)
        updateDownloadControllerProvider.overrideWith(_FailedUpdateDownloadCtrl.new),
      if (biometricAdapter != null)
        biometricAuthAdapterProvider.overrideWithValue(biometricAdapter),
      if (backupPicker != null)
        backupFilePickerProvider.overrideWithValue(backupPicker),
    ],
  );
  container.read(activeSessionStampProvider.notifier).activate('srv-a');
  return container;
}

Widget _appShell(
  ProviderContainer container,
  Widget home, {
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  final mode = _targetBrightness == Brightness.light ? ThemeMode.light : ThemeMode.dark;
  return UncontrolledProviderScope(
    key: UniqueKey(),
    container: container,
    child: MaterialApp(
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(preset: AppThemePreset.classicBlueBlack, brightness: Brightness.light),
      darkTheme: AppTheme.build(preset: AppThemePreset.classicBlueBlack, brightness: Brightness.dark),
      themeMode: mode,
      home: home,
    ),
  );
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    ensureTimeZonesInitialized();
    // ignore: avoid_print
    print('R2_THEME_APPLIED=$_r2Theme R2_SEED_APPLIED=$_r2SeedRaw');
  });

  if (_r2Part == 'all' || _r2Part == '1') {
    testWidgets('baseline_part1_auth_and_subscriptions', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // A01-cold-lock: real AppLockGate cold-launch automatic biometric flow
      // (A01-cover is native FLAG_SECURE overlay -> physical device inspection)
      SharedPreferences.setMockInitialValues({
        'subs_theme_glass': true,
        'subs_biometric_lock_enabled': true,
      });
      final coldPrefs = await SharedPreferences.getInstance();
      final coldAdapter = _PendingColdLockBiometricAdapter();
      final cColdLock = await _buildContainer(
        prefs: coldPrefs,
        subs: subs,
        biometricAdapter: coldAdapter,
      );
      addTearDown(() {
        coldAdapter.completeCancelledIfPending();
        cColdLock.dispose();
      });
      await tester.pumpWidget(
        _appShell(cColdLock, const AppLockGate(child: SubscriptionsScreen())),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 280));
      expect(coldAdapter.called, isTrue);
      expect(find.text('正在验证身份…'), findsOneWidget);
      await binding.takeScreenshot('A01-cold-lock');
      coldAdapter.completeCancelledIfPending();
      await tester.pump();
      await prefs.setBool('subs_biometric_lock_enabled', false);

      // A02
      await tester.pumpWidget(_appShell(c, const LoginScreen()));
      await _shot(binding, tester, 'A02-login');
      final cErr = await _buildContainer(prefs: prefs, subs: subs, authError: '用户名或密码错误');
      addTearDown(cErr.dispose);
      await tester.pumpWidget(_appShell(cErr, const LoginScreen()));
      await _shot(binding, tester, 'A02-login-error');

      // A03 (Real server picker sheet & edit server dialog)
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) {
        Future.microtask(() => showServerPickerSheet(
          context: ctx,
          profiles: _demoProfiles,
          activeProfile: _demoProfiles.first,
          onSelect: (_) {},
          onRemove: (_) async {},
          onEdit: ({
            required original,
            required alias,
            required baseUrl,
            required username,
            required password,
          }) async => null,
        ));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'A03-servers');

      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) {
        Future.microtask(() => showEditServerDialog(
          context: ctx,
          profile: _demoProfiles.first,
          onSave: ({
            required original,
            required alias,
            required baseUrl,
            required username,
            required password,
          }) async => null,
        ));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'A03-server-edit');

      // S01
      await tester.pumpWidget(_appShell(c, const SubscriptionsScreen()));
      await _shot(binding, tester, 'S01-list');
      final subScroll = find.byType(CustomScrollView).evaluate().isNotEmpty
          ? find.byType(CustomScrollView).first
          : find.byType(Scrollable).first;
      await tester.drag(subScroll, const Offset(0, -640), warnIfMissed: false);
      await _shot(binding, tester, 'S01-scrolled');
      await tester.drag(subScroll, const Offset(0, -2400), warnIfMissed: false);
      await _shot(binding, tester, 'S01-last-row');
      final cEmpty = await _buildContainer(prefs: prefs, subs: subs, emptySubs: true);
      addTearDown(cEmpty.dispose);
      await tester.pumpWidget(_appShell(cEmpty, const SubscriptionsScreen()));
      await _shot(binding, tester, 'S01-empty');
    });
  }

  if (_r2Part == 'all' || _r2Part == '2') {
    testWidgets('baseline_part2_search_detail_edit', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // S02 (real search & real zero-match query state)
      await tester.pumpWidget(_appShell(c, const SubscriptionsScreen()));
      await _settle(tester);
      final searchEntry = find.text('搜索名称、分类或备注');
      if (searchEntry.evaluate().isNotEmpty) {
        await tester.tap(searchEntry.first);
        await _settle(tester);
      } else if (find.byTooltip('搜索订阅').evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip('搜索订阅').first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'S02-search');
      if (find.byType(TextField).evaluate().isNotEmpty) {
        await tester.enterText(find.byType(TextField).first, '无匹配测试关键词XYZ');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await _settle(tester);
      }
      await _shot(binding, tester, 'S02-zero');

      await tester.pumpWidget(_appShell(c, const SubscriptionsScreen()));
      await _settle(tester);
      final filterBtn = find.byTooltip('筛选与排序');
      expect(filterBtn, findsOneWidget);
      await tester.tap(filterBtn);
      await _settle(tester, 260);
      await _shot(binding, tester, 'S02-filter');

      // S03
      await tester.pumpWidget(_appShell(c, SubscriptionDetailScreen(subscriptionId: subs.first.id)));
      await _shot(binding, tester, 'S03-detail');
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showSubscriptionActionsSheet(ctx, ref, subscription: subs.first, timezone: 'Asia/Shanghai'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S03-more');
      // S03-delete-confirm: triggered via real delete tile inside showSubscriptionActionsSheet
      await tester.tap(find.text('删除订阅').last);
      await _settle(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')), findsOneWidget);
      await _shot(binding, tester, 'S03-delete-confirm');

      // S04 - S05
      await tester.pumpWidget(_appShell(c, const SubscriptionFormScreen()));
      await _shot(binding, tester, 'S04-create');
      await tester.pumpWidget(_appShell(c, SubscriptionFormScreen(cloneFrom: subs.first)));
      await _shot(binding, tester, 'S04-clone');
      // S04-discard: triggered via real dirty form PopScope back action
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) {
        Future.microtask(() => Navigator.of(ctx).push(
          MaterialPageRoute<void>(builder: (_) => const SubscriptionFormScreen()),
        ));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, '未保存草稿测试');
      await _settle(tester);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
      await _settle(tester);
      expect(find.text('还有未保存的更改'), findsOneWidget);
      await _shot(binding, tester, 'S04-discard');
      await tester.pumpWidget(_appShell(c, SubscriptionFormScreen(editingSubscription: subs.first)));
      await _shot(binding, tester, 'S05-edit');

      // Real edit unknown-write conflict banner on SubscriptionFormScreen
      final cConflict = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(cConflict.dispose);
      final stamp = cConflict.read(activeSessionStampProvider)!;
      cConflict.read(unknownWriteTrackerProvider).recordUnknown(
        stamp,
        'edit:${subs.first.id}',
        UnknownWriteRecord(
          kind: UnknownWriteKind.edit,
          subscriptionId: subs.first.id,
          message: '提交状态未知，请先刷新核对，避免重复修改',
          recordedAt: DateTime.utc(2026, 12, 31, 4, 0),
        ),
      );
      await tester.pumpWidget(_appShell(cConflict, SubscriptionFormScreen(editingSubscription: subs.first)));
      await _shot(binding, tester, 'S05-edit-conflict');
    });
  }

  if (_r2Part == 'all' || _r2Part == '3') {
    testWidgets('baseline_part3_forms_calculator_renew_payment', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // S06-calculator: real MathAmountField expression preview
      await tester.pumpWidget(_appShell(c, const SubscriptionFormScreen()));
      await _settle(tester);
      final mathField = find.descendant(
        of: find.byType(MathAmountField),
        matching: find.byType(TextField),
      );
      if (mathField.evaluate().isNotEmpty) {
        await tester.enterText(mathField.first, '12+8');
        await _settle(tester);
      }
      await _shot(binding, tester, 'S06-calculator');

      // S06-category: real SubscriptionFormScreen scrolled to expanded category field
      final expandBtn = find.text('展开');
      if (expandBtn.evaluate().isNotEmpty) {
        await tester.tap(expandBtn.first);
        await _settle(tester);
      }
      final catLabel = find.text('分类');
      if (catLabel.evaluate().isNotEmpty) {
        await tester.ensureVisible(catLabel.first);
        await _settle(tester);
      } else {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -520), warnIfMissed: false);
        await _settle(tester);
      }
      await _shot(binding, tester, 'S06-category');

      // S07
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) {
        Future.microtask(() => showLunarDatePickerSheet(ctx, initialDate: DateTime.utc(2026, 12, 31), initialLunarMode: false, title: '选择到期日期'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S07-date');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) {
        Future.microtask(() => showLunarDatePickerSheet(ctx, initialDate: DateTime.utc(2026, 12, 31), initialLunarMode: true, title: '农历日期选择'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S07-lunar');

      // S08
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showRenewSheet(ctx, ref, subs.first, 'Asia/Shanghai'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S08-renew');

      // Real renew unknown-write reconcile banner inside showRenewSheet
      final cVerify = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(cVerify.dispose);
      final stamp = cVerify.read(activeSessionStampProvider)!;
      cVerify.read(unknownWriteTrackerProvider).recordUnknown(
        stamp,
        'renew:${subs.first.id}',
        UnknownWriteRecord(
          kind: UnknownWriteKind.renew,
          subscriptionId: subs.first.id,
          baselineExpiry: subs.first.expiryDate,
          message: '提交状态未知，请先核对，避免重复续订',
          recordedAt: DateTime.utc(2026, 12, 31, 4, 0),
        ),
      );
      await tester.pumpWidget(_appShell(cVerify, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showRenewSheet(ctx, ref, subs.first, 'Asia/Shanghai'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S08-verify');

      // S09
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) {
        Future.microtask(() => showPaymentEditorSheet(ctx, payment: subs.first.paymentHistory.first, timezone: 'Asia/Shanghai'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S09-payment');
      // S09-payment-delete: triggered via real delete icon on SubscriptionDetailScreen payment row
      await tester.pumpWidget(_appShell(c, SubscriptionDetailScreen(subscriptionId: subs.first.id)));
      await _settle(tester);
      final delPayBtn = find.byTooltip('删除此条支付记录');
      for (var step = 0; step < 5 && delPayBtn.evaluate().isEmpty; step++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -420), warnIfMissed: false);
        await _settle(tester);
      }
      await tester.ensureVisible(delPayBtn.first);
      await _settle(tester);
      await tester.tap(delPayBtn.first);
      await _settle(tester);
      expect(find.text('删除支付记录'), findsOneWidget);
      await _shot(binding, tester, 'S09-payment-delete');
    });
  }

  if (_r2Part == 'all' || _r2Part == '4') {
    testWidgets('baseline_part4_rules_dashboard_logs', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      final sampleTemplates = [
        ReminderRuleTemplate(
          id: 'tpl-1',
          name: '月付常用',
          rules: defaultPresetReminderRules(),
        ),
      ];

      // R01-rules: real ReminderRulesEditor inside Scaffold
      await tester.pumpWidget(_appShell(c, Scaffold(
        appBar: AppBar(title: const Text('提醒规则')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ReminderRulesEditor(
            rules: defaultPresetReminderRules(),
            templates: sampleTemplates,
            onChanged: (_) {},
          ),
        ),
      )));
      await _shot(binding, tester, 'R01-rules');

      // R01-rule-item: tap real '添加规则' chip to open real rule item bottom sheet
      final addRuleChip = find.text('添加规则');
      if (addRuleChip.evaluate().isNotEmpty) {
        await tester.tap(addRuleChip.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'R01-rule-item');

      // R01-template: close sheet, open real templates sheet
      await tester.pumpWidget(_appShell(c, Scaffold(
        appBar: AppBar(title: const Text('提醒规则')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ReminderRulesEditor(
            rules: defaultPresetReminderRules(),
            templates: sampleTemplates,
            onChanged: (_) {},
            onSaveTemplate: (_, _) async {},
          ),
        ),
      )));
      await _settle(tester);
      final tplChip = find.textContaining('模版');
      if (tplChip.evaluate().isNotEmpty) {
        await tester.tap(tplChip.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'R01-template');

      // R02-ack: real SubscriptionDetailScreen for overdue acknowledged sub-4
      await tester.pumpWidget(_appShell(c, const SubscriptionDetailScreen(subscriptionId: 'sub-4')));
      await _settle(tester);
      final ackFinder = find.text('已确认逾期提醒');
      if (ackFinder.evaluate().isNotEmpty) {
        await tester.ensureVisible(ackFinder.first);
        await _settle(tester);
      } else {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -600), warnIfMissed: false);
        await _settle(tester);
      }
      await _shot(binding, tester, 'R02-ack');

      // R02-reconcile-error: real rule toggle triggers syncFailed banner on SubscriptionDetailScreen
      final cSyncFail = await _buildContainer(prefs: prefs, subs: subs, failRuleSync: true);
      addTearDown(cSyncFail.dispose);
      await tester.pumpWidget(_appShell(cSyncFail, SubscriptionDetailScreen(subscriptionId: subs.first.id)));
      await _settle(tester);
      final ruleSwitch = find.byType(Switch);
      if (ruleSwitch.evaluate().isNotEmpty) {
        await tester.ensureVisible(ruleSwitch.first);
        await _settle(tester);
        await tester.tap(ruleSwitch.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'R02-reconcile-error');

      // D01
      await tester.pumpWidget(_appShell(c, const DashboardScreen()));
      await _shot(binding, tester, 'D01-dashboard');
      final dashScroll = find.byType(Scrollable).first;
      await tester.drag(dashScroll, const Offset(0, -450), warnIfMissed: false);
      await _shot(binding, tester, 'D01-due7');
      await tester.drag(dashScroll, const Offset(0, -450), warnIfMissed: false);
      await _shot(binding, tester, 'D01-payments');
      await tester.drag(dashScroll, const Offset(0, -450), warnIfMissed: false);
      await _shot(binding, tester, 'D01-breakdown');

      // L01
      await tester.pumpWidget(_appShell(c, const LogsScreen()));
      await _shot(binding, tester, 'L01-logs');
      final failedLog = find.textContaining('Netflix 推送失败');
      if (failedLog.evaluate().isNotEmpty) {
        await tester.tap(failedLog.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'L01-log-detail');
      await tester.pumpWidget(_appShell(c, const LogsScreen()));
      await _settle(tester);
      final schedTab = find.text('调度日志');
      if (schedTab.evaluate().isNotEmpty) {
        await tester.tap(schedTab.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'L01-scheduler');
    });
  }

  if (_r2Part == 'all' || _r2Part == '5') {
    testWidgets('baseline_part5_settings_channels', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({
        'subs_theme_glass': true,
        'subs_biometric_lock_enabled': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // T01
      await tester.pumpWidget(_appShell(c, const SettingsScreen()));
      await _shot(binding, tester, 'T01-settings');
      final cErr = await _buildContainer(prefs: prefs, subs: subs, bootstrapError: '网络超时，显示离线缓存');
      addTearDown(cErr.dispose);
      await tester.pumpWidget(_appShell(cErr, const SettingsScreen()));
      await _shot(binding, tester, 'T01-settings-error');

      // T02 (Real AppLockGate locked state with cancelled biometric adapter)
      await tester.pumpWidget(_appShell(c, const AccountSecurityScreen()));
      await _shot(binding, tester, 'T02-account');
      final cLock = await _buildContainer(
        prefs: prefs,
        subs: subs,
        biometricAdapter: _CancelledBiometricAdapter(),
      );
      addTearDown(cLock.dispose);
      await tester.pumpWidget(_appShell(cLock, const AppLockGate(child: SubscriptionsScreen())));
      await _settle(tester, 300);
      await _shot(binding, tester, 'T02-lock');

      // T03 (Real timezone picker sheet)
      await tester.pumpWidget(_appShell(c, const ScheduleSettingsScreen()));
      await _shot(binding, tester, 'T03-schedule');
      final tzTile = find.byKey(const Key('timezone_picker_tile'));
      if (tzTile.evaluate().isNotEmpty) {
        await tester.tap(tzTile.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'T03-timezone');

      // T04 - T05 (Real Bark test-send success & sanitized failure)
      await tester.pumpWidget(_appShell(c, const ChannelsListScreen()));
      await _shot(binding, tester, 'T04-channels');
      await tester.pumpWidget(_appShell(c, const ChannelDetailScreen(channelId: 'bark')));
      await _shot(binding, tester, 'T05-channel');

      final testBtn = find.byKey(const Key('channel_test_button'));
      if (testBtn.evaluate().isNotEmpty) {
        await tester.tap(testBtn.first);
        await _settle(tester);
        final confirmSend = find.text('发送测试');
        if (confirmSend.evaluate().isNotEmpty) {
          await tester.tap(confirmSend.last);
          await _settle(tester);
        }
      }
      await _shot(binding, tester, 'T05-bark-success');

      final cBarkFail = await _buildContainer(
        prefs: prefs,
        subs: subs,
        testChannelError: 'HTTP 502 Bad Gateway',
      );
      addTearDown(cBarkFail.dispose);
      await tester.pumpWidget(_appShell(cBarkFail, const ChannelDetailScreen(channelId: 'bark')));
      await _settle(tester);
      if (find.byKey(const Key('channel_test_button')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('channel_test_button')).first);
        await _settle(tester);
        final confirmSend = find.text('发送测试');
        if (confirmSend.evaluate().isNotEmpty) {
          await tester.tap(confirmSend.last);
          await _settle(tester);
        }
      }
      await _shot(binding, tester, 'T05-bark-failure');

      await tester.pumpWidget(_appShell(c, const ChannelDetailScreen(channelId: 'webhook')));
      await _shot(binding, tester, 'T05-webhook');
    });
  }

  if (_r2Part == 'all' || _r2Part == '6') {
    testWidgets('baseline_part6_integration_backup_notify', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);

      final tempBackup = File('${Directory.systemTemp.path}/r2_baseline_backup.json');
      await tempBackup.writeAsString(jsonEncode({
        'version': '3.2.0',
        'subscriptions': [
          {'id': 'b1', 'name': 'Backup Alpha', 'expiryDate': '2027-02-01T00:00:00Z', 'amount': 10, 'currency': 'CNY'},
          {'id': 'b2', 'name': 'Backup Beta', 'expiryDate': '2027-03-01T00:00:00Z', 'amount': 20, 'currency': 'USD'},
        ],
        'reminderRules': {'b1': [], 'b2': []},
        'categories': ['开发工具', '云服务'],
        'subscriptionIconsV1': [
          {'subscriptionId': 'b1', 'icon': {'v': 1, 'mode': 'symbol', 'value': 'cloud', 'color': 'blue'}},
        ],
      }));
      addTearDown(() async {
        if (await tempBackup.exists()) {
          await tempBackup.delete();
        }
      });

      final c = await _buildContainer(
        prefs: prefs,
        subs: subs,
        backupPicker: () async => (path: tempBackup.path, name: 'r2_baseline_backup.json'),
      );
      addTearDown(c.dispose);

      // T06
      await tester.pumpWidget(_appShell(c, const McpApiSettingsScreen()));
      await _shot(binding, tester, 'T06-integration');
      // T06-copy-confirm: triggered via real MCP token field + copy-with-token button
      final mcpField = find.byKey(const Key('mcp_token_field'));
      await tester.ensureVisible(mcpField);
      await tester.enterText(mcpField, 'demo-mcp-token-2026');
      await _settle(tester);
      final copyTokenBtn = find.byKey(const Key('copy_mcp_with_token_button'));
      await tester.ensureVisible(copyTokenBtn);
      await _settle(tester);
      await tester.tap(copyTokenBtn);
      await _settle(tester);
      expect(find.text('复制含明文令牌的配置'), findsOneWidget);
      await _shot(binding, tester, 'T06-copy-confirm');

      // T07 (Real preflight review & real restore result card)
      await tester.pumpWidget(_appShell(c, const BackupRestoreScreen()));
      await _shot(binding, tester, 'T07-backup');

      final pickBtn = find.byKey(const Key('pick_backup_button'));
      if (pickBtn.evaluate().isNotEmpty) {
        await tester.tap(pickBtn.first);
        await _settle(tester, 300);
      }
      final preflightTitle = find.textContaining('校验通过');
      if (preflightTitle.evaluate().isNotEmpty) {
        await tester.ensureVisible(preflightTitle.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'T07-restore-review');

      final restoreBtn = find.byKey(const Key('restore_submit_button'));
      if (restoreBtn.evaluate().isNotEmpty) {
        await tester.ensureVisible(restoreBtn.first);
        await _settle(tester);
        await tester.tap(restoreBtn.first);
        await _settle(tester, 300);
      }
      final resultCard = find.byKey(const Key('restore_result_card'));
      if (resultCard.evaluate().isNotEmpty) {
        await tester.ensureVisible(resultCard.first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'T07-restore-result');

      // T08 (T08-widget is Android launcher AppWidget -> physical device inspection)
      await tester.pumpWidget(_appShell(c, const LocalNotifySettingsScreen()));
      await _shot(binding, tester, 'T08-notify');

      final cDenied = await _buildContainer(prefs: prefs, subs: subs, denyNotifications: true);
      addTearDown(cDenied.dispose);
      await tester.pumpWidget(_appShell(cDenied, const LocalNotifySettingsScreen()));
      await _settle(tester, 260);
      await _shot(binding, tester, 'T08-notify-denied');
    });
  }

  if (_r2Part == 'all' || _r2Part == '7') {
    testWidgets('baseline_part7_appearance_update', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // T09
      await tester.pumpWidget(_appShell(c, const NavigationSettingsScreen()));
      await _shot(binding, tester, 'T09-theme');
      final navScroll = find.byType(Scrollable).first;
      await tester.drag(navScroll, const Offset(0, -320), warnIfMissed: false);
      await _shot(binding, tester, 'T09-dock');
      await tester.drag(navScroll, const Offset(0, -320), warnIfMissed: false);
      await _shot(binding, tester, 'T09-glass');
      await tester.drag(navScroll, const Offset(0, -320), warnIfMissed: false);
      await _shot(binding, tester, 'T09-preset');

      // T10 (Real update sheet)
      const updateInfo = AppUpdateInfo(
        currentVersion: '1.1.0',
        latestVersion: '1.2.0',
        hasUpdate: true,
        releaseTitle: 'v1.2.0',
        releaseNotes: 'R2 基线演示更新日志',
        releaseUrl: 'https://example.invalid/releases/v1.2.0',
      );
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showAppUpdateSheet(ctx, ref, updateInfo));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'T10-update');
    });
  }

  if (_r2Part == 'all' || _r2Part == '8') {
    testWidgets('baseline_part8_update_fail_navigation', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // T10 (Real failed verification state)
      const updateInfo = AppUpdateInfo(
        currentVersion: '1.1.0',
        latestVersion: '1.2.0',
        hasUpdate: true,
        releaseTitle: 'v1.2.0',
        releaseNotes: 'R2 基线演示更新日志',
        releaseUrl: 'https://example.invalid/releases/v1.2.0',
      );
      final cUpdFail = await _buildContainer(prefs: prefs, subs: subs, failUpdateDownload: true);
      addTearDown(cUpdFail.dispose);
      await tester.pumpWidget(_appShell(cUpdFail, Consumer(builder: (ctx, ref, _) {
        return Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showAppUpdateSheet(ctx, ref, updateInfo),
              child: const Text('打开更新弹窗'),
            ),
          ),
        );
      })));
      await _settle(tester);
      await tester.tap(find.text('打开更新弹窗'));
      await _settle(tester, 260);
      expect(find.text('发现新版本'), findsOneWidget);
      await _shot(binding, tester, 'T10-update-failed');

      // N01 (Real hidden-tab overflow menu on SubscriptionsScreen)
      await tester.pumpWidget(_appShell(c, const SubscriptionsScreen()));
      await _shot(binding, tester, 'N01-shell');

      const hiddenMetrics = ShellLayoutMetrics(
        useSideRail: false,
        showBottomBar: true,
        bottomBarOccupiedHeight: 72,
        contentBottomPadding: 96,
        effectiveSearch: DockSearch.top,
        hiddenIds: {DockId.dashboard, DockId.logs},
      );
      final miniRouter = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const ShellLayoutScope(
              metrics: hiddenMetrics,
              child: SubscriptionsScreen(),
            ),
          ),
        ],
      );
      addTearDown(miniRouter.dispose);
      final mode = _targetBrightness == Brightness.light ? ThemeMode.light : ThemeMode.dark;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          key: UniqueKey(),
          container: c,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(preset: AppThemePreset.classicBlueBlack, brightness: Brightness.light),
            darkTheme: AppTheme.build(preset: AppThemePreset.classicBlueBlack, brightness: Brightness.dark),
            themeMode: mode,
            routerConfig: miniRouter,
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byTooltip('更多操作').first);
      await _settle(tester, 260);
      expect(find.text('仪表盘'), findsOneWidget);
      await _shot(binding, tester, 'N01-hidden-menu');

      // N02 (Real deep link resolution via parseSubstrackerDeepLinkDetails)
      final parsedLink = parseSubstrackerDeepLinkDetails(
        Uri.parse('substracker://sub/sub-0?serverId=srv-a'),
      );
      final targetSubId = parsedLink?.route.startsWith('/subscriptions/') == true
          ? parsedLink!.route.replaceFirst('/subscriptions/', '')
          : subs.first.id;
      await tester.pumpWidget(_appShell(c, SubscriptionDetailScreen(subscriptionId: targetSubId)));
      await _shot(binding, tester, 'N02-deep-link');

      // N02-cross-server: triggered via real DeepLinkController server mismatch dialog
      await tester.pumpWidget(
        _appShell(c, const SubscriptionsScreen(), navigatorKey: rootNavigatorKey),
      );
      await _settle(tester);
      c.read(deepLinkControllerProvider.notifier).handleUri(
        Uri.parse('substracker://sub/sub-0?serverId=srv-b'),
      );
      await _settle(tester, 260);
      expect(find.text('切换服务器实例'), findsOneWidget);
      await _shot(binding, tester, 'N02-cross-server');
    });
  }

  if (_r2Part == 'all' || _r2Part == '9') {
    testWidgets('baseline_part9_icons_and_adaptive', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // I01 (Real icon picker sheet: default, custom character, auto match)
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        return Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showSubscriptionIconPickerSheet(ctx, ref, subscription: subs.first),
              child: const Text('打开图标选择'),
            ),
          ),
        );
      })));
      await _settle(tester);
      await tester.tap(find.text('打开图标选择'));
      await _settle(tester, 260);
      expect(find.byKey(const Key('icon_picker_save_button')), findsOneWidget);
      await _shot(binding, tester, 'I01-icon-picker');

      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showSubscriptionIconPickerSheet(
          ctx,
          ref,
          subscription: subs.first,
          initialPreference: const SubscriptionIconPreference.character('云', color: 'purple'),
        ));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'I01-icon-custom');

      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showSubscriptionIconPickerSheet(
          ctx,
          ref,
          subscription: subs[2],
          initialPreference: const SubscriptionIconPreference.auto(),
        ));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'I01-icon-auto');

      // I02-icon-conflict: triggered via real IconConflictException inside showSubscriptionIconPickerSheet
      // (I02-icon-migration is N/A on Android; only iOS has Flutter legacy icon migration)
      final cIconConflict = await _buildContainer(
        prefs: prefs,
        subs: subs,
        throwIconConflict: true,
      );
      addTearDown(cIconConflict.dispose);
      await tester.pumpWidget(_appShell(cIconConflict, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showSubscriptionIconPickerSheet(
          ctx,
          ref,
          subscription: subs.first,
          initialPreference: const SubscriptionIconPreference.character('云', color: 'purple'),
        ));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _settle(tester, 260);
      await tester.tap(find.byKey(const Key('icon_picker_save_button')));
      await _settle(tester, 260);
      expect(find.text('图标已被其他设备更新'), findsOneWidget);
      await _shot(binding, tester, 'I02-icon-conflict');

      // W01 (W01-fold / W02-widget-* are physical hardware / launcher items -> BLOCKED)
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => ColoredBox(
        color: Theme.of(ctx).scaffoldBackgroundColor,
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 1280,
              height: 800,
              child: MediaQuery(
                data: const MediaQueryData(size: Size(1280, 800)),
                child: Row(
                  children: [
                    const Expanded(child: SubscriptionsScreen(embeddedInWorkspace: true)),
                    const VerticalDivider(width: 1),
                    Expanded(child: SubscriptionDetailScreen(subscriptionId: subs.first.id)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ))));
      await _shot(binding, tester, 'W01-tablet');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => ColoredBox(
        color: Theme.of(ctx).scaffoldBackgroundColor,
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 840,
              height: 800,
              child: MediaQuery(
                data: const MediaQueryData(size: Size(840, 800)),
                child: const SubscriptionsScreen(),
              ),
            ),
          ),
        ),
      ))));
      await _shot(binding, tester, 'W01-resize');
    });
  }
}
