import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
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
}
