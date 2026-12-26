import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/payment_record.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/subscriptions/subscription_draft.dart';
import 'package:substracker_app/features/subscriptions/subscription_edit_loader.dart';

class _EmptyTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _SpySubRepo extends SubscriptionRepository {
  _SpySubRepo()
      : super(
          ApiClient(
            serverId: 's',
            baseUrl: 'https://example.invalid',
            tokenStore: _EmptyTokenStore(),
          ),
        );

  int createCalls = 0;
  int updateCalls = 0;
  String? updatedId;
  Map<String, dynamic>? lastPayload;

  @override
  Future<Subscription> getById(String id) async {
    return Subscription(
      id: id,
      name: 'Loaded Sub',
      expiryDate: '2027-02-01T00:00:00Z',
      amount: 19.9,
      currency: 'CNY',
    );
  }

  @override
  Future<Subscription> create(Map<String, dynamic> payload) async {
    createCalls++;
    lastPayload = payload;
    return Subscription(
      id: 'new-1',
      name: payload['name'] as String,
      expiryDate: payload['expiryDate'] as String,
    );
  }

  @override
  Future<Subscription> update(String id, Map<String, dynamic> payload) async {
    updateCalls++;
    updatedId = id;
    lastPayload = payload;
    return Subscription(
      id: id,
      name: payload['name'] as String,
      expiryDate: payload['expiryDate'] as String,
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

  test('clone draft strips id/history/ack, keeps disabled rules, disables endOfMonth for lunar',
      () {
    const src = Subscription(
      id: 'orig-1',
      name: 'Cloud',
      expiryDate: '2027-01-15T00:00:00Z',
      useLunar: true,
      endOfMonth: true,
      paymentHistory: [
        PaymentRecord(
          id: 'p1',
          date: '2026-12-15',
          amount: 10,
          currency: 'CNY',
        ),
      ],
      reminderRules: [
        ReminderRule(
          id: 'r-orig',
          type: 'after_expiry',
          value: 1,
          unit: 'days',
          isEnabled: false,
          acknowledgedAt: '2026-12-20T00:00:00Z',
        ),
      ],
    );

    final draft = SubscriptionDraft.initial(
      cloneFrom: src,
      timezone: 'UTC',
      defaultRules: const [],
    );
    expect(draft.mode, SubscriptionFormMode.clone);
    expect(draft.editingId, isNull);
    expect(draft.name, 'Cloud 副本');
    expect(draft.endOfMonth, isFalse);
    expect(draft.rules.single.id, isNot('r-orig'));
    expect(draft.rules.single.isEnabled, isFalse);
    expect(draft.rules.single.acknowledgedAt, isNull);

    final payload = draft.toPayload();
    expect(payload.containsKey('id'), isFalse);
    expect(payload.containsKey('paymentHistory'), isFalse);
    expect(payload['endOfMonth'], isFalse);
  });

  test('draft validation catches invalid name, amount expr, and period bounds', () {
    final draft = SubscriptionDraft(
      mode: SubscriptionFormMode.create,
      name: '  ',
      customType: '',
      category: '',
      amountText: '10/0',
      currency: 'CNY',
      subscriptionMode: 'cycle',
      periodValueText: '1001',
      periodUnit: 'month',
      useLunar: false,
      endOfMonth: false,
      autoRenew: true,
      isActive: true,
      expiryDate: DateTime.utc(2027, 1, 1),
      notes: '',
      rules: const [],
    );
    final errors = draft.validate();
    expect(errors.containsKey('name'), isTrue);
    expect(errors.containsKey('amount'), isTrue);
    expect(errors.containsKey('period'), isTrue);
  });

  testWidgets('SubscriptionEditLoader without extra loads by ID and submits PUT (zero POST)',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _SpySubRepo();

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
          home: const SubscriptionEditLoader(subscriptionId: 'sub-edit-42'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('编辑订阅'), findsOneWidget);
    expect(find.text('Loaded Sub'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sub_form_save_button')));
    await tester.pumpAndSettle();

    expect(repo.updateCalls, 1);
    expect(repo.updatedId, 'sub-edit-42');
    expect(repo.createCalls, 0);
  });
}
