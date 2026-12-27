import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/surface_policy.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/liquid_glass.dart';
import 'package:substracker_app/core/widgets/page_state_view.dart';
import 'package:substracker_app/core/widgets/responsive_layout.dart';
import 'package:substracker_app/core/widgets/section_group.dart';
import 'package:substracker_app/features/shell/navigation_items.dart';

void main() {
  test('window breakpoints enforce short-landscape and detail-pane contracts', () {
    expect(useRailFor(const Size(844, 390)), isFalse);
    expect(useRailFor(const Size(390, 844)), isFalse);
    expect(useRailFor(const Size(719, 600)), isFalse);
    expect(useRailFor(const Size(720, 599)), isFalse);
    expect(useRailFor(const Size(720, 600)), isTrue);
    expect(useRailFor(const Size(820, 1180)), isTrue);
    expect(useRailFor(const Size(1280, 800)), isTrue);

    expect(useDetailPaneFor(879), isFalse);
    expect(useDetailPaneFor(880), isTrue);

    // 1080 wide with detail pane collapses rail from 196 to 80 to keep content >= 880.
    expect(
      railWidthFor(window: const Size(1080, 720), preferDetailPane: true),
      80,
    );
    expect(
      railWidthFor(window: const Size(1280, 800), preferDetailPane: true),
      196,
    );
    expect(
      railWidthFor(window: const Size(844, 390), preferDetailPane: true),
      0,
    );
  });

  test('navigation items keep fixed 4-branch order and badge semantics', () {
    final itemsNoUpdate = buildMainNavigationItems(hasUpdate: false);
    expect(itemsNoUpdate.map((e) => e.label).toList(), ['订阅', '仪表盘', '日志', '设置']);
    expect(itemsNoUpdate.last.showBadge, isFalse);

    final itemsWithUpdate = buildMainNavigationItems(hasUpdate: true);
    expect(itemsWithUpdate.last.showBadge, isTrue);
    expect(itemsWithUpdate.last.badgeSemanticHint, isNotNull);
  });

  testWidgets('LiquidGlassSurface falls back to solid surface when disableAnimations is true',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Center(
                child: LiquidGlassSurface(
                  borderRadius: 20,
                  padding: EdgeInsets.all(16),
                  child: Text('Reduced Motion Solid'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Reduced Motion Solid'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(SurfacePolicy.groupRadius, 20.0);
  });

  testWidgets('SectionGroup and PageStateView render cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(
          preset: AppThemePreset.vercelBlack,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const SectionGroup(
                title: '账号与服务器',
                hint: '所有设置均保存在本地或当前实例',
                children: [
                  SectionRow(
                    leading: SectionLeadingBadge(icon: Icons.dns_outlined),
                    title: Text('主力服务器'),
                    subtitle: Text('https://example.invalid'),
                  ),
                  SectionRow(
                    title: Text('管理员账号'),
                  ),
                ],
              ),
              PageStateView.empty(
                title: '还没有订阅',
                description: '添加第一项订阅开始追踪',
                actionLabel: '添加',
                onAction: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('账号与服务器'), findsOneWidget);
    expect(find.text('主力服务器'), findsOneWidget);
    expect(find.text('所有设置均保存在本地或当前实例'), findsOneWidget);
    expect(find.text('还没有订阅'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
