import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/models/subscription_history.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/dashboard/widgets/activity_timeline.dart';
import 'package:substracker_app/features/subscriptions/subscription_draft.dart';
import 'package:substracker_app/features/subscriptions/subscription_history_screen.dart';
import 'package:substracker_app/features/subscriptions/subscription_list_model.dart';
import 'package:substracker_app/features/subscriptions/widgets/renew_sheet.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_row.dart';

class _MemTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _FakeHistoryRepo extends SubscriptionRepository {
  _FakeHistoryRepo()
      : super(
          ApiClient(
            serverId: 'srv-test',
            baseUrl: 'http://127.0.0.1:9',
            tokenStore: _MemTokenStore(),
          ),
        );

  final List<String> restoredIds = [];
  List<SubscriptionHistoryItem> items = [
    SubscriptionHistoryItem.fromJson(const {
      'id': 'once-arch-1',
      'name': '过期归档券',
      'subscriptionMode': 'once',
      'expiryAction': 'archive',
      'lifecycleState': 'archived',
      'expiryDay': '2027-01-10',
      'amount': 12,
      'currency': 'CNY',
      'revision': 2,
      'canRestore': true,
    }),
  ];

  @override
  Future<SubscriptionHistoryPage> listHistory({
    String state = 'trashed',
    String? cursor,
    String? query,
    int limit = 50,
  }) async {
    return SubscriptionHistoryPage(state: state, items: items);
  }

  @override
  Future<Subscription> restore(
    String id, {
    required int expectedRevision,
    String? mutationId,
  }) async {
    restoredIds.add('$id@$expectedRevision');
    items = items.where((e) => e.id != id).toList();
    return Subscription.fromJson({
      'id': id,
      'name': '过期归档券',
      'subscriptionMode': 'once',
      'expiryAction': 'keep',
      'lifecycleState': 'normal',
      'expiryDate': '2027-01-10',
      'revision': expectedRevision + 1,
    });
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('SubscriptionDraft builds clean payloads for once & lifetime modes', () {
    final onceDraft = SubscriptionDraft.initial(
      timezone: 'Asia/Shanghai',
      defaultRules: const [],
      nowUtc: DateTime.utc(2027, 1, 10, 4),
    );
    final onceUpdated = SubscriptionDraft(
      mode: SubscriptionFormMode.create,
      name: '流量券',
      customType: '流量',
      category: '',
      amountText: '12',
      currency: 'CNY',
      subscriptionMode: 'once',
      expiryAction: 'delete',
      retentionDays: 7,
      deleteConfirmed: true,
      periodValueText: '1',
      periodUnit: 'month',
      useLunar: false,
      endOfMonth: false,
      autoRenew: false,
      isActive: true,
      expiryDate: DateTime.utc(2027, 1, 15),
      notes: '',
      rules: onceDraft.rules,
    );
    expect(onceUpdated.validate(), isEmpty);
    final oncePayload = onceUpdated.toPayload();
    expect(oncePayload['subscriptionMode'], 'once');
    expect(oncePayload['expiryAction'], 'delete');
    expect(oncePayload['retentionDays'], 7);
    expect(oncePayload['deleteConfirmed'], isTrue);
    expect(oncePayload['periodValue'], isNull);
    expect(oncePayload['autoRenew'], isFalse);

    final lifetimeDraft = SubscriptionDraft(
      mode: SubscriptionFormMode.create,
      name: '永久工具',
      customType: '软件',
      category: '',
      amountText: '299',
      currency: 'CNY',
      subscriptionMode: 'lifetime',
      periodValueText: '',
      periodUnit: 'month',
      useLunar: false,
      endOfMonth: false,
      autoRenew: false,
      isActive: true,
      expiryDate: null,
      notes: '',
      rules: const [],
    );
    expect(lifetimeDraft.validate(), isEmpty);
    final lifePayload = lifetimeDraft.toPayload();
    expect(lifePayload['subscriptionMode'], 'lifetime');
    expect(lifePayload['expiryDate'], isNull);
    expect(lifePayload['periodValue'], isNull);
    expect(lifePayload['reminderRules'], isEmpty);
  });

  testWidgets('SubscriptionRow displays 永久有效 and dashboard marks purged payment read-only', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final lifetimeSub = Subscription.fromJson({
      'id': 'life-1',
      'name': 'Raycast Pro Lifetime',
      'subscriptionMode': 'lifetime',
      'startDate': '2027-01-01',
      'expiryDate': null,
      'amount': 299,
      'currency': 'CNY',
      'isActive': true,
    });
    var tapped = false;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(preset: AppThemePreset.vercelBlack, brightness: Brightness.light),
          home: Scaffold(
            body: Column(
              children: [
                SubscriptionRow(
                  item: SubscriptionListItem(subscription: lifetimeSub, daysLeft: null),
                  timezone: 'Asia/Shanghai',
                  showLunar: false,
                  onTap: () {},
                  onMoreActions: () {},
                ),
                ActivityTimelineList(
                  items: const [
                    {
                      'id': 'pay-1',
                      'name': '已清理流量券',
                      'amount': 12,
                      'currency': 'CNY',
                      'paymentDate': '2027-01-10',
                      'subscriptionPurged': true,
                    },
                  ],
                  emptyText: '空',
                  timezone: 'Asia/Shanghai',
                  isUpcoming: false,
                  onOpenItem: (_) => tapped = true,
                  subscriptions: const [],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('永久有效'), findsOneWidget);
    expect(find.textContaining('原订阅已清理'), findsOneWidget);
    await tester.tap(find.byKey(const Key('dashboard_payment_row_0')));
    await tester.pump();
    expect(tapped, isFalse);
  });

  testWidgets('showRenewSheet refuses non-recurring subscriptions', (tester) async {
    final onceSub = Subscription.fromJson({
      'id': 'once-1',
      'name': '单次券',
      'subscriptionMode': 'once',
      'expiryAction': 'keep',
      'expiryDate': '2027-01-20',
      'isActive': true,
    });
    Subscription? result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.build(preset: AppThemePreset.vercelBlack, brightness: Brightness.light),
          home: Scaffold(
            body: Consumer(
              builder: (ctx, ref, _) => ElevatedButton(
                onPressed: () async {
                  result = await showRenewSheet(ctx, ref, onceSub, 'Asia/Shanghai');
                },
                child: const Text('触发续订'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('触发续订'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('该订阅模式不支持续订'), findsOneWidget);
  });

  testWidgets('SubscriptionHistoryScreen lists archived items and restores with exact confirmation', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final repo = _FakeHistoryRepo();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          subscriptionRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.build(preset: AppThemePreset.vercelBlack, brightness: Brightness.light),
          home: const SubscriptionHistoryScreen(initialState: 'archived'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('过期归档券'), findsOneWidget);
    await tester.tap(find.byKey(const Key('history_restore_once-arch-1')));
    await tester.pumpAndSettle();
    expect(find.text('恢复后将保留已过期记录，不会再次自动删除'), findsOneWidget);
    await tester.tap(find.byKey(const Key('history_confirm_restore_button')));
    await tester.pumpAndSettle();

    expect(repo.restoredIds, ['once-arch-1@2']);
  });
}
