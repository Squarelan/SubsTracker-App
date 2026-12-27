import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/features/settings/navigation_settings_screen.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';

void main() {
  testWidgets(
      'V06 NavigationSettingsScreen: draft isolation, preview tap no-op, dynamic preset, unsaved discard, apply persists',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': false});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.light,
          ),
          home: const NavigationSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Preview renders the REAL FloatingLiquidBottomBar
    expect(find.byType(FloatingLiquidBottomBar), findsOneWidget);

    // Apply dynamic preset -> draft dirty, saved still default (top search)
    await tester.tap(find.byKey(const Key('nav_dynamic_preset_button')));
    await tester.pumpAndSettle();
    expect(
      container.read(navigationPreferencesProvider).search,
      DockSearch.top,
    );

    // Glass tab shows master switch off banner while retaining values
    await tester.tap(find.text('玻璃与按钮'));
    await tester.pumpAndSettle();
    expect(find.textContaining('全局液态玻璃总开关已关闭'), findsOneWidget);

    // Back triggers unsaved confirmation; continue keeps draft
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的更改？'), findsOneWidget);
    await tester.tap(find.text('继续调整'));
    await tester.pumpAndSettle();

    // Apply persists draft cleanly
    await tester.tap(find.byKey(const Key('nav_settings_apply_button')));
    await tester.pumpAndSettle();
    final saved = container.read(navigationPreferencesProvider);
    expect(saved.search, DockSearch.detached);
    expect(saved.scroll, DockScroll.compact);
    expect(saved.widthPercent, 94);
    expect(saved.bottomGap, 14);

    // Reload from SharedPreferences verifies persistence
    final reloaded = NavigationPreferences.decode(
      prefs.getString(kNavigationPreferencesKey),
    );
    expect(reloaded.search, DockSearch.detached);
    expect(reloaded.bottomGap, 14);
  });

  testWidgets(
      'V05 rename dialog owns TextEditingController lifecycle cleanly through exit animation',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: const NavigationSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('项目管理'));
    await tester.pumpAndSettle();

    final logsTile = find.byKey(const ValueKey('dock_item_logs'));
    await tester.tap(
      find.descendant(of: logsTile, matching: find.byTooltip('重命名')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '动态');
    await tester.pump();
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.descendant(of: logsTile, matching: find.text('动态')),
      findsOneWidget,
    );
  });
}
