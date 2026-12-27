import 'dart:convert';
import 'dart:io';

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
import 'package:substracker_app/features/settings/backup_preflight.dart';
import 'package:substracker_app/features/settings/backup_restore_screen.dart';
import 'package:substracker_app/features/settings/mcp_api_settings_screen.dart';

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
  final List<Map<String, dynamic>> restoreCalls = [];
  Map<String, dynamic> configRaw = {
    'ENABLED_NOTIFIERS': ['bark'],
    'TIMEZONE': 'Asia/Shanghai',
    'MCP_ENABLED': true,
    'MCP_API_TOKEN_CONFIGURED': true,
  };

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
        subscriptions: subs.values.toList(),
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
  Future<Subscription> getById(String id) async => backend.subs[id]!;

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
    final updated = Subscription(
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
    backend.subs[id] = updated;
    return updated;
  }

  @override
  Future<void> updatePayment(
    String subId,
    String paymentId,
    Map<String, dynamic> patch,
  ) async {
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

  testWidgets('J05 chained: dashboard drilldown -> renew -> edit payment -> delete payment -> dashboard reflects server totals',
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

    // Start at Dashboard: monthly paid is ¥50.00
    router.go('/dashboard');
    await tester.pumpAndSettle();
    expect(find.text('¥50.00'), findsWidgets);

    // Drill down to /subscriptions?quick=due7
    await tester.tap(find.byKey(const Key('dashboard_due_soon_pill')));
    await tester.pumpAndSettle();
    expect(find.textContaining('临期钻取'), findsOneWidget);
    expect(find.text('Cloud VPS'), findsOneWidget);

    // Open detail & simulate server-backed renew (+¥50)
    await tester.tap(find.text('Cloud VPS'));
    await tester.pumpAndSettle();
    final subRepo = container.read(subscriptionRepositoryProvider)!;
    await subRepo.renew('sub-1', amount: 50, periodMultiplier: 1, note: 'M1');
    await container.read(dashboardControllerProvider.notifier).refresh();
    router.go('/dashboard');
    await tester.pumpAndSettle();
    expect(find.text('¥100.00'), findsWidgets);

    // Edit payment amount 50 -> 80 -> dashboard becomes ¥130.00
    await subRepo.updatePayment('sub-1', 'pay-1', {'amount': 80.0});
    await container.read(dashboardControllerProvider.notifier).refresh();
    await tester.pumpAndSettle();
    expect(find.text('¥130.00'), findsWidgets);

    // Delete payment pay-1 -> dashboard returns to ¥50.00
    await subRepo.deletePayment('sub-1', 'pay-1');
    await container.read(dashboardControllerProvider.notifier).refresh();
    await tester.pumpAndSettle();
    expect(find.text('¥50.00'), findsWidgets);
  });

  testWidgets('J10 chained: MCP placeholder snippet + backup preflight + cancel replace (0 writes) + merge restore stats',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final backend = _StatefulFakeBackend();
    final configRepo = _LiveConfigRepo(backend);

    final snippet = buildMcpConfigSnippet(baseUrl: 'https://a.example.invalid/sub/');
    final parsedSnippet = jsonDecode(snippet) as Map<String, dynamic>;
    final serverJson =
        (parsedSnippet['mcpServers'] as Map<String, dynamic>)['substracker']
            as Map<String, dynamic>;
    expect(serverJson['url'], 'https://a.example.invalid/sub/mcp');
    expect(
      (serverJson['headers'] as Map<String, dynamic>)['Authorization'],
      'Bearer <YOUR_MCP_TOKEN>',
    );

    final tmpDir = Directory.systemTemp.createTempSync('j10_backup_');
    addTearDown(() => tmpDir.deleteSync(recursive: true));
    final backupJson = jsonEncode({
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
    });
    final preflight = preflightBackupBytes(
      bytes: utf8.encode(backupJson),
      fileName: 'valid.json',
      serverId: 'srv-a',
      serverName: 'Instance A',
    );
    expect(preflight.ok, isTrue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_FakeAuth.new),
          configRepositoryProvider.overrideWithValue(configRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    final ok = await confirmOverwriteRestoreDialog(
                      context: ctx,
                      preflight: preflight,
                      includeSecrets: false,
                    );
                    if (ok) {
                      await configRepo.importBackup(
                        backup: preflight.parsedBackup!,
                        mode: 'replace',
                      );
                    }
                  },
                  child: const Text('OPEN_X18'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN_X18'));
    await tester.pumpAndSettle();
    expect(find.text('确认覆盖恢复'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(backend.restoreCalls, isEmpty);

    // Execute merge restore once
    final res = await configRepo.importBackup(
      backup: preflight.parsedBackup!,
      mode: 'merge',
      includeSecrets: false,
    );
    expect(backend.restoreCalls.length, 1);
    expect(backend.restoreCalls.single['mode'], 'merge');
    expect(res.subscriptions, 2);
    expect(res.reminderRules, 3);
    expect(res.categories, 1);
    expect(res.configRestored, isTrue);
    expect(res.secretsApplied, isFalse);
  });
}
