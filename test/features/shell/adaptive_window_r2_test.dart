import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/responsive_layout.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/subscription_list_model.dart';
import 'package:substracker_app/features/subscriptions/unknown_write_tracker.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_row.dart';

class _FixedBootstrap extends BootstrapController {
  _FixedBootstrap(this._data);
  final BootstrapData _data;
  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);
  @override
  Future<void> refresh() async {}
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  test('P01: exact responsive breakpoints around 720x600 and 880dp detail pane', () {
    // 1dp below/at rail width threshold
    expect(useRailFor(const Size(719, 600)), isFalse);
    expect(useRailFor(const Size(720, 600)), isTrue);
    // Compact landscape (height < 600) must stay on dock
    expect(useRailFor(const Size(780, 390)), isFalse);
    expect(useRailFor(const Size(720, 599)), isFalse);
    // 1dp below/at detail pane threshold
    expect(useDetailPaneFor(879), isFalse);
    expect(useDetailPaneFor(880), isTrue);
    // Rail auto-collapse to keep dual-pane viable
    expect(railWidthFor(window: const Size(840, 800)), 80);
    expect(railWidthFor(window: const Size(1280, 800)), 196);
    expect(
      railWidthFor(window: const Size(1000, 800), preferDetailPane: true),
      80,
    );
  });

  test('P02: multi-window single-flight and server switch invalidation', () {
    final tracker = UnknownWriteTracker();
    const stampA = SessionStamp(serverId: 'srv-a', epoch: 1);
    const stampB = SessionStamp(serverId: 'srv-b', epoch: 2);

    // Window 1 acquires single-flight; Window 2 is blocked
    expect(tracker.beginInFlight(stampA, 'edit:s1'), isTrue);
    expect(tracker.beginInFlight(stampA, 'edit:s1'), isFalse);

    tracker.recordUnknown(
      stampA,
      'edit:s1',
      UnknownWriteRecord(
        kind: UnknownWriteKind.edit,
        subscriptionId: 's1',
        draftFingerprint: 'fp-1',
        recordedAt: DateTime.utc(2026, 12, 31),
        message: 'pending',
      ),
    );

    // Switching server clears A's tracker without leaking to B
    tracker.clearForServer('srv-a');
    expect(tracker.getRecord(stampA, 'edit:s1'), isNull);
    expect(tracker.beginInFlight(stampB, 'edit:s1'), isTrue);
    tracker.endInFlight(stampB, 'edit:s1');
  });

  test('P03: SubscriptionListSnapshot projects 100, 1000, and 5000 items deterministically', () {
    final now = DateTime.utc(2026, 12, 31, 12, 0);
    for (final count in [100, 1000, 5000]) {
      final subs = List<Subscription>.generate(
        count,
        (i) => Subscription(
          id: 'sub-$i',
          name: i % 5 == 0 ? 'GitHub Pro $i' : 'Cloud Service $i',
          category: i % 3 == 0 ? '开发' : '云服务',
          amount: (i % 100) + 1.0,
          currency: 'CNY',
          expiryDate: now.add(Duration(days: (i % 40) - 5)).toIso8601String(),
          isActive: i % 10 != 0,
        ),
      );

      final sw = Stopwatch()..start();
      final snap = SubscriptionListSnapshot.build(
        subscriptions: subs,
        serverCategories: const ['开发', '云服务'],
        timezone: 'Asia/Shanghai',
        nowUtc: now,
      );
      final filtered = snap.filterAndSort(
        filter: const SubscriptionFilterState(
          tab: SubscriptionQuickTab.allActive,
          sortOrder: SubscriptionSortOrder.expiryAsc,
        ),
        query: 'github',
      );
      sw.stop();

      expect(snap.allItems.length, count);
      expect(snap.activeCount, greaterThan(0));
      expect(filtered, isNotEmpty);
      // Generous upper bound for CI/debug hosts (avoids flaky failures while catching O(N^2))
      expect(sw.elapsedMilliseconds, lessThan(5000), reason: 'count=$count took ${sw.elapsedMilliseconds}ms');
    }
  });

  testWidgets('P04: SubscriptionRow handles 2.0x text scale, dark mode, and TalkBack labels without overflow', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.utc(2026, 12, 31);
    final sub = Subscription(
      id: 's1',
      name: '超长订阅名称验证大字号缩放不会溢出布局',
      category: '开发工具',
      amount: 128.50,
      currency: 'CNY',
      expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
      iconState: const SubscriptionIconState(
        revision: 1,
        icon: SubscriptionIconPreference.symbol('code', color: 'indigo'),
      ),
    );
    final bootstrap = BootstrapData(
      version: '3.0.0',
      serverTime: now.toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({}),
      categories: const ['开发工具'],
      subscriptions: [sub],
    );

    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bootstrapControllerProvider.overrideWith(() => _FixedBootstrap(bootstrap)),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              textScaler: TextScaler.linear(2.0),
              highContrast: true,
            ),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: SubscriptionRow(
                  item: SubscriptionListItem(subscription: sub, daysLeft: 3),
                  timezone: 'Asia/Shanghai',
                  showLunar: true,
                  onTap: () {},
                  onMoreActions: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('${sub.name} 更多操作'), findsOneWidget);
  });
}
