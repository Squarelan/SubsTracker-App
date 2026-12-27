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
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _MockAuth extends AuthController {
  _MockAuth(this._initial);
  final AuthState _initial;

  @override
  AuthState build() => _initial;
}

class _MockBootstrap extends BootstrapController {
  _MockBootstrap(this._data);
  final BootstrapData _data;

  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);

  @override
  Future<void> refresh() async {}
}

class _MockDashboard extends DashboardController {
  _MockDashboard(this._stats);
  final DashboardStats _stats;

  @override
  DashboardViewState build() => DashboardViewState(stats: _stats);

  @override
  Future<void> refresh() async {}
}

class _MockSubRepo extends SubscriptionRepository {
  _MockSubRepo(this._sub) : super(_FakeApiClient());
  final Subscription _sub;

  @override
  Future<Subscription> getById(String id) async => _sub;

  @override
  Future<List<ReminderRule>> getReminders(String subId) async => const [];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('chained journey across single live GoRouter tree',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final soon =
        DateTime.now().toUtc().add(const Duration(days: 3)).toIso8601String();

    const profileA = ServerProfile(
      id: 'srv-a',
      name: 'Instance A',
      baseUrl: 'https://a.example.invalid',
      username: 'admin',
    );
    final sub = Subscription(
      id: 'sub-a1',
      name: 'Cloud VPS',
      category: 'Cloud',
      expiryDate: soon,
      amount: 45,
      currency: 'CNY',
      isActive: true,
    );
    final bootstrap = BootstrapData(
      version: '3.1.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({
        'ENABLED_NOTIFIERS': ['bark'],
        'TIMEZONE': 'Asia/Shanghai',
      }),
      categories: const ['Cloud'],
      subscriptions: [sub],
    );
    const stats = DashboardStats(
      monthlyExpense: MonthlyExpense(amount: 210.50),
      yearlyExpense: YearlyExpense(amount: 2526.00, monthlyAverage: 210.50),
      recurringExpense:
          RecurringExpense(monthly: 188.20, yearly: 2258.40, pricedCount: 1),
      exchangeRatesMeta: ExchangeRatesMeta(source: 'live', provider: 'fixture'),
      activeSubscriptions:
          ActiveSubscriptionsSummary(active: 1, total: 1, expiringSoon: 1),
      recentPayments: [],
      upcomingRenewals: [],
      expenseByType: [ExpenseSlice(label: 'Cloud', amount: 45, percentage: 100)],
      expenseByCategory: [
        ExpenseSlice(label: 'Cloud', amount: 45, percentage: 100),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(
          () => _MockAuth(
            const AuthState(
              status: AuthStatus.authenticated,
              profiles: [profileA],
              activeProfile: profileA,
            ),
          ),
        ),
        bootstrapControllerProvider.overrideWith(() => _MockBootstrap(bootstrap)),
        dashboardControllerProvider.overrideWith(() => _MockDashboard(stats)),
        subscriptionRepositoryProvider.overrideWithValue(_MockSubRepo(sub)),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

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
    expect(find.text('Cloud VPS'), findsOneWidget);

    router.go('/dashboard');
    await tester.pumpAndSettle();
    expect(find.text('¥210.50'), findsOneWidget);
    expect(find.text('¥188.20'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dashboard_due_soon_pill')));
    await tester.pumpAndSettle();
    expect(find.textContaining('临期钻取'), findsOneWidget);

    router.go('/settings');
    await tester.pumpAndSettle();
    expect(find.text('账号与服务器'), findsOneWidget);
  });
}
