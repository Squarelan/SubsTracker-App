import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/log_entries.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/logs/logs_controller.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _MockAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-demo',
            name: '家庭节点',
            baseUrl: 'https://demo.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-demo',
          name: '家庭节点',
          baseUrl: 'https://demo.example.invalid',
          username: 'admin',
        ),
      );
}

class _LiveBootstrap extends BootstrapController {
  _LiveBootstrap(this._data);
  BootstrapData _data;

  void updateSubs(List<Subscription> subs) {
    _data = BootstrapData(
      version: _data.version,
      serverTime: _data.serverTime,
      timezone: _data.timezone,
      config: _data.config,
      categories: _data.categories,
      subscriptions: subs,
    );
    state = BootstrapViewState(
      data: _data,
      lastSyncedAt: DateTime(2026, 12, 27, 9, 30),
    );
  }

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: _data,
        lastSyncedAt: DateTime(2026, 12, 27, 9, 30),
      );

  @override
  Future<void> refresh() async {
    state = BootstrapViewState(
      data: _data,
      lastSyncedAt: DateTime(2026, 12, 27, 9, 30),
    );
  }
}

class _MockDashboard extends DashboardController {
  @override
  DashboardViewState build() => const DashboardViewState(
        stats: DashboardStats(
          monthlyExpense: MonthlyExpense(amount: 218.50),
          yearlyExpense: YearlyExpense(amount: 2622.00, monthlyAverage: 218.50),
          recurringExpense: RecurringExpense(
            monthly: 218.50,
            yearly: 2622.00,
            pricedCount: 28,
          ),
          exchangeRatesMeta: ExchangeRatesMeta(
            source: 'live',
            provider: 'demo',
          ),
          activeSubscriptions: ActiveSubscriptionsSummary(
            active: 28,
            total: 28,
            expiringSoon: 3,
          ),
          recentPayments: [
            {
              'subscriptionName': 'iCloud+ 家庭',
              'amount': 21.0,
              'currency': 'CNY',
              'date': '2026-12-20T00:00:00.000Z',
            },
          ],
          upcomingRenewals: [
            {
              'name': 'iCloud+ 家庭',
              'amount': 21.0,
              'currency': 'CNY',
              'amountCNY': 21.0,
              'daysUntilRenewal': 2,
            },
          ],
          expenseByType: [
            ExpenseSlice(label: '云服务', amount: 112, percentage: 51),
            ExpenseSlice(label: '流媒体', amount: 64, percentage: 29),
            ExpenseSlice(label: 'AI工具', amount: 42.5, percentage: 20),
          ],
          expenseByCategory: [
            ExpenseSlice(label: '云服务', amount: 112, percentage: 51),
            ExpenseSlice(label: '流媒体', amount: 64, percentage: 29),
            ExpenseSlice(label: 'AI工具', amount: 42.5, percentage: 20),
          ],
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
            key: 'n-1',
            timestamp: '2026-12-27T08:30:00.000Z',
            subId: 'sub-1',
            channel: 'bark',
            status: 'success',
            title: 'iCloud+ 家庭 即将到期',
            content: '将于 2 天后自动续费',
          ),
          NotifyLogEntry(
            key: 'n-2',
            timestamp: '2026-12-26T09:00:00.000Z',
            subId: 'sub-2',
            channel: 'telegram',
            status: 'success',
            title: '云盘存储 已续订',
            content: '已完成续费记录',
          ),
        ],
        schedLogs: [
          SchedulerLogEntry(
            key: 's-1',
            startedAt: '2026-12-27T08:00:00.000Z',
            finishedAt: '2026-12-27T08:00:02.000Z',
            timezone: 'Asia/Shanghai',
            currentHour: '08:00',
            inWindow: true,
            checkedCount: 28,
            matchedCount: 1,
            sentCount: 1,
            status: 'ok',
          ),
        ],
      );

  @override
  Future<void> loadNotifyLogs({bool reset = true}) async {}

  @override
  Future<void> loadSchedulerLogs() async {}
}

class _MockConfigRepo extends ConfigRepository {
  _MockConfigRepo() : super(_FakeApiClient());
  Map<String, dynamic> lastSaved = {};

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    lastSaved = Map<String, dynamic>.from(payload);
    return const ConfigUpdateResult(success: true);
  }
}

class _MockSubRepo extends SubscriptionRepository {
  _MockSubRepo(this.subs, this.onUpdated) : super(_FakeApiClient());
  final Map<String, Subscription> subs;
  final VoidCallback onUpdated;
  int createCalls = 0;

  @override
  Future<Subscription> getById(String id) async => subs[id]!;

  @override
  Future<List<ReminderRule>> getReminders(String subId) async =>
      subs[subId]?.reminderRules ?? const [];

  @override
  Future<Subscription> create(Map<String, dynamic> payload) async {
    createCalls++;
    final id = 'sub-new-$createCalls';
    final created = Subscription(
      id: id,
      name: payload['name'] as String? ?? '新订阅',
      category: payload['category'] as String? ?? '云服务',
      expiryDate: payload['expiryDate'] as String? ??
          DateTime.now().toUtc().add(const Duration(hours: 12)).toIso8601String(),
      amount: (payload['amount'] as num?)?.toDouble() ?? 19.9,
      currency: payload['currency'] as String? ?? 'CNY',
      periodValue: (payload['periodValue'] as num?)?.toInt() ?? 1,
      periodUnit: payload['periodUnit'] as String? ?? 'month',
      isActive: true,
    );
    subs[id] = created;
    onUpdated();
    return created;
  }

  @override
  Future<Subscription> update(String id, Map<String, dynamic> payload) async {
    final s = subs[id]!;
    final updated = Subscription(
      id: s.id,
      name: payload['name'] as String? ?? s.name,
      category: payload['category'] as String? ?? s.category,
      expiryDate: payload['expiryDate'] as String? ?? s.expiryDate,
      amount: (payload['amount'] as num?)?.toDouble() ?? s.amount,
      currency: payload['currency'] as String? ?? s.currency,
      isActive: payload['isActive'] as bool? ?? s.isActive,
    );
    subs[id] = updated;
    onUpdated();
    return updated;
  }
}

List<Subscription> _demoSubs([int count = 28]) {
  final now = DateTime.now().toUtc();
  return [
    for (var i = 1; i <= count; i++)
      Subscription(
        id: 'sub-$i',
        name: i == 1
            ? 'iCloud+ 家庭'
            : (i == 2 ? '云盘存储' : '订阅项目 $i'),
        category: i % 3 == 0 ? '云服务' : (i % 3 == 1 ? '流媒体' : 'AI工具'),
        expiryDate: now.add(Duration(days: i <= 3 ? i + 1 : i + 6)).toIso8601String(),
        amount: 10.0 + i,
        currency: 'CNY',
        isActive: true,
      ),
  ];
}

Future<ProviderContainer> _buildApp(
  WidgetTester tester, {
  required SharedPreferences prefs,
  required List<Subscription> subs,
  ThemeMode? modeOverride,
}) async {
  final subMap = {for (final s in subs) s.id: s};
  final bootstrap = _LiveBootstrap(
    BootstrapData(
      version: '3.2.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({
        'TIMEZONE': 'Asia/Shanghai',
        'NOTIFICATION_HOURS': ['09:00', '18:00'],
        'PAYMENT_HISTORY_LIMIT': 100,
      }),
      categories: const ['云服务', '流媒体', 'AI工具'],
      subscriptions: subs,
    ),
  );
  final repo = _MockSubRepo(
    subMap,
    () => bootstrap.updateSubs(subMap.values.toList()),
  );
  final cfgRepo = _MockConfigRepo();

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authControllerProvider.overrideWith(_MockAuth.new),
      bootstrapControllerProvider.overrideWith(() => bootstrap),
      dashboardControllerProvider.overrideWith(_MockDashboard.new),
      logsControllerProvider.overrideWith(_MockLogs.new),
      subscriptionRepositoryProvider.overrideWithValue(repo),
      configRepositoryProvider.overrideWithValue(cfgRepo),
      sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
    ],
  );
  container.read(activeSessionStampProvider.notifier).activate('srv-demo');

  final router = container.read(appRouterProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          final themeSettings = ref.watch(themeControllerProvider);
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(
              preset: themeSettings.preset,
              brightness: Brightness.light,
            ),
            darkTheme: AppTheme.build(
              preset: themeSettings.preset,
              brightness: Brightness.dark,
            ),
            themeMode: modeOverride ?? themeSettings.themeMode,
            routerConfig: router,
          );
        },
      ),
    ),
  );
  await _pause(tester, 700);
  return container;
}

Future<void> _pause(WidgetTester tester, [int ms = 650]) async {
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

  // 录屏 1：新建、保存、行内三点菜单、按压滑出取消（零 router.go）
  testWidgets('v3_rec1_create_save_row_menu_cancel', (tester) async {
    // ignore: avoid_print
    print('REC_MARKER:v3_rec1_create_save_row_menu_cancel:START');
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      'subs_theme_mode': 'dark',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = await _buildApp(tester, prefs: prefs, subs: _demoSubs());
    addTearDown(container.dispose);
    await _pause(tester, 900);

    // 1. 按压 `+` 按钮并滑出取消 -> 确认未跳转新建页
    final addBtn = find.byKey(const Key('add_subscription_fab'));
    expect(addBtn, findsOneWidget);
    final cancelG = await tester.startGesture(tester.getCenter(addBtn));
    await _pause(tester, 350);
    await cancelG.moveBy(const Offset(-140, 120));
    await _pause(tester, 350);
    await cancelG.up();
    await _pause(tester, 500);
    expect(find.byKey(const Key('sub_form_save_button')), findsNothing);

    // 2. 正常点击 `+` 进入新建页 -> 填表 -> 保存
    await tester.tap(addBtn);
    await _pause(tester, 700);
    expect(find.byKey(const Key('sub_form_name_field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('sub_form_name_field')),
      'V3 玻璃测试',
    );
    await _pause(tester, 500);
    FocusManager.instance.primaryFocus?.unfocus();
    await _pause(tester, 400);
    await tester.tap(find.byKey(const Key('sub_form_save_button')));
    await _pause(tester, 900);

    // 回到列表，确认新条目存在
    await tester.ensureVisible(find.text('V3 玻璃测试'));
    await _pause(tester, 300);
    expect(find.text('V3 玻璃测试'), findsOneWidget);

    // 3. 点击行内 `⋯` 菜单 -> 确认打开操作表且未误打开详情 -> 关闭
    final rowMore = find.byTooltip('iCloud+ 家庭 更多操作');
    expect(rowMore, findsOneWidget);
    await tester.tap(rowMore);
    await _pause(tester, 700);
    await tester.tapAt(const Offset(40, 120));
    await _pause(tester, 650);
    expect(find.byKey(const Key('detail_renew_button')), findsNothing);
    expect(find.text('iCloud+ 家庭'), findsOneWidget);
    await _pause(tester, 900);
    // ignore: avoid_print
    print('REC_MARKER:v3_rec1_create_save_row_menu_cancel:END');
  });

  // 录屏 2：进入底栏与液态玻璃设置 -> 排序日志到首位 -> 隐藏仪表盘 -> 改名 -> 切换标签模式 -> 灵动预设 -> 应用 -> 从顶部更多进入隐藏页 -> 模拟重启恢复
  testWidgets('v3_rec2_dock_customize_reorder_hide_restart', (tester) async {
    // ignore: avoid_print
    print('REC_MARKER:v3_rec2_dock_customize_reorder_hide_restart:START');
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      'subs_theme_mode': 'dark',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = await _buildApp(tester, prefs: prefs, subs: _demoSubs());
    await _pause(tester, 900);

    // 通过底栏真实点击进入「设置」
    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('设置'),
    ));
    await _pause(tester, 650);

    // 滚动并点击「底栏与液态玻璃」
    final entry = find.byKey(const Key('nav_glass_settings_entry'));
    await tester.scrollUntilVisible(entry, 250);
    await _pause(tester, 450);
    await tester.tap(entry);
    await _pause(tester, 750);

    // 切换标签模式：仅图标 -> 仅文字 -> 图文
    await tester.ensureVisible(find.text('仅图标'));
    await tester.tap(find.text('仅图标'));
    await _pause(tester, 450);
    await tester.ensureVisible(find.text('仅文字'));
    await tester.tap(find.text('仅文字'));
    await _pause(tester, 450);
    await tester.ensureVisible(find.text('图文'));
    await tester.tap(find.text('图文'));
    await _pause(tester, 450);

    // 点击「灵动」推荐方案
    await tester.ensureVisible(find.byKey(const Key('nav_dynamic_preset_button')));
    await tester.tap(find.byKey(const Key('nav_dynamic_preset_button')));
    await _pause(tester, 600);

    // 切到「项目管理」标签：将日志上移到第一位，重命名为「动态」，隐藏仪表盘
    await tester.ensureVisible(find.text('项目管理'));
    await tester.tap(find.text('项目管理'));
    await _pause(tester, 550);
    final logsTile = find.byKey(const ValueKey('dock_item_logs'));
    await tester.ensureVisible(logsTile);
    await _pause(tester, 250);
    await tester.tap(
      find.descendant(of: logsTile, matching: find.byTooltip('上移')),
    );
    await _pause(tester, 350);
    await tester.ensureVisible(logsTile);
    await tester.tap(
      find.descendant(of: logsTile, matching: find.byTooltip('上移')),
    );
    await _pause(tester, 400);
    await tester.ensureVisible(logsTile);
    await tester.tap(
      find.descendant(of: logsTile, matching: find.byTooltip('重命名')),
    );
    await _pause(tester, 450);
    await tester.enterText(find.byType(TextField).last, '动态');
    await _pause(tester, 350);
    await tester.tap(find.text('确定'));
    await _pause(tester, 450);
    final dashSwitch = find.byKey(const Key('dock_visible_dashboard'));
    await tester.ensureVisible(dashSwitch);
    await tester.tap(dashSwitch);
    await _pause(tester, 500);

    // 应用并退出回到主壳
    await tester.tap(find.byKey(const Key('nav_settings_apply_button')));
    await _pause(tester, 750);
    await tester.tap(find.byTooltip('返回'));
    await _pause(tester, 650);

    // 切回订阅 -> 验证独立搜索按钮出现，且「仪表盘」可从顶部 `⋯` 进入
    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('订阅'),
    ));
    await _pause(tester, 650);
    expect(find.byKey(const Key('dock_detached_search_button')), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await _pause(tester, 550);
    expect(find.text('仪表盘'), findsOneWidget);
    await tester.tap(find.text('仪表盘'));
    await _pause(tester, 750);
    expect(find.text('返回订阅'), findsNothing);
    expect(find.byTooltip('返回订阅'), findsOneWidget);

    // 模拟冷启动重启：先卸载旧树，再销毁容器并用同一 SharedPreferences 重新构建
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    container.dispose();
    final restarted = await _buildApp(tester, prefs: prefs, subs: _demoSubs());
    addTearDown(restarted.dispose);
    await _pause(tester, 650);
    final savedPrefs = restarted.read(navigationPreferencesProvider);
    expect(savedPrefs.order.first, DockId.logs);
    expect(savedPrefs.hidden, contains(DockId.dashboard));
    expect(savedPrefs.search, DockSearch.detached);
    await _pause(tester, 900);
    // ignore: avoid_print
    print('REC_MARKER:v3_rec2_dock_customize_reorder_hide_restart:END');
  });

  // 录屏 3：独立搜索跨标签往返、滚动收起/展开滞回、横向拖动切页与系统返回（零 router.go）
  testWidgets('v3_rec3_search_detached_scroll_drag_back', (tester) async {
    // ignore: avoid_print
    print('REC_MARKER:v3_rec3_search_detached_scroll_drag_back:START');
    final initialNav = const NavigationPreferences(
      search: DockSearch.detached,
      scroll: DockScroll.compact,
      floating: true,
      widthPercent: 94,
      bottomGap: 14,
      drag: true,
      haptics: true,
    );
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      'subs_theme_mode': 'dark',
      kNavigationPreferencesKey: initialNav.encode(),
    });
    final prefs = await SharedPreferences.getInstance();
    final container = await _buildApp(tester, prefs: prefs, subs: _demoSubs(35));
    addTearDown(container.dispose);
    await _pause(tester, 900);

    // 先切到「日志」作为来源标签
    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('日志'),
    ));
    await _pause(tester, 700);

    // 点击底栏独立搜索按钮 -> 输入查询 -> 点取消返回来源「日志」
    await tester.tap(find.byKey(const Key('dock_detached_search_button')));
    await _pause(tester, 650);
    await tester.enterText(find.byType(TextField).first, '云盘');
    await _pause(tester, 650);
    await tester.tap(find.byKey(const Key('search_cancel_button')));
    await _pause(tester, 700);

    // 切回订阅并滚动列表演示底栏收缩/展开滞回
    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('订阅'),
    ));
    await _pause(tester, 650);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -480));
    await _pause(tester, 650);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 320));
    await _pause(tester, 650);

    // 打开一条订阅详情后触发系统返回，确认仅弹出详情不退出应用
    await tester.ensureVisible(find.text('iCloud+ 家庭'));
    await tester.tap(find.text('iCloud+ 家庭'));
    await _pause(tester, 700);
    await tester.binding.handlePopRoute();
    await _pause(tester, 650);

    // 横向拖动底栏滑过多个槽位切页
    final bar = find.byType(FloatingLiquidBottomBar);
    final rect = tester.getRect(bar);
    final g = await tester.startGesture(
      Offset(rect.left + rect.width * 0.14, rect.center.dy),
    );
    await _pause(tester, 250);
    await g.moveTo(Offset(rect.left + rect.width * 0.40, rect.center.dy));
    await _pause(tester, 250);
    await g.moveTo(Offset(rect.left + rect.width * 0.68, rect.center.dy));
    await _pause(tester, 250);
    await g.up();
    await _pause(tester, 900);
    // ignore: avoid_print
    print('REC_MARKER:v3_rec3_search_detached_scroll_drag_back:END');
  });

  // 录屏 4：浅色/深色切换、玻璃关闭/低动效降级、批次 E 各页巡检（仪表盘、日志、通知渠道、时区与调度、账号安全）
  testWidgets('v3_rec4_light_dark_complex_low_motion_batch_e', (tester) async {
    // ignore: avoid_print
    print('REC_MARKER:v3_rec4_light_dark_complex_low_motion_batch_e:START');
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      'subs_theme_mode': 'light',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = await _buildApp(tester, prefs: prefs, subs: _demoSubs());
    addTearDown(container.dispose);
    await _pause(tester, 900);

    // 1. 浅色模式下进入仪表盘
    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('仪表盘'),
    ));
    await _pause(tester, 750);

    // 2. 进入日志（Batch E 折叠头与详情 AdaptiveSheet）
    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('日志'),
    ));
    await _pause(tester, 750);
    if (find.text('iCloud+ 家庭 即将到期').evaluate().isNotEmpty) {
      await tester.tap(find.text('iCloud+ 家庭 即将到期').first);
      await _pause(tester, 650);
      await tester.tapAt(const Offset(40, 120));
      await _pause(tester, 550);
    }

    // 3. 进入设置 -> 切换深色 + 关闭液态玻璃验证降级 -> 打开时区与调度
    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('设置'),
    ));
    await _pause(tester, 650);
    await container.read(themeControllerProvider.notifier).setThemeMode(ThemeMode.dark);
    await _pause(tester, 650);

    final scheduleEntry = find.text('时区与分钟级发送时段');
    await tester.scrollUntilVisible(scheduleEntry, 250);
    await _pause(tester, 450);
    await tester.tap(scheduleEntry);
    await _pause(tester, 750);
    await tester.tap(find.byTooltip('返回'));
    await _pause(tester, 600);

    // 4. 进入底栏与液态玻璃 -> 切换复杂/实色预览背景 -> 关闭总开关看实底降级
    final navEntry = find.byKey(const Key('nav_glass_settings_entry'));
    await tester.scrollUntilVisible(navEntry, -250);
    await _pause(tester, 400);
    await tester.tap(navEntry);
    await _pause(tester, 700);
    if (find.text('复杂背景').evaluate().isNotEmpty) {
      await tester.tap(find.text('复杂背景'));
      await _pause(tester, 650);
      await tester.tap(find.text('实色背景'));
      await _pause(tester, 550);
    }
    await tester.ensureVisible(find.text('玻璃与按钮'));
    await tester.tap(find.text('玻璃与按钮'));
    await _pause(tester, 550);
    await container.read(themeControllerProvider.notifier).setGlassEnabled(false);
    await _pause(tester, 750);
    expect(find.textContaining('全局液态玻璃总开关已关闭'), findsOneWidget);

    // 切回玻璃开启并停顿收尾（勿调用 SystemNavigator.pop，避免提前结束集成测试）
    await container.read(themeControllerProvider.notifier).setGlassEnabled(true);
    await _pause(tester, 900);
    // ignore: avoid_print
    print('REC_MARKER:v3_rec4_light_dark_complex_low_motion_batch_e:END');
  });
}
