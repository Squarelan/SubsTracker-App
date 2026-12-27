import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';

void main() {
  testWidgets('FloatingLiquidBottomBar supports tap and horizontal drag selection',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    var selected = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FloatingLiquidBottomBar(
                    selectedIndex: selected,
                    onSelected: (i) => setState(() => selected = i),
                    items: const [
                      FloatingDockItem(
                        icon: Icons.layers_outlined,
                        selectedIcon: Icons.layers_rounded,
                        label: '订阅',
                      ),
                      FloatingDockItem(
                        icon: Icons.analytics_outlined,
                        selectedIcon: Icons.analytics_rounded,
                        label: '仪表盘',
                      ),
                      FloatingDockItem(
                        icon: Icons.receipt_long_outlined,
                        selectedIcon: Icons.receipt_long_rounded,
                        label: '日志',
                      ),
                      FloatingDockItem(
                        icon: Icons.settings_outlined,
                        selectedIcon: Icons.settings_rounded,
                        label: '设置',
                        showBadge: true,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('仪表盘'));
    await tester.pumpAndSettle();
    expect(selected, 1);

    final bar = find.byType(FloatingLiquidBottomBar);
    await tester.drag(bar, const Offset(280, 0));
    await tester.pumpAndSettle();
    expect(selected, greaterThanOrEqualTo(2));
  });

  testWidgets(
      'V08 horizontal drag across 3 tabs commits once on release, cancel snaps back, no reorder, single haptic per slot',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    final events = <DockId>[];
    var haptics = 0;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics++;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    const dockPrefs = NavigationPreferences(
      order: [
        DockId.subscriptions,
        DockId.dashboard,
        DockId.logs,
        DockId.settings,
      ],
      floating: true,
      drag: true,
      haptics: true,
    );

    DockId selected = DockId.subscriptions;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FloatingLiquidBottomBar(
                    selectedId: selected,
                    prefsOverride: dockPrefs,
                    items: buildConfiguredNavigationItems(
                      prefs: dockPrefs,
                      hasUpdate: false,
                    ),
                    onSelectedId: (id) {
                      events.add(id);
                      setState(() => selected = id);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byType(FloatingLiquidBottomBar));
    final start = Offset(rect.left + rect.width * 0.125, rect.center.dy);
    final gesture = await tester.startGesture(start);
    await tester.pump();
    // Cross 18dp HorizontalDragGestureRecognizer touch slop first
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    // Cross dashboard -> logs -> settings
    await gesture.moveTo(Offset(rect.left + rect.width * 0.375, rect.center.dy));
    await tester.pump();
    await gesture.moveTo(Offset(rect.left + rect.width * 0.625, rect.center.dy));
    await tester.pump();
    await gesture.moveTo(Offset(rect.left + rect.width * 0.875, rect.center.dy));
    await tester.pump();
    await gesture.moveTo(Offset(rect.left + rect.width * 0.92, rect.center.dy));
    await tester.pump();
    // Not committed yet until release
    expect(events, isEmpty);
    final hapticsDuringDrag = haptics;
    expect(hapticsDuringDrag, 3);

    await gesture.up();
    await tester.pumpAndSettle();
    // Committed exactly ONCE, with NO extra release haptic
    expect(events, [DockId.settings]);
    expect(selected, DockId.settings);
    expect(haptics, hapticsDuringDrag);

    // Order unchanged after drag
    expect(dockPrefs.order.first, DockId.subscriptions);

    // Pointer cancel snaps back without committing
    events.clear();
    final cancelGesture = await tester.startGesture(
      Offset(rect.left + rect.width * 0.875, rect.center.dy),
    );
    await tester.pump();
    await cancelGesture.moveTo(
      Offset(rect.left + rect.width * 0.125, rect.center.dy),
    );
    await tester.pump();
    await cancelGesture.cancel();
    await tester.pumpAndSettle();
    expect(events, isEmpty);
    expect(selected, DockId.settings);
  });

  testWidgets('V09/V15 docked full-width bar ignores drags starting in 20dp edge-back zone',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    final events = <DockId>[];
    const dockedPrefs = NavigationPreferences(
      floating: false,
      drag: true,
      haptics: false,
    );

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: FloatingLiquidBottomBar(
                selectedId: DockId.subscriptions,
                prefsOverride: dockedPrefs,
                items: buildConfiguredNavigationItems(
                  prefs: dockedPrefs,
                  hasUpdate: false,
                ),
                onSelectedId: events.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byType(FloatingLiquidBottomBar));
    // Start inside the left 20dp system edge-back zone
    final edgeGesture = await tester.startGesture(
      Offset(rect.left + 8, rect.center.dy),
    );
    await tester.pump();
    await edgeGesture.moveBy(const Offset(240, 0));
    await tester.pump();
    await edgeGesture.up();
    await tester.pumpAndSettle();
    expect(events, isEmpty);

    // Start inside the right 20dp system edge-back zone
    final rightEdge = await tester.startGesture(
      Offset(rect.right - 8, rect.center.dy),
    );
    await tester.pump();
    await rightEdge.moveBy(const Offset(-240, 0));
    await tester.pump();
    await rightEdge.up();
    await tester.pumpAndSettle();
    expect(events, isEmpty);
  });
}
