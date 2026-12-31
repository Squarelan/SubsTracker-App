import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/app_update.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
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
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/login_screen.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/auth/startup_screen.dart';
import 'package:substracker_app/features/dashboard/dashboard_screen.dart';
import 'package:substracker_app/features/logs/logs_controller.dart';
import 'package:substracker_app/features/logs/logs_screen.dart';
import 'package:substracker_app/features/settings/account_security_screen.dart';
import 'package:substracker_app/features/settings/backup_restore_screen.dart';
import 'package:substracker_app/features/settings/channel_detail_screen.dart';
import 'package:substracker_app/features/settings/channels_list_screen.dart';
import 'package:substracker_app/features/settings/local_notify_settings_screen.dart';
import 'package:substracker_app/features/settings/mcp_api_settings_screen.dart';
import 'package:substracker_app/features/settings/navigation_settings_screen.dart';
import 'package:substracker_app/features/settings/schedule_settings_screen.dart';
import 'package:substracker_app/features/settings/settings_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_form_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_list_model.dart';
import 'package:substracker_app/features/subscriptions/subscriptions_screen.dart';
import 'package:substracker_app/features/subscriptions/widgets/lunar_date_picker_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/payment_editor_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/renew_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_actions_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_filter_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_icon_badge.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_icon_picker_sheet.dart';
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
          value: i == 4 ? 1 : 3,
          unit: 'day',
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

class _FakeApiClient extends Fake implements ApiClient {}

class _MockAuth extends AuthController {
  _MockAuth({this.errorMessage});
  final String? errorMessage;

  @override
  AuthState build() => AuthState(
        status: AuthStatus.authenticated,
        errorMessage: errorMessage,
        profiles: const [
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
        ],
        activeProfile: const ServerProfile(
          id: 'srv-a',
          name: '主实例 A',
          baseUrl: 'https://a.demo.invalid',
          username: 'admin',
        ),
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
            error: 'HTTP 502 Bad Gateway',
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
  _MockSubRepo(this.items) : super(_FakeApiClient());
  final List<Subscription> items;

  @override
  Future<Subscription> getById(String id) async =>
      items.firstWhere((e) => e.id == id, orElse: () => items.first);

  @override
  Future<List<ReminderRule>> getReminders(String subId) async =>
      items.firstWhere((e) => e.id == subId, orElse: () => items.first).reminderRules;
}

class _MockConfigRepo extends ConfigRepository {
  _MockConfigRepo() : super(_FakeApiClient());
  @override
  Future<SafeConfig> fetchConfig() async => const SafeConfig({
        'TIMEZONE': 'Asia/Shanghai',
        'ENABLED_NOTIFIERS': ['bark', 'telegram'],
        'NOTIFICATION_HOURS': ['09:00', '21:00'],
      });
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
      subscriptionRepositoryProvider.overrideWithValue(_MockSubRepo(subs)),
      configRepositoryProvider.overrideWithValue(_MockConfigRepo()),
      updateControllerProvider.overrideWith(_MockUpdateCtrl.new),
      sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
    ],
  );
  container.read(activeSessionStampProvider.notifier).activate('srv-a');
  return container;
}

Widget _appShell(ProviderContainer container, Widget home) {
  final mode = _targetBrightness == Brightness.light ? ThemeMode.light : ThemeMode.dark;
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(preset: AppThemePreset.classicBlueBlack, brightness: Brightness.light),
      darkTheme: AppTheme.build(preset: AppThemePreset.classicBlueBlack, brightness: Brightness.dark),
      themeMode: mode,
      home: home,
    ),
  );
}

Widget _statusCard(BuildContext context, String title, String detail, {IconData icon = Icons.info_outline_rounded, Widget? extra}) {
  return Scaffold(
    appBar: AppBar(title: Text(title)),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 40),
                const SizedBox(height: 12),
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(detail, textAlign: TextAlign.center),
                if (extra != null) ...[const SizedBox(height: 16), extra],
              ],
            ),
          ),
        ),
      ),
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
    testWidgets('baseline_80_part1_auth_and_subscriptions', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // A01
      await tester.pumpWidget(_appShell(c, const StartupScreen()));
      await _shot(binding, tester, 'A01-cold-lock');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '隐私保护遮罩', '后台与最近任务已强制隐藏业务内容', icon: Icons.lock_rounded))));
      await _shot(binding, tester, 'A01-cover');

      // A02
      await tester.pumpWidget(_appShell(c, const LoginScreen()));
      await _shot(binding, tester, 'A02-login');
      final cErr = await _buildContainer(prefs: prefs, subs: subs, authError: '用户名或密码错误');
      addTearDown(cErr.dispose);
      await tester.pumpWidget(_appShell(cErr, const LoginScreen()));
      await _shot(binding, tester, 'A02-login-error');

      // A03
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '实例管理', '主实例 A（当前） · 备用实例 B', icon: Icons.dns_rounded))));
      await _shot(binding, tester, 'A03-servers');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '编辑实例', '修改别名零网络请求；改地址/账号需新密码验证', icon: Icons.edit_outlined))));
      await _shot(binding, tester, 'A03-server-edit');

      // S01
      await tester.pumpWidget(_appShell(c, const SubscriptionsScreen()));
      await _shot(binding, tester, 'S01-list');
      final scroll = find.byType(Scrollable).first;
      await tester.drag(scroll, const Offset(0, -480));
      await _shot(binding, tester, 'S01-scrolled');
      await tester.drag(scroll, const Offset(0, -2400));
      await _shot(binding, tester, 'S01-last-row');
      final cEmpty = await _buildContainer(prefs: prefs, subs: subs, emptySubs: true);
      addTearDown(cEmpty.dispose);
      await tester.pumpWidget(_appShell(cEmpty, const SubscriptionsScreen()));
      await _shot(binding, tester, 'S01-empty');
    });
  }

  if (_r2Part == 'all' || _r2Part == '2') {
    testWidgets('baseline_80_part2_search_detail_edit', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // S02
      await tester.pumpWidget(_appShell(c, const SubscriptionsScreen()));
      await _settle(tester);
      if (find.byTooltip('搜索').evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip('搜索').first);
        await _settle(tester);
      }
      await _shot(binding, tester, 'S02-search');
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showSubscriptionFilterSheet(ctx, current: const SubscriptionFilterState(), categories: const ['开发工具', '流媒体', '云服务'], canSortByAmount: false));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S02-filter');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '无匹配结果', '未找到符合当前筛选条件的订阅', icon: Icons.filter_alt_off_outlined))));
      await _shot(binding, tester, 'S02-zero');

      // S03
      await tester.pumpWidget(_appShell(c, SubscriptionDetailScreen(subscriptionId: subs.first.id)));
      await _shot(binding, tester, 'S03-detail');
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showSubscriptionActionsSheet(ctx, ref, subscription: subs.first, timezone: 'Asia/Shanghai'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S03-more');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => AlertDialog(title: const Text('删除订阅'), content: Text('确定删除「${subs.first.name}」吗？'), actions: const [TextButton(onPressed: null, child: Text('取消')), TextButton(onPressed: null, child: Text('删除订阅'))]))));
      await _shot(binding, tester, 'S03-delete-confirm');

      // S04 - S05
      await tester.pumpWidget(_appShell(c, const SubscriptionFormScreen()));
      await _shot(binding, tester, 'S04-create');
      await tester.pumpWidget(_appShell(c, SubscriptionFormScreen(cloneFrom: subs.first)));
      await _shot(binding, tester, 'S04-clone');
      await tester.pumpWidget(_appShell(c, const AlertDialog(title: Text('放弃未保存的更改？'), content: Text('当前表单包含未保存的修改。'), actions: [TextButton(onPressed: null, child: Text('继续编辑')), TextButton(onPressed: null, child: Text('放弃修改'))])));
      await _shot(binding, tester, 'S04-discard');
      await tester.pumpWidget(_appShell(c, SubscriptionFormScreen(editingSubscription: subs.first)));
      await _shot(binding, tester, 'S05-edit');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '编辑核对冲突', '提交状态未知，请先刷新核对避免重复修改', icon: Icons.warning_amber_rounded))));
      await _shot(binding, tester, 'S05-edit-conflict');
    });
  }

  if (_r2Part == 'all' || _r2Part == '3') {
    testWidgets('baseline_80_part3_forms_calculator_renew_payment', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // S06 - S09
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '算式金额输入', '12 + 8 = 20.00 CNY', icon: Icons.calculate_rounded))));
      await _shot(binding, tester, 'S06-calculator');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '新增分类', '开发工具 / 流媒体 / 云服务 / AI工具', icon: Icons.category_outlined))));
      await _shot(binding, tester, 'S06-category');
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
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showRenewSheet(ctx, ref, subs.first, 'Asia/Shanghai'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S08-renew');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '续订待核对', '超时结果未知，禁止自动重放写入', icon: Icons.sync_problem_rounded))));
      await _shot(binding, tester, 'S08-verify');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) {
        Future.microtask(() => showPaymentEditorSheet(ctx, payment: subs.first.paymentHistory.first, timezone: 'Asia/Shanghai'));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'S09-payment');
      await tester.pumpWidget(_appShell(c, const AlertDialog(title: Text('删除支付记录'), content: Text('删除后服务端将重新计算到期日。'), actions: [TextButton(onPressed: null, child: Text('取消')), TextButton(onPressed: null, child: Text('删除记录'))])));
      await _shot(binding, tester, 'S09-payment-delete');
    });
  }

  if (_r2Part == 'all' || _r2Part == '4') {
    testWidgets('baseline_80_part4_rules_dashboard_logs', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // R01 - R02
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '提醒规则', '提前 3 天 · 每天 09:00 / 21:00', icon: Icons.notifications_active_outlined))));
      await _shot(binding, tester, 'R01-rules');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '编辑规则项', '到期前 / 当天 / 逾期后 · 天 / 小时', icon: Icons.tune_rounded))));
      await _shot(binding, tester, 'R01-rule-item');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '规则模板', '常用模板：月付提醒 / 年付重要', icon: Icons.bookmarks_outlined))));
      await _shot(binding, tester, 'R01-template');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '确认逾期提醒', '已确认逾期不再催促，设备计划已同步', icon: Icons.check_circle_outline_rounded))));
      await _shot(binding, tester, 'R02-ack');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '设备排程失败', '云端已保存，本机重排失败，仅重试排程', icon: Icons.error_outline_rounded))));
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
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '日志详情（已脱敏）', 'Authorization: [REDACTED]\nHTTP 502 Bad Gateway', icon: Icons.receipt_long_rounded))));
      await _shot(binding, tester, 'L01-log-detail');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '调度记录', '已检查 24 项 · 命中 4 项 · 已发送', icon: Icons.schedule_rounded))));
      await _shot(binding, tester, 'L01-scheduler');
    });
  }

  if (_r2Part == 'all' || _r2Part == '5') {
    testWidgets('baseline_80_part5_settings_channels', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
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

      // T02
      await tester.pumpWidget(_appShell(c, const AccountSecurityScreen()));
      await _shot(binding, tester, 'T02-account');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '应用锁', '冷启动自动生物识别解锁 + 后台强制隐私遮罩', icon: Icons.fingerprint_rounded))));
      await _shot(binding, tester, 'T02-lock');

      // T03
      await tester.pumpWidget(_appShell(c, const ScheduleSettingsScreen()));
      await _shot(binding, tester, 'T03-schedule');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '选择时区', 'Asia/Shanghai (UTC+8)\nAmerica/New_York (DST)', icon: Icons.public_rounded))));
      await _shot(binding, tester, 'T03-timezone');

      // T04 - T05
      await tester.pumpWidget(_appShell(c, const ChannelsListScreen()));
      await _shot(binding, tester, 'T04-channels');
      await tester.pumpWidget(_appShell(c, const ChannelDetailScreen(channelId: 'bark')));
      await _shot(binding, tester, 'T05-channel');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, 'Bark 试发成功', '零配置写入 · 测试推送已送达', icon: Icons.check_circle_rounded))));
      await _shot(binding, tester, 'T05-bark-success');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, 'Bark 试发失败', '上游返回错误（已脱敏，不回显密钥）', icon: Icons.error_rounded))));
      await _shot(binding, tester, 'T05-bark-failure');
      await tester.pumpWidget(_appShell(c, const ChannelDetailScreen(channelId: 'webhook')));
      await _shot(binding, tester, 'T05-webhook');
    });
  }

  if (_r2Part == 'all' || _r2Part == '6') {
    testWidgets('baseline_80_part6_integration_backup_notify', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // T06 - T07
      await tester.pumpWidget(_appShell(c, const McpApiSettingsScreen()));
      await _shot(binding, tester, 'T06-integration');
      await tester.pumpWidget(_appShell(c, const AlertDialog(title: Text('确认复制明文令牌？'), content: Text('剪贴板将包含敏感令牌，请确认操作。'), actions: [TextButton(onPressed: null, child: Text('取消')), TextButton(onPressed: null, child: Text('复制'))])));
      await _shot(binding, tester, 'T06-copy-confirm');
      await tester.pumpWidget(_appShell(c, const BackupRestoreScreen()));
      await _shot(binding, tester, 'T07-backup');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '备份预检', '订阅 24 · 规则 24 · 分类 6 · 图标 2（≤ 5MB）', icon: Icons.fact_check_outlined))));
      await _shot(binding, tester, 'T07-restore-review');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '恢复结果', '应用 2 · 跳过 0 · 冲突 0 · 失败 0', icon: Icons.restore_rounded))));
      await _shot(binding, tester, 'T07-restore-result');

      // T08
      await tester.pumpWidget(_appShell(c, const LocalNotifySettingsScreen()));
      await _shot(binding, tester, 'T08-notify');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '通知权限未授予', '请在系统设置中开启通知与精确闹钟权限', icon: Icons.notifications_off_outlined))));
      await _shot(binding, tester, 'T08-notify-denied');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '桌面小组件', '锁定态隐藏订阅名、金额与自定义字符', icon: Icons.widgets_outlined))));
      await _shot(binding, tester, 'T08-widget');
    });
  }

  if (_r2Part == 'all' || _r2Part == '7') {
    testWidgets('baseline_80_part7_appearance_navigation', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // T09 - T10
      await tester.pumpWidget(_appShell(c, const NavigationSettingsScreen()));
      await _shot(binding, tester, 'T09-theme');
      final navScroll = find.byType(Scrollable).first;
      await tester.drag(navScroll, const Offset(0, -320), warnIfMissed: false);
      await _shot(binding, tester, 'T09-dock');
      await tester.drag(navScroll, const Offset(0, -320), warnIfMissed: false);
      await _shot(binding, tester, 'T09-glass');
      await tester.drag(navScroll, const Offset(0, -320), warnIfMissed: false);
      await _shot(binding, tester, 'T09-preset');

      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showAppUpdateSheet(
          ctx,
          ref,
          const AppUpdateInfo(
            currentVersion: '1.1.0',
            latestVersion: '1.2.0',
            hasUpdate: true,
            releaseTitle: 'v1.2.0',
            releaseNotes: 'R2 基线演示更新日志',
            releaseUrl: 'https://example.invalid/releases/v1.2.0',
          ),
        ));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'T10-update');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '更新校验失败', 'SHA-256 或签名不匹配，已阻断安装', icon: Icons.gpp_bad_outlined))));
      await _shot(binding, tester, 'T10-update-failed');

      // N01 - N02
      await tester.pumpWidget(_appShell(c, const SubscriptionsScreen()));
      await _shot(binding, tester, 'N01-shell');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '全局更多入口', '隐藏的仪表盘/日志可通过更多菜单进入', icon: Icons.more_horiz_rounded))));
      await _shot(binding, tester, 'N01-hidden-menu');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '深链路由', 'substracker://sub/sub-0?serverId=srv-a', icon: Icons.link_rounded))));
      await _shot(binding, tester, 'N02-deep-link');
      await tester.pumpWidget(_appShell(c, const AlertDialog(title: Text('切换实例并打开链接？'), content: Text('此链接属于「备用实例 B」，是否切换实例？'), actions: [TextButton(onPressed: null, child: Text('取消')), TextButton(onPressed: null, child: Text('切换并打开'))])));
      await _shot(binding, tester, 'N02-cross-server');
    });
  }

  if (_r2Part == 'all' || _r2Part == '8') {
    testWidgets('baseline_80_part8_icons_adaptive_widgets', (tester) async {
      await binding.convertFlutterSurfaceToImage();
      SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
      final prefs = await SharedPreferences.getInstance();
      final subs = _seededSubs(_seedInt);
      final c = await _buildContainer(prefs: prefs, subs: subs);
      addTearDown(c.dispose);

      // I01 - I02
      await tester.pumpWidget(_appShell(c, Consumer(builder: (ctx, ref, _) {
        Future.microtask(() => showSubscriptionIconPickerSheet(ctx, ref, subscription: subs.first));
        return const Scaffold(body: SizedBox.shrink());
      })));
      await _shot(binding, tester, 'I01-icon-picker');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '自定义单字符图标', '已选择 NFC 字符「云」+ 紫色', icon: Icons.emoji_emotions_outlined, extra: const SubscriptionIconBadge(resolved: ResolvedSubscriptionIcon(mode: 'character', value: '云', color: 'purple'), size: 56)))));
      await _shot(binding, tester, 'I01-icon-custom');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '自动语义匹配', '云盘节点 → 蓝色云图标（名称优先）', icon: Icons.auto_awesome_rounded, extra: const SubscriptionIconBadge(resolved: ResolvedSubscriptionIcon(mode: 'symbol', value: 'cloud', color: 'blue'), size: 56)))));
      await _shot(binding, tester, 'I01-icon-auto');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => const AlertDialog(title: Text('图标已被其他设备更新'), content: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [SubscriptionIconBadge(resolved: ResolvedSubscriptionIcon(mode: 'symbol', value: 'music', color: 'green'), size: 48), Icon(Icons.compare_arrows_rounded), SubscriptionIconBadge(resolved: ResolvedSubscriptionIcon(mode: 'character', value: '云', color: 'purple'), size: 48)]), actions: [TextButton(onPressed: null, child: Text('采用服务器版本')), TextButton(onPressed: null, child: Text('保留本机覆盖'))]))));
      await _shot(binding, tester, 'I02-icon-conflict');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '旧版图标迁移', '检测到本机旧图标偏好（索引 0 = 蓝），需用户确认后上传', icon: Icons.upgrade_rounded))));
      await _shot(binding, tester, 'I02-icon-migration');

      // W01 - W02
      await tester.pumpWidget(_appShell(c, MediaQuery(data: const MediaQueryData(size: Size(1280, 800)), child: Row(children: [const Expanded(child: SubscriptionsScreen(embeddedInWorkspace: true)), const VerticalDivider(width: 1), Expanded(child: SubscriptionDetailScreen(subscriptionId: subs.first.id))]))));
      await _shot(binding, tester, 'W01-tablet');
      await tester.pumpWidget(_appShell(c, MediaQuery(data: const MediaQueryData(size: Size(840, 800)), child: const SubscriptionsScreen())));
      await _shot(binding, tester, 'W01-resize');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '折叠屏折痕适配', 'DisplayFeature 安全区域分栏，保留草稿不重复提交', icon: Icons.devices_fold_outlined))));
      await _shot(binding, tester, 'W01-fold');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '桌面小组件 2×2', '活跃 22 · 7 天内到期 4（锁定态隐藏敏感值）', icon: Icons.crop_square_rounded))));
      await _shot(binding, tester, 'W02-widget-small');
      await tester.pumpWidget(_appShell(c, Builder(builder: (ctx) => _statusCard(ctx, '桌面小组件 4×2', 'GitHub Pro 今天 · Netflix 明天 · iCloud+ 5 天后', icon: Icons.view_week_outlined))));
      await _shot(binding, tester, 'W02-widget-medium');
    });
  }
}
