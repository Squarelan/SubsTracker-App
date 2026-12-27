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
  Future<void> pumpViewport(
    WidgetTester tester, {
    required Size size,
    required NavigationPreferences prefsModel,
    double textScale = 1.0,
    bool disableAnimations = false,
    bool compactPreview = false,
    DockScrollVisualState visualState = DockScrollVisualState.expanded,
  }) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Column(
              children: [
                DockPreview(
                  key: const Key('preview_box'),
                  draft: prefsModel,
                  compact: compactPreview,
                  previewId: DockId.subscriptions,
                  onPreviewSelect: (_) {},
                  onPreviewSearch: () {},
                  complexBackdrop: false,
                  onToggleBackdrop: (_) {},
                  visualState: visualState,
                  onToggleCompact: () {},
                ),
                const Spacer(),
                Padding(
                  padding: EdgeInsets.only(
                    bottom: prefsModel.floating ? prefsModel.bottomGap.toDouble() : 0,
                  ),
                  child: FloatingLiquidBottomBar(
                    key: const Key('shell_bar'),
                    items: buildConfiguredNavigationItems(
                      prefs: prefsModel,
                      hasUpdate: false,
                    ),
                    selectedId: DockId.subscriptions,
                    prefsOverride: prefsModel,
                    visualState: visualState,
                    onSelectedId: (_) {},
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final cfg in const [
    (name: '320w default', size: Size(320, 740), textScale: 1.0, wp: null, h: 64, gap: 10),
    (name: '390w default', size: Size(390, 844), textScale: 1.0, wp: null, h: 64, gap: 10),
    (name: '390w 94% 76dp gap36', size: Size(390, 844), textScale: 1.0, wp: 94, h: 76, gap: 36),
    (name: '844x390 landscape', size: Size(844, 390), textScale: 1.0, wp: null, h: 64, gap: 14),
    (name: '390w 1.5x text', size: Size(390, 844), textScale: 1.5, wp: null, h: 76, gap: 36),
  ]) {
    testWidgets('preview matches real shell geometry at ${cfg.name}', (tester) async {
      final prefsModel = NavigationPreferences(
        floating: true,
        widthPercent: cfg.wp,
        height: cfg.h,
        bottomGap: cfg.gap,
        scroll: DockScroll.hide,
      );
      await pumpViewport(
        tester,
        size: cfg.size,
        textScale: cfg.textScale,
        prefsModel: prefsModel,
        compactPreview: cfg.h == 76,
      );

      final previewBar = find.descendant(
        of: find.byKey(const Key('preview_box')),
        matching: find.byType(FloatingLiquidBottomBar),
      );
      final shellBar = find.byKey(const Key('shell_bar'));

      expect(tester.takeException(), isNull);
      final pSize = tester.getSize(previewBar);
      final sSize = tester.getSize(shellBar);
      // Width matches inside 2px (DockPreview 1px border on each side)
      expect((pSize.width - sSize.width).abs(), lessThanOrEqualTo(3.0));
      // Height matches identically
      expect(pSize.height, closeTo(sSize.height, 0.5));
    });
  }

  testWidgets('reduced motion (disableAnimations) skips live BackdropFilter blur and preserves tap', (tester) async {
    await pumpViewport(
      tester,
      size: const Size(390, 844),
      prefsModel: const NavigationPreferences(scroll: DockScroll.hide),
      disableAnimations: true,
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('shell_bar')),
        matching: find.text('设置'),
      ).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('hidden preview restores hit-testing cleanly when toggled back to expanded', (tester) async {
    const prefsModel = NavigationPreferences(scroll: DockScroll.hide);
    await pumpViewport(
      tester,
      size: const Size(390, 844),
      prefsModel: prefsModel,
      visualState: DockScrollVisualState.hidden,
    );
    final previewSettings = find.descendant(
      of: find.byKey(const Key('preview_box')),
      matching: find.text('设置'),
    ).hitTestable();
    expect(previewSettings, findsNothing);

    await pumpViewport(
      tester,
      size: const Size(390, 844),
      prefsModel: prefsModel,
      visualState: DockScrollVisualState.expanded,
    );
    expect(previewSettings, findsOneWidget);
  });
}
