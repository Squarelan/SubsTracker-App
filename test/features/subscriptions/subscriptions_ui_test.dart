import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/payment_record.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';
import 'package:substracker_app/features/subscriptions/subscription_detail_screen.dart';
import 'package:substracker_app/features/subscriptions/subscriptions_screen.dart';

class _FakeBootstrapController extends BootstrapController {
  _FakeBootstrapController(this._data, {this.lastSyncedAt});
  final BootstrapData _data;
  final DateTime? lastSyncedAt;

  @override
  BootstrapViewState build() =>
      BootstrapViewState(data: _data, lastSyncedAt: lastSyncedAt);

  @override
  Future<void> refresh() async {}
}

class _FakeAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-demo',
            name: '自建示例',
            baseUrl: 'https://demo.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-demo',
          name: '自建示例',
          baseUrl: 'https://demo.example.invalid',
          username: 'admin',
        ),
      );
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

    // 切回活跃并进入搜索模式
    await tester.tap(find.text('活跃 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('subscriptions_search_field')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('subscriptions_search_field')),
      'iCloud',
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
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

  testWidgets(
      'sync status shows 未同步 without 同步于 prefix when unsynced, and 同步于 HH:MM when synced',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();
    final data = BootstrapData(
      version: '3.1.0',
      serverTime: now.toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
      categories: const [],
      subscriptions: const [],
    );

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_FakeAuthController.new),
          bootstrapControllerProvider
              .overrideWith(() => _FakeBootstrapController(data)),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const SubscriptionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('自建示例 · 未同步'), findsOneWidget);
    expect(find.textContaining('同步于 未同步'), findsNothing);

    final syncedAt = DateTime(2026, 12, 27, 9, 5);
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_FakeAuthController.new),
          bootstrapControllerProvider.overrideWith(
            () => _FakeBootstrapController(data, lastSyncedAt: syncedAt),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const SubscriptionsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('自建示例 · 同步于 09:05'), findsOneWidget);
  });

  testWidgets(
      'short landscape 844x390 scrolls to bottom so last card and more-actions menu clear bottom bar and open sheet',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().toUtc();
    final data = BootstrapData(
      version: '3.1.0',
      serverTime: now.toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
      categories: const ['服务器'],
      subscriptions: [
        for (var i = 1; i <= 4; i++)
          Subscription(
            id: 'sub-$i',
            name: 'Sub Card $i',
            category: '服务器',
            amount: 10.0 * i,
            currency: 'CNY',
            expiryDate: now.add(Duration(days: i + 1)).toIso8601String(),
            isActive: true,
          ),
      ],
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuthController.new),
        bootstrapControllerProvider
            .overrideWith(() => _FakeBootstrapController(data)),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-demo');

    tester.view.physicalSize = const Size(844, 390);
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

    final scrollableState = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    scrollableState.position.jumpTo(scrollableState.position.maxScrollExtent);
    await tester.pumpAndSettle();

    final lastCard = find.text('Sub Card 4');
    final barFinder = find.byType(FloatingLiquidBottomBar);
    expect(lastCard, findsOneWidget);
    expect(barFinder, findsOneWidget);

    final lastCardRect = tester.getRect(lastCard);
    final barRect = tester.getRect(barFinder);
    expect(
      lastCardRect.bottom,
      lessThan(barRect.top),
      reason: 'Last card bottom (${lastCardRect.bottom}) should sit above bottom bar top (${barRect.top})',
    );

    final moreButton = find.byTooltip('Sub Card 4 更多操作');
    await tester.tap(moreButton);
    await tester.pumpAndSettle();
    expect(find.text('续订'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('克隆订阅'), findsOneWidget);
    expect(find.text('删除订阅'), findsOneWidget);
  });
}
