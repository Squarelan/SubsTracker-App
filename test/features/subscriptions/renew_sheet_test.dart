import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/subscriptions/widgets/renew_sheet.dart';

class _EmptyTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _FakeRenewRepo extends SubscriptionRepository {
  _FakeRenewRepo()
      : super(
          ApiClient(
            serverId: 's',
            baseUrl: 'https://example.invalid',
            tokenStore: _EmptyTokenStore(),
          ),
        );

  int renewCalls = 0;
  int? lastMultiplier;
  double? lastAmount;
  String? lastNote;
  Completer<Subscription>? gate;

  @override
  Future<Subscription> renew(
    String id, {
    String? paymentDate,
    double? amount,
    int periodMultiplier = 1,
    String? note,
  }) async {
    renewCalls++;
    lastMultiplier = periodMultiplier;
    lastAmount = amount;
    lastNote = note;
    if (gate != null) return gate!.future;
    return Subscription(
      id: id,
      name: 'Cloud',
      expiryDate: '2027-04-01T00:00:00Z',
      amount: amount,
      currency: 'CNY',
    );
  }
}

class _NoopBootstrap extends BootstrapController {
  @override
  BootstrapViewState build() => const BootstrapViewState();
  @override
  Future<void> refresh() async {}
}

class _NoopDashboard extends DashboardController {
  @override
  DashboardViewState build() => const DashboardViewState();
  @override
  Future<void> refresh() async {}
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('renew sheet sends 3x multiplier once and blocks double tap',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeRenewRepo()..gate = Completer<Subscription>();
    const sub = Subscription(
      id: 'sub-1',
      name: 'Cloud',
      expiryDate: '2027-01-01T00:00:00Z',
      amount: 30,
      currency: 'CNY',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          subscriptionRepositoryProvider.overrideWithValue(repo),
          bootstrapControllerProvider.overrideWith(() => _NoopBootstrap()),
          dashboardControllerProvider.overrideWith(() => _NoopDashboard()),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showRenewSheet(context, ref, sub, 'UTC'),
                  child: const Text('OPEN_RENEW'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OPEN_RENEW'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('3×'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await tester.tap(find.byKey(const Key('renew_confirm_button')));
    await tester.pump();

    expect(repo.renewCalls, 1);
    expect(repo.lastMultiplier, 3);
    expect(repo.lastAmount, 30.0);

    repo.gate!.complete(
      const Subscription(
        id: 'sub-1',
        name: 'Cloud',
        expiryDate: '2027-04-01T00:00:00Z',
        amount: 30,
        currency: 'CNY',
      ),
    );
    await tester.pumpAndSettle();
  });
}
