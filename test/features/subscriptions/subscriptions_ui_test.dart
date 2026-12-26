import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/payment_record.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_screen.dart';
import 'package:substracker_app/features/subscriptions/subscriptions_screen.dart';

class _FakeBootstrapController extends BootstrapController {
  _FakeBootstrapController(this._data);
  final BootstrapData _data;

  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);

  @override
  Future<void> refresh() async {}
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('SubscriptionsScreen filters by search, urgency, category and opens detail',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();

    final fakeData = BootstrapData(
      version: '3.0.0',
      serverTime: now.toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
      categories: const ['云服务', '流媒体', '保号卡'],
      subscriptions: [
        Subscription(
          id: 's1',
          name: 'iCloud+',
          category: '云服务',
          amount: 21,
          currency: 'CNY',
          expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
          isActive: true,
          paymentHistory: [
            PaymentRecord(
              id: 'p1',
              date: now.subtract(const Duration(days: 27)).toIso8601String(),
              amount: 21,
              currency: 'CNY',
              note: '上月扣费',
            ),
          ],
        ),
        Subscription(
          id: 's2',
          name: 'Netflix',
          category: '流媒体',
          amount: 15.99,
          currency: 'USD',
          expiryDate: now.add(const Duration(days: 25)).toIso8601String(),
          isActive: true,
        ),
        Subscription(
          id: 's3',
          name: 'Talkatone',
          category: '保号卡',
          subscriptionMode: 'reset',
          amount: 0,
          currency: 'USD',
          expiryDate: now.subtract(const Duration(days: 2)).toIso8601String(),
          isActive: true,
        ),
        Subscription(
          id: 's4',
          name: '旧会员',
          category: '流媒体',
          amount: 10,
          currency: 'CNY',
          expiryDate: now.subtract(const Duration(days: 40)).toIso8601String(),
          isActive: false,
        ),
      ],
    );

    final router = GoRouter(
      initialLocation: '/subscriptions',
      routes: [
        GoRoute(
          path: '/subscriptions',
          builder: (_, _) => const SubscriptionsScreen(),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, state) => SubscriptionDetailScreen(
                subscriptionId: state.pathParameters['id']!,
              ),
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bootstrapControllerProvider
              .overrideWith(() => _FakeBootstrapController(fakeData)),
        ],
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('iCloud+'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Talkatone'), findsOneWidget);
    expect(find.text('旧会员'), findsNothing);

    // 切到已逾期
    await tester.tap(find.text('已逾期 1'));
    await tester.pumpAndSettle();
    expect(find.text('Talkatone'), findsOneWidget);
    expect(find.text('iCloud+'), findsNothing);

    // 切回活跃并搜索
    await tester.tap(find.text('活跃 3'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      'iCloud',
    );
    await tester.pumpAndSettle();
    expect(find.text('iCloud+'), findsOneWidget);
    expect(find.text('Netflix'), findsNothing);

    // 点击卡片进入详情页
    await tester.tap(find.text('iCloud+'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('上月扣费'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('支付历史（1）'), findsOneWidget);
    expect(find.textContaining('上月扣费'), findsOneWidget);
  });
}
