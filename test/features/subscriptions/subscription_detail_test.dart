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
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_body.dart';

class _EmptyTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _FakeSubRepo extends SubscriptionRepository {
  _FakeSubRepo(this.onGetById)
      : super(
          ApiClient(
            serverId: 's',
            baseUrl: 'https://example.invalid',
            tokenStore: _EmptyTokenStore(),
          ),
        );

  final Future<Subscription> Function(String id) onGetById;

  @override
  Future<Subscription> getById(String id) => onGetById(id);

  @override
  Future<List<ReminderRule>> getReminders(String subId) async => const [];
}

class _FakeBootstrap extends BootstrapController {
  @override
  BootstrapViewState build() => BootstrapViewState(
        data: BootstrapData(
          version: '3.0.0',
          serverTime: '2026-12-27T00:00:00Z',
          timezone: 'UTC',
          config: const SafeConfig({}),
          categories: const [],
          subscriptions: const [],
        ),
      );
  @override
  Future<void> refresh() async {}
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('late detail response for A never overwrites currently selected B',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pendingA = Completer<Subscription>();
    final repo = _FakeSubRepo((id) async {
      if (id == 'A') return pendingA.future;
      return const Subscription(
        id: 'B',
        name: 'Service B',
        expiryDate: '2027-01-10T00:00:00Z',
        amount: 99,
        currency: 'CNY',
      );
    });

    Widget buildBody(String id) => ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            subscriptionRepositoryProvider.overrideWithValue(repo),
            bootstrapControllerProvider.overrideWith(() => _FakeBootstrap()),
          ],
          child: MaterialApp(
            theme: AppTheme.build(
              preset: AppThemePreset.vercelBlack,
              brightness: Brightness.dark,
            ),
            home: Scaffold(
              body: SubscriptionDetailBody(subscriptionId: id, embedded: true),
            ),
          ),
        );

    await tester.pumpWidget(buildBody('A'));
    await tester.pump();
    await tester.pumpWidget(buildBody('B'));
    await tester.pumpAndSettle();
    expect(find.text('Service B'), findsOneWidget);

    pendingA.complete(
      const Subscription(
        id: 'A',
        name: 'Service A',
        expiryDate: '2027-01-05T00:00:00Z',
        amount: 10,
        currency: 'USD',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Service B'), findsOneWidget);
    expect(find.text('Service A'), findsNothing);
  });

  testWidgets('404 renders friendly unavailable state with back button',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var backClicked = false;
    final repo = _FakeSubRepo((id) async {
      throw const ApiException(message: 'not found', statusCode: 404);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          subscriptionRepositoryProvider.overrideWithValue(repo),
          bootstrapControllerProvider.overrideWith(() => _FakeBootstrap()),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: SubscriptionDetailBody(
              subscriptionId: 'missing',
              onNotFoundBack: () => backClicked = true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('此订阅已移除或不可用'), findsOneWidget);
    await tester.tap(find.text('返回列表'));
    await tester.pump();
    expect(backClicked, isTrue);
  });
}
