import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/glass_spec.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/glass_action.dart';
import 'package:substracker_app/core/widgets/glass_action_menu.dart';

void main() {
  testWidgets(
      'V02 GlassIconButton & GlassCapsuleButton: press/drag-out cancel emits 0 calls, normal tap emits 1',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    var iconCalls = 0;
    var saveCalls = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlassIconButton(
                    key: const Key('test_icon'),
                    icon: Icons.add_rounded,
                    tooltip: '新建订阅',
                    tone: GlassActionTone.accent,
                    onPressed: () => iconCalls++,
                  ),
                  const SizedBox(height: 20),
                  GlassCapsuleButton(
                    key: const Key('test_save'),
                    label: '保存',
                    size: GlassCapsuleSize.toolbar,
                    tone: GlassActionTone.accent,
                    onPressed: () => saveCalls++,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Drag outside -> cancels with zero action!
    final iconCenter = tester.getCenter(find.byKey(const Key('test_icon')));
    final g1 = await tester.startGesture(iconCenter);
    await tester.pump();
    await g1.moveBy(const Offset(120, 0));
    await tester.pump();
    await g1.up();
    await tester.pumpAndSettle();
    expect(iconCalls, 0);

    // Normal tap -> fires exactly once
    await tester.tap(find.byKey(const Key('test_icon')));
    await tester.pumpAndSettle();
    expect(iconCalls, 1);

    // Save button drag-out cancel -> 0, normal tap -> 1
    final saveCenter = tester.getCenter(find.byKey(const Key('test_save')));
    final g2 = await tester.startGesture(saveCenter);
    await tester.pump();
    await g2.moveBy(const Offset(0, 100));
    await tester.pump();
    await g2.up();
    await tester.pumpAndSettle();
    expect(saveCalls, 0);

    await tester.tap(find.byKey(const Key('test_save')));
    await tester.pumpAndSettle();
    expect(saveCalls, 1);
  });

  testWidgets(
      'V02 GlassCapsuleButton loading locks width & blocks duplicate taps',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    var calls = 0;

    Widget buildBtn({required bool loading}) => ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.build(
              preset: AppThemePreset.vercelBlack,
              brightness: Brightness.light,
            ),
            home: Scaffold(
              body: Center(
                child: GlassCapsuleButton(
                  key: const Key('lock_btn'),
                  label: '保存修改',
                  size: GlassCapsuleSize.toolbar,
                  loading: loading,
                  onPressed: () => calls++,
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(buildBtn(loading: false));
    await tester.pumpAndSettle();
    final idleSize = tester.getSize(find.byKey(const Key('lock_btn')));

    await tester.pumpWidget(buildBtn(loading: true));
    await tester.pump();
    final loadingSize = tester.getSize(find.byKey(const Key('lock_btn')));
    expect(loadingSize.width, idleSize.width);

    await tester.tap(find.byKey(const Key('lock_btn')));
    await tester.tap(find.byKey(const Key('lock_btn')));
    await tester.pump();
    expect(calls, 0);
  });

  testWidgets(
      'V13 subtleRow uses zero BackdropFilter and respects WCAG contrast helper',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: Center(
              child: GlassIconButton.subtleRow(
                tooltip: '行操作',
                onPressed: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);

    // WCAG contrast selection check
    expect(readableForegroundFor(const Color(0xFF0A0F1A)), Colors.white);
    expect(
      readableForegroundFor(const Color(0xFFF5F7FA)),
      const Color(0xFF111318),
    );
  });

  testWidgets(
      'V02 GlassActionMenuButton opens anchored menu, selects action and handles dismiss',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    var refreshed = 0;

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
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: GlassActionMenuButton(
                  tooltip: '更多操作',
                  actions: [
                    GlassMenuAction(
                      id: 'refresh',
                      label: '刷新',
                      icon: Icons.refresh_rounded,
                      onSelected: () => refreshed++,
                    ),
                    GlassMenuAction(
                      id: 'delete',
                      label: '删除',
                      icon: Icons.delete_outline_rounded,
                      isDanger: true,
                      onSelected: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);

    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();
    expect(refreshed, 1);

    // Open & dismiss via barrier
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('刷新'), findsNothing);
    expect(refreshed, 1);
  });
}
