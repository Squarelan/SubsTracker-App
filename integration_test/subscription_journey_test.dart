import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/dashboard/dashboard_screen.dart';
import 'package:substracker_app/features/settings/settings_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_workspace.dart';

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

class _FixedScope extends SessionScopeController {
  _FixedScope(this._stamp);
  final SessionStamp? _stamp;

  @override
  SessionStamp? build() => _stamp;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('journey: workspace, dashboard metrics, and settings render cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final soon =
        DateTime.now().toUtc().add(const Duration(days: 3)).toIso8601String();

    const profileA = ServerProfile(
      id: 'srv-a',
      name: 'Instance A',
      baseUrl: 'https://a.example.invalid',
      username: 'admin',
    );
    final bootstrap = BootstrapData(
      version: '3.0.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({
        'ENABLED_NOTIFIERS': ['bark'],
        'TIMEZONE': 'Asia/Shanghai',
      }),
      categories: const ['Cloud'],
      subscriptions: [
        Subscription(
          id: 'sub-a1',
          name: 'Cloud VPS',
          category: 'Cloud',
          expiryDate: soon,
          amount: 45,
          currency: 'CNY',
          isActive: true,
        ),
      ],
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

    Widget wrap(Widget home) => ProviderScope(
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
            bootstrapControllerProvider
                .overrideWith(() => _MockBootstrap(bootstrap)),
            dashboardControllerProvider
                .overrideWith(() => _MockDashboard(stats)),
            activeSessionStampProvider.overrideWith(
              () => _FixedScope(const SessionStamp(serverId: 'srv-a', epoch: 1)),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.build(
              preset: AppThemePreset.vercelBlack,
              brightness: Brightness.light,
            ),
            home: home,
          ),
        );

    await tester.pumpWidget(wrap(const SubscriptionWorkspace()));
    await tester.pumpAndSettle();
    expect(find.text('Cloud VPS'), findsOneWidget);

    await tester.pumpWidget(wrap(const DashboardScreen()));
    await tester.pumpAndSettle();
    expect(find.text('¥210.50'), findsOneWidget);
    expect(find.text('¥188.20'), findsOneWidget);

    await tester.pumpWidget(wrap(const SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('账号与服务器'), findsOneWidget);
  });
}
