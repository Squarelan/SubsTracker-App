import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/payment_record.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/settings/backup_restore_screen.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _FakeAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-a',
            name: 'Instance A',
            baseUrl: 'https://a.example.invalid/sub',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-a',
          name: 'Instance A',
          baseUrl: 'https://a.example.invalid/sub',
          username: 'admin',
        ),
      );
}

class _StatefulFakeBackend {
  _StatefulFakeBackend() {
    final now = DateTime.now().toUtc();
    subs['sub-1'] = Subscription(
      id: 'sub-1',
      name: 'Cloud VPS',
      category: 'Cloud',
      expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
      amount: 50,
      currency: 'CNY',
      isActive: true,
      periodValue: 1,
      periodUnit: 'month',
    );
    payments['sub-1'] = [
      PaymentRecord(
        id: 'pay-0',
        date: now.subtract(const Duration(days: 28)).toIso8601String(),
        amount: 50,
        currency: 'CNY',
        note: 'Initial',
      ),
    ];
  }

  final Map<String, Subscription> subs = {};
  final Map<String, List<PaymentRecord>> payments = {};
  final List<bool> exportCalls = [];
  final List<Map<String, dynamic>> restoreCalls = [];
  int renewCalls = 0;
  int updatePaymentCalls = 0;
  int deletePaymentCalls = 0;

  Map<String, dynamic> configRaw = {
    'ENABLED_NOTIFIERS': ['bark'],
    'TIMEZONE': 'Asia/Shanghai',
    'MCP_ENABLED': true,
    'MCP_API_TOKEN_CONFIGURED': true,
  };

  Subscription hydrate(String id) {
    final s = subs[id]!;
    return Subscription(
      id: s.id,
      name: s.name,
      subscriptionMode: s.subscriptionMode,
      customType: s.customType,
      category: s.category,
      startDate: s.startDate,
      expiryDate: s.expiryDate,
      periodValue: s.periodValue,
      periodUnit: s.periodUnit,
      endOfMonth: s.endOfMonth,
      notes: s.notes,
      amount: s.amount,
      currency: s.currency,
      lastPaymentDate: s.lastPaymentDate,
      paymentHistory: List<PaymentRecord>.from(payments[id] ?? const []),
      isActive: s.isActive,
      autoRenew: s.autoRenew,
      useLunar: s.useLunar,
      reminderRules: s.reminderRules,
      reminderRulesSummary: s.reminderRulesSummary,
      reminderUnit: s.reminderUnit,
      reminderValue: s.reminderValue,
    );
  }

  double get monthlyPaidTotal {
    var sum = 0.0;
    for (final list in payments.values) {
      for (final p in list) {
        sum += p.amount;
      }
    }
    return sum;
  }

  BootstrapData toBootstrap() => BootstrapData(
        version: '3.1.0',
        serverTime: DateTime.now().toUtc().toIso8601String(),
        timezone: 'Asia/Shanghai',
        config: SafeConfig(Map<String, dynamic>.from(configRaw)),
        categories: const ['Cloud'],
        subscriptions: subs.keys.map(hydrate).toList(),
      );

  DashboardStats toDashboard() => DashboardStats(
        monthlyExpense: MonthlyExpense(amount: monthlyPaidTotal),
        yearlyExpense: YearlyExpense(
          amount: monthlyPaidTotal,
          monthlyAverage: monthlyPaidTotal,
        ),
        recurringExpense: const RecurringExpense(
          monthly: 50,
          yearly: 600,
          pricedCount: 1,
        ),
        exchangeRatesMeta: const ExchangeRatesMeta(
          source: 'live',
          provider: 'fixture',
        ),
        activeSubscriptions: ActiveSubscriptionsSummary(
          active: subs.length,
          total: subs.length,
          expiringSoon: subs.length,
        ),
        recentPayments: const [],
        upcomingRenewals: const [],
        expenseByType: const [],
        expenseByCategory: const [],
      );
}

class _LiveBootstrap extends BootstrapController {
  _LiveBootstrap(this.backend);
  final _StatefulFakeBackend backend;

  @override
  BootstrapViewState build() => BootstrapViewState(data: backend.toBootstrap());

  @override
  Future<void> refresh() async {
    state = BootstrapViewState(data: backend.toBootstrap());
  }
}

class _LiveDashboard extends DashboardController {
  _LiveDashboard(this.backend);
  final _StatefulFakeBackend backend;

  @override
  DashboardViewState build() => DashboardViewState(stats: backend.toDashboard());

  @override
  Future<void> refresh() async {
    state = DashboardViewState(stats: backend.toDashboard());
  }
}

class _LiveSubRepo extends SubscriptionRepository {
  _LiveSubRepo(this.backend) : super(_FakeApiClient());
  final _StatefulFakeBackend backend;

  @override
  Future<Subscription> getById(String id) async => backend.hydrate(id);

  @override
  Future<List<ReminderRule>> getReminders(String subId) async => const [];

  @override
  Future<Subscription> renew(
    String id, {
    String? paymentDate,
    double? amount,
    int periodMultiplier = 1,
    String? note,
  }) async {
    backend.renewCalls++;
    final s = backend.subs[id]!;
    final charge = (amount ?? s.amount ?? 0) * periodMultiplier;
    final list = backend.payments.putIfAbsent(id, () => []);
    list.insert(
      0,
      PaymentRecord(
        id: 'pay-${list.length}',
        date: paymentDate ?? DateTime.now().toUtc().toIso8601String(),
        amount: charge,
        currency: s.currency,
        note: note ?? '',
      ),
    );
    backend.subs[id] = Subscription(
      id: s.id,
      name: s.name,
      category: s.category,
      expiryDate: DateTime.now()
          .toUtc()
          .add(Duration(days: 30 * periodMultiplier))
          .toIso8601String(),
      amount: s.amount,
      currency: s.currency,
      isActive: s.isActive,
      periodValue: s.periodValue,
      periodUnit: s.periodUnit,
    );
    return backend.hydrate(id);
  }

  @override
  Future<void> updatePayment(
    String subId,
    String paymentId,
    Map<String, dynamic> patch,
  ) async {
    backend.updatePaymentCalls++;
    final list = backend.payments[subId]!;
    final idx = list.indexWhere((p) => p.id == paymentId);
    if (idx < 0) return;
    final old = list[idx];
    list[idx] = PaymentRecord(
      id: old.id,
      date: patch['date'] as String? ?? old.date,
      amount: (patch['amount'] as num?)?.toDouble() ?? old.amount,
      currency: old.currency,
      note: patch['note'] as String? ?? old.note,
    );
  }

  @override
  Future<void> deletePayment(String subId, String paymentId) async {
    backend.deletePaymentCalls++;
    backend.payments[subId]?.removeWhere((p) => p.id == paymentId);
  }
}

class _LiveConfigRepo extends ConfigRepository {
  _LiveConfigRepo(this.backend) : super(_FakeApiClient());
  final _StatefulFakeBackend backend;

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    backend.configRaw.addAll(payload);
    return const ConfigUpdateResult(success: true);
  }

  @override
  Future<String> exportBackup({bool includeSecrets = false}) async {
    backend.exportCalls.add(includeSecrets);
    return jsonEncode({
      'format': 'substracker-backup',
      'subscriptions': [
        {'id': 's1', 'name': 'A'},
        {'id': 's2', 'name': 'B'},
      ],
      'reminderRules': {
        's1': [
          {'id': 'r1'},
          {'id': 'r2'},
          {'id': 'r3'},
        ],
      },
      'categories': ['Cloud'],
      if (includeSecrets) 'secrets': {'BARK_DEVICE_KEY': 'plaintext-secret'},
    });
  }

  @override
  Future<RestoreResult> importBackup({
    required Map<String, dynamic> backup,
    required String mode,
    bool includeSecrets = false,
  }) async {
    backend.restoreCalls.add({
      'mode': mode,
      'includeSecrets': includeSecrets,
      'backup': backup,
    });
    return const RestoreResult(
      message: '恢复完成',
      subscriptions: 2,
      reminderRules: 3,
      categories: 1,
      configRestored: true,
      secretsApplied: false,
    );
  }
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets(
      'J05 + X06-A UI-driven: drilldown -> renew sheet -> edit payment sheet -> delete payment dialog -> dashboard auto-updates',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final backend = _StatefulFakeBackend();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => _LiveBootstrap(backend)),
        dashboardControllerProvider.overrideWith(() => _LiveDashboard(backend)),
        subscriptionRepositoryProvider.overrideWithValue(_LiveSubRepo(backend)),
        configRepositoryProvider.overrideWithValue(_LiveConfigRepo(backend)),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Start at Dashboard: ¥50.00
    router.go('/dashboard');
    await tester.pumpAndSettle();
    expect(find.text('¥50.00'), findsWidgets);

    // 2. Drill down to /subscriptions?quick=due7
    await tester.tap(find.byKey(const Key('dashboard_due_soon_pill')));
    await tester.pumpAndSettle();
    expect(find.textContaining('临期钻取'), findsOneWidget);
    expect(find.text('Cloud VPS'), findsOneWidget);

    // 3. Open detail -> 1 payment initially
    await tester.tap(find.text('Cloud VPS'));
    await tester.pumpAndSettle();
    expect(find.text('支付历史（1）'), findsOneWidget);

    // 4. Renew via real UI sheet (+¥50)
    await tester.tap(find.widgetWithText(FilledButton, '续订'));
    await tester.pumpAndSettle();
    expect(find.text('续订：Cloud VPS'), findsOneWidget);
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await tester.pumpAndSettle();
    expect(backend.renewCalls, 1);
    expect(find.text('支付历史（2）'), findsOneWidget);

    // Navigate back -> Dashboard tab auto-reflects ¥100.00 (no manual refresh)
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仪表盘'));
    await tester.pumpAndSettle();
    expect(find.text('¥100.00'), findsWidgets);

    // 5. Return to detail -> Cloud VPS is now due in 30d so it left due7 drilldown;
    //    exit drilldown via real UI button, open detail, edit newest payment (¥50 -> ¥80).
    await tester.tap(find.text('订阅'));
    await tester.pumpAndSettle();
    expect(find.textContaining('临期钻取'), findsOneWidget);
    expect(find.text('Cloud VPS'), findsNothing);
    await tester.tap(find.text('恢复原筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloud VPS'));
    await tester.pumpAndSettle();
    final paymentTile = find.widgetWithText(ListTile, '¥50.00').first;
    await tester.scrollUntilVisible(
      paymentTile,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(paymentTile);
    await tester.pumpAndSettle();
    expect(find.text('编辑支付记录'), findsOneWidget);
    final amountField = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextField),
    ).first;
    await tester.enterText(amountField, '80.00');
    await tester.tap(find.widgetWithText(FilledButton, '保存修改'));
    await tester.pumpAndSettle();
    expect(backend.updatePaymentCalls, 1);
    expect(find.text('¥80.00'), findsWidgets);

    // Dashboard tab auto-reflects ¥130.00
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仪表盘'));
    await tester.pumpAndSettle();
    expect(find.text('¥130.00'), findsWidgets);

    // 6. Return to detail -> Delete payment: cancel first (0 deletes), then confirm
    await tester.tap(find.text('订阅'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cloud VPS'));
    await tester.pumpAndSettle();
    final deleteIcon = find.byTooltip('删除此条支付记录').first;
    await tester.scrollUntilVisible(
      deleteIcon,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(deleteIcon);
    await tester.pumpAndSettle();
    expect(find.text('删除支付记录'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(backend.deletePaymentCalls, 0);
    expect(find.text('支付历史（2）'), findsOneWidget);

    await tester.tap(find.byTooltip('删除此条支付记录').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除记录'));
    await tester.pumpAndSettle();
    expect(backend.deletePaymentCalls, 1);
    expect(find.text('支付历史（1）'), findsOneWidget);

    // Dashboard tab auto-returns to ¥50.00
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('仪表盘'));
    await tester.pumpAndSettle();
    expect(find.text('¥50.00'), findsWidgets);
  });

  testWidgets(
      'J10 UI-driven: copy MCP template -> export non-secret backup -> pick & preflight -> cancel X18 (0 writes) -> merge restore UI stats',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final backend = _StatefulFakeBackend();
    final tmpDir = Directory.systemTemp.createTempSync('j10_ui_backup_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));

    String? capturedClipboard;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        capturedClipboard = args?['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    File? exportedFile;
    String? exportedJson;

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => _LiveBootstrap(backend)),
        dashboardControllerProvider.overrideWith(() => _LiveDashboard(backend)),
        subscriptionRepositoryProvider.overrideWithValue(_LiveSubRepo(backend)),
        configRepositoryProvider.overrideWithValue(_LiveConfigRepo(backend)),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
        backupFileSharerProvider.overrideWithValue(({
          required String jsonStr,
          required String fileName,
          required String subject,
        }) async {
          exportedJson = jsonStr;
          exportedFile = File('${tmpDir.path}/$fileName')
            ..writeAsStringSync(jsonStr);
        }),
        backupFilePickerProvider.overrideWithValue(() async {
          if (exportedFile == null) return null;
          return (
            path: exportedFile!.path,
            name: exportedFile!.uri.pathSegments.last,
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. MCP screen: copy placeholder JSON template via real button
    router.go('/settings/mcp');
    await tester.pumpAndSettle();
    final copyBtn = find.byKey(const Key('copy_mcp_template_button'));
    await tester.scrollUntilVisible(
      copyBtn,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(copyBtn);
    await tester.pumpAndSettle();
    expect(capturedClipboard, isNotNull);
    final parsedSnippet = jsonDecode(capturedClipboard!) as Map<String, dynamic>;
    final serverJson =
        (parsedSnippet['mcpServers'] as Map<String, dynamic>)['substracker']
            as Map<String, dynamic>;
    expect(serverJson['url'], 'https://a.example.invalid/sub/mcp');
    expect(
      (serverJson['headers'] as Map<String, dynamic>)['Authorization'],
      'Bearer <YOUR_MCP_TOKEN>',
    );

    // 2. Backup screen: switch defaults OFF, export non-secret backup file
    router.go('/settings/backup');
    await tester.pumpAndSettle();
    final secretSwitch = tester.widget<SwitchListTile>(
      find.byKey(const Key('export_include_secrets_switch')),
    );
    expect(secretSwitch.value, isFalse);
    await tester.tap(find.widgetWithText(FilledButton, '导出文件'));
    await tester.pumpAndSettle();
    expect(backend.exportCalls, [false]);
    expect(exportedJson, isNotNull);
    expect(exportedJson!.contains('plaintext-secret'), isFalse);

    // 3. Pick exported file via UI button -> real preflightBackupFile runs (dart:io I/O)
    final pickBtn = find.byKey(const Key('pick_backup_button'));
    await tester.scrollUntilVisible(
      pickBtn,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(pickBtn);
    for (var i = 0; i < 20; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
      if (find.textContaining('校验通过').evaluate().isNotEmpty) break;
    }
    await tester.pumpAndSettle();
    final preflightBanner = find.textContaining('校验通过');
    expect(preflightBanner, findsOneWidget);
    await tester.ensureVisible(preflightBanner);
    expect(find.textContaining('订阅 2 · 规则 3 · 分类 1'), findsOneWidget);

    // 4. Switch to replace mode -> open real X18 dialog -> cancel (0 writes)
    await tester.tap(find.text('覆盖导入'));
    await tester.pumpAndSettle();
    final restoreBtn = find.byKey(const Key('restore_submit_button'));
    await tester.scrollUntilVisible(
      restoreBtn,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(restoreBtn);
    await tester.pumpAndSettle();
    expect(find.text('确认覆盖恢复'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(backend.restoreCalls, isEmpty);

    // 5. Switch to merge mode -> submit -> verify single write & 5 UI stats
    await tester.tap(find.text('合并导入'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('restore_submit_button')));
    await tester.pumpAndSettle();
    expect(backend.restoreCalls.length, 1);
    expect(backend.restoreCalls.single['mode'], 'merge');
    expect(backend.restoreCalls.single['includeSecrets'], isFalse);

    final resultCard = find.byKey(const Key('restore_result_card'));
    await tester.scrollUntilVisible(
      resultCard,
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(resultCard, findsOneWidget);
    expect(find.textContaining('订阅：2'), findsOneWidget);
    expect(find.textContaining('规则：3'), findsOneWidget);
    expect(find.textContaining('分类：1'), findsOneWidget);
    expect(find.textContaining('配置已恢复：是'), findsOneWidget);
    expect(find.textContaining('密钥已应用：否'), findsOneWidget);
  });
}
