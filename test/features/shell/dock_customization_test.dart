import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/adaptive_page_scaffold.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';

void main() {
  test('V01/V05 NavigationPreferences fault tolerance, dedupe, protected IDs, grapheme rename and schema guard', () {
    // Corrupt JSON falls back cleanly to defaults
    expect(NavigationPreferences.decode('{not-json'), const NavigationPreferences());

    // Unknown IDs, duplicates, missing IDs, protected hidden attempts, numeric clamping
    final decoded = NavigationPreferences.decode('''
      {
        "schema": 1,
        "order": ["logs", "unknown", "logs", "dashboard"],
        "hidden": ["subscriptions", "dashboard", "settings"],
        "labelsById": {"logs": "😀🎉✨🔥extra", "dashboard": "   "},
        "height": 999,
        "widthPercent": 30,
        "bottomGap": 1,
        "labels": "text",
        "scroll": "compact"
      }
    ''');
    expect(decoded.order, [
      DockId.logs,
      DockId.dashboard,
      DockId.subscriptions,
      DockId.settings,
    ]);
    // Subscriptions & settings cannot be hidden
    expect(decoded.hidden, {DockId.dashboard});
    expect(decoded.labelFor(DockId.logs).characters.length, 4);
    expect(decoded.labelFor(DockId.dashboard), '仪表盘');
    expect(decoded.height, 76);
    expect(decoded.widthPercent, 74);
    expect(decoded.bottomGap, 8);
    // text-only + compact conflicts -> effectiveScroll is fixed
    expect(decoded.effectiveScroll, DockScroll.fixed);

    // Newer schema preserves raw json verbatim until explicitly saved
    const futureRaw = '{"schema":99,"order":["settings","logs"],"futureFlag":true}';
    final future = NavigationPreferences.decode(futureRaw);
    expect(future.schema, 99);
    expect(future.unknownSchemaJson, futureRaw);
  });

  test('V07 DockGeometry enforces >=48dp slots and degrades gracefully without mutating prefs', () {
    const prefs = NavigationPreferences(
      floating: true,
      labels: DockLabels.both,
      search: DockSearch.detached,
      height: 64,
      widthPercent: 74,
      bottomGap: 14,
    );

    final narrow = DockGeometry.resolve(
      prefs: prefs,
      parentWidth: 320,
      safePadding: EdgeInsets.zero,
      isCompactLandscape: false,
      textScale: 1.5,
      visibleNavCount: 4,
      showBottomBar: true,
    );
    expect(narrow.degradedLabels, isTrue);
    expect(narrow.effectiveLabels, DockLabels.icons);
    expect(narrow.barWidth, greaterThanOrEqualTo(4 * 48.0 + 8.0));
    // Stored prefs remain untouched
    expect(prefs.labels, DockLabels.both);
    expect(prefs.search, DockSearch.detached);

    // Short landscape keeps bottom gap capped to 6
    final land = DockGeometry.resolve(
      prefs: prefs,
      parentWidth: 844,
      safePadding: EdgeInsets.zero,
      isCompactLandscape: true,
      textScale: 1.0,
      visibleNavCount: 4,
      showBottomBar: true,
    );
    expect(land.bottomGap, 6.0);
    expect(land.barWidth, lessThanOrEqualTo(520.0));
  });

  testWidgets('V09 DockScrollController enforces 28dp down / 14dp up hysteresis and edge expand', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final ctx = tester.element(find.byType(SizedBox));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ctrl = container.read(dockScrollControllerProvider.notifier);

    ScrollNotification update(double delta, double pixels, {double max = 1000}) {
      return ScrollUpdateNotification(
        scrollDelta: delta,
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: max,
          pixels: pixels,
          viewportDimension: 600,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1.0,
        ),
        context: ctx,
      );
    }

    // Small downward jitter (<28) does NOT collapse
    ctrl.handleScrollNotification(update(12, 120), DockScroll.compact);
    expect(container.read(dockScrollControllerProvider), DockScrollVisualState.expanded);

    // Crossing 28dp collapses
    ctrl.handleScrollNotification(update(20, 140), DockScroll.compact);
    expect(container.read(dockScrollControllerProvider), DockScrollVisualState.compact);

    // Small upward jitter (<14) does NOT expand
    ctrl.handleScrollNotification(update(-8, 132), DockScroll.compact);
    expect(container.read(dockScrollControllerProvider), DockScrollVisualState.compact);

    // Reaching >=14dp upward expands
    ctrl.handleScrollNotification(update(-8, 124), DockScroll.compact);
    expect(container.read(dockScrollControllerProvider), DockScrollVisualState.expanded);

    // Hide mode collapses then expands at bottom edge
    ctrl.handleScrollNotification(update(40, 500), DockScroll.hide);
    expect(container.read(dockScrollControllerProvider), DockScrollVisualState.hidden);
    ctrl.handleScrollNotification(update(5, 999), DockScroll.hide);
    expect(container.read(dockScrollControllerProvider), DockScrollVisualState.expanded);
  });

  testWidgets('V05/V08 Bottom bar routes strictly by DockId after reorder and supports detached search',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    final customPrefs = const NavigationPreferences(
      order: [
        DockId.logs,
        DockId.subscriptions,
        DockId.settings,
        DockId.dashboard,
      ],
      hidden: {DockId.dashboard},
      labelsById: {DockId.logs: '动态'},
      search: DockSearch.detached,
    );

    DockId? selectedId;
    var searchTaps = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: FloatingLiquidBottomBar(
                items: buildConfiguredNavigationItems(
                  prefs: customPrefs,
                  hasUpdate: true,
                ),
                selectedId: DockId.subscriptions,
                prefsOverride: customPrefs,
                onSelectedId: (id) => selectedId = id,
                onSearchTap: () => searchTaps++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Dashboard hidden, logs renamed to '动态' in slot 0
    expect(find.text('动态'), findsOneWidget);
    expect(find.text('仪表盘'), findsNothing);
    expect(find.byKey(const Key('dock_detached_search_button')), findsOneWidget);

    // Tapping slot 0 routes strictly to DockId.logs (NOT subscriptions!)
    await tester.tap(find.text('动态'));
    await tester.pumpAndSettle();
    expect(selectedId, DockId.logs);
    expect(branchFor[selectedId], 2);

    // Detached search button triggers search callback without changing selected tab
    await tester.tap(find.byKey(const Key('dock_detached_search_button')));
    await tester.pumpAndSettle();
    expect(searchTaps, 1);
    expect(selectedId, DockId.logs);
  });

  test('V10/V11 server switch preserves NavigationPreferences while resetting searchSourceBranch', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    // Server A active; user customizes dock & starts detached search from logs (branch 2)
    container.read(activeSessionStampProvider.notifier).activate('srv-a');
    final custom = const NavigationPreferences(
      order: [DockId.logs, DockId.subscriptions, DockId.settings, DockId.dashboard],
      hidden: {DockId.dashboard},
      search: DockSearch.detached,
      scroll: DockScroll.compact,
    );
    final applied = await container.read(navigationPreferencesProvider.notifier).apply(custom);
    expect(applied, isTrue);

    container.read(shellChromeProvider.notifier).requestOpenSearchFromBranch(2);
    expect(container.read(shellChromeProvider).pendingOpenSearch, isTrue);
    expect(container.read(shellChromeProvider).searchSourceBranch, 2);

    // Consume open-search flag (simulates SubscriptionsScreen entering search mode)
    container.read(shellChromeProvider.notifier).consumePendingOpenSearch();
    expect(container.read(shellChromeProvider).pendingOpenSearch, isFalse);
    expect(container.read(shellChromeProvider).searchSourceBranch, 2);

    // Clear on cancel
    final src = container.read(shellChromeProvider.notifier).consumeSearchSourceBranch();
    expect(src, 2);
    expect(container.read(shellChromeProvider).searchSourceBranch, isNull);

    // Trigger another detached search, then switch to Server B
    container.read(shellChromeProvider.notifier).requestOpenSearchFromBranch(1);
    container.read(activeSessionStampProvider.notifier).activate('srv-b');

    // Business/shell search source resets cleanly, while NavigationPreferences persist!
    expect(container.read(shellChromeProvider).searchSourceBranch, isNull);
    expect(container.read(shellChromeProvider).pendingOpenSearch, isFalse);
    expect(container.read(navigationPreferencesProvider).order.first, DockId.logs);
    expect(container.read(navigationPreferencesProvider).hidden, {DockId.dashboard});
    expect(container.read(navigationPreferencesProvider).search, DockSearch.detached);
  });

  testWidgets('V12 scroll BackdropFilter budget stays constant (<=1 top, <=2 detached) idle',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();

    Future<int> countFor(DockSearch search) async {
      final p = NavigationPreferences(search: search, floating: true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.build(
              preset: AppThemePreset.classicBlueBlack,
              brightness: Brightness.dark,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: FloatingLiquidBottomBar(
                  items: buildConfiguredNavigationItems(prefs: p, hasUpdate: false),
                  selectedId: DockId.subscriptions,
                  prefsOverride: p,
                  onSelectedId: (_) {},
                  onSearchTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return find.byType(BackdropFilter).evaluate().length;
    }

    expect(await countFor(DockSearch.top), lessThanOrEqualTo(1));
    expect(await countFor(DockSearch.detached), lessThanOrEqualTo(2));
  });
}
