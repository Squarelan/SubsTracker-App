import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/features/settings/widgets/dock_preview.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';

void main() {
  Future<void> showPreview(
    WidgetTester tester,
    int gap, {
    bool hidden = false,
    bool compact = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 390,
                child: DockPreview(
                  draft: NavigationPreferences(
                    bottomGap: gap,
                    height: compact ? 76 : 64,
                    scroll: DockScroll.hide,
                  ),
                  compact: compact,
                  previewId: DockId.subscriptions,
                  onPreviewSelect: (_) {},
                  onPreviewSearch: () {},
                  complexBackdrop: false,
                  onToggleBackdrop: (_) {},
                  visualState: hidden
                      ? DockScrollVisualState.hidden
                      : DockScrollVisualState.expanded,
                  onToggleCompact: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('预览底距从 20 调到 36 应上移 16', (tester) async {
    await showPreview(tester, 20);
    final dock = find.byType(FloatingLiquidBottomBar);
    final first = tester.getRect(dock).bottom;
    await showPreview(tester, 36);
    expect(first - tester.getRect(dock).bottom, closeTo(16, 0.5));
  });

  testWidgets('隐藏态预览不能再命中导航按钮', (tester) async {
    await showPreview(tester, 14);
    final label = find
        .descendant(
          of: find.byType(FloatingLiquidBottomBar),
          matching: find.text('设置'),
        )
        .hitTestable();
    expect(label, findsOneWidget);
    await showPreview(tester, 14, hidden: true);
    expect(find.text('已隐藏'), findsOneWidget);
    expect(label, findsNothing);
  });

  testWidgets('预览默认左右边距应只扣一次', (tester) async {
    await showPreview(tester, 14);
    final width = tester.getSize(find.byType(FloatingLiquidBottomBar)).width;
    expect(width, closeTo(390 - 2 - 32, 1));
  });

  testWidgets('紧凑预览最大高度及底距下不遮挡展开态开关', (tester) async {
    await showPreview(tester, 36, compact: true);
    final dock = tester.getRect(find.byType(FloatingLiquidBottomBar));
    expect(dock.top, greaterThan(tester.getRect(find.text('展开态')).bottom));
  });
}
