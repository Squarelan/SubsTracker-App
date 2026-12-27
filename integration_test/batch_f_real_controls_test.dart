import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/settings/widgets/dock_preview.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';

class _MockAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-f',
            name: '家庭节点',
            baseUrl: 'https://demo.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-f',
          name: '家庭节点',
          baseUrl: 'https://demo.example.invalid',
          username: 'admin',
        ),
      );
}

class _MockBootstrap extends BootstrapController {
  @override
  BootstrapViewState build() {
    final now = DateTime.now().toUtc();
    return BootstrapViewState(
      data: BootstrapData(
        version: '3.2.0',
        serverTime: now.toIso8601String(),
        timezone: 'Asia/Shanghai',
        config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
        categories: const ['云服务', '流媒体'],
        subscriptions: [
          for (var i = 1; i <= 18; i++)
            Subscription(
              id: 'f-$i',
              name: '订阅示例 $i',
              category: i.isEven ? '云服务' : '流媒体',
              expiryDate: now.add(Duration(days: i + 1)).toIso8601String(),
              amount: 15.0 + i,
              currency: 'CNY',
              isActive: true,
            ),
        ],
      ),
      lastSyncedAt: DateTime(2026, 12, 28, 3, 0),
    );
  }

  @override
  Future<void> refresh() async {}
}

Future<ProviderContainer> _buildApp(
  WidgetTester tester, {
  required SharedPreferences prefs,
  bool disableAnimations = false,
}) async {
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authControllerProvider.overrideWith(_MockAuth.new),
      bootstrapControllerProvider.overrideWith(_MockBootstrap.new),
      sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
    ],
  );
  container.read(activeSessionStampProvider.notifier).activate('srv-f');
  final router = container.read(appRouterProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (context, ref, _) {
          final ts = ref.watch(themeControllerProvider);
          return MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(preset: ts.preset, brightness: Brightness.light),
            darkTheme: AppTheme.build(preset: ts.preset, brightness: Brightness.dark),
            themeMode: ts.themeMode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: disableAnimations,
              ),
              child: child!,
            ),
            routerConfig: router,
          );
        },
      ),
    ),
  );
  await _pause(tester, 700);
  return container;
}

Future<void> _pause(WidgetTester tester, [int ms = 600]) async {
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 4),
    );
  } catch (_) {
    await tester.pump();
  }
  await Future<void>.delayed(Duration(milliseconds: ms));
  await tester.pump();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTimeZonesInitialized);

  // Recording 1: preview consistency (bottomGap 20->36, hidden->expanded, default vs % width, 76dp max height)
  testWidgets('batch_f_rec1_preview_consistency', (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      'subs_theme_mode': 'dark',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = await _buildApp(tester, prefs: prefs);
    addTearDown(container.dispose);

    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('设置'),
    ));
    await _pause(tester, 650);

    final entry = find.byKey(const Key('nav_glass_settings_entry'));
    await tester.scrollUntilVisible(entry, 250);
    await _pause(tester, 400);
    await tester.tap(entry);
    await _pause(tester, 750);

    final previewBar = find.descendant(
      of: find.byType(DockPreview),
      matching: find.byType(FloatingLiquidBottomBar),
    );

    // 1. Scroll '自动隐藏' well above the sticky bottom action bar, then toggle
    // preview '展开态' -> '已隐藏' (verify un-hittable) -> '展开态'
    final autoHide = find.text('自动隐藏');
    await tester.ensureVisible(autoHide);
    await _pause(tester, 400);
    await tester.tap(autoHide);
    await _pause(tester, 550);
    await tester.tap(find.text('展开态'));
    await _pause(tester, 650);
    expect(find.text('已隐藏'), findsOneWidget);
    expect(
      find.descendant(of: previewBar, matching: find.text('设置')).hitTestable(),
      findsNothing,
    );
    await tester.tap(find.text('已隐藏'));
    await _pause(tester, 650);
    expect(
      find.descendant(of: previewBar, matching: find.text('设置')).hitTestable(),
      findsOneWidget,
    );

    // 2. Capture initial bottom gap INSIDE DockPreview (immune to compact heightFor() growth)
    final previewBox = find.byType(DockPreview);
    final gapBefore =
        tester.getRect(previewBox).bottom - tester.getRect(previewBar).bottom;

    // In '尺寸与位置', keep all three sliders cleanly visible below pinned preview
    final sliders = find.byType(Slider);
    // Height slider -> drag right to 76dp (check 76 dp visually)
    await tester.drag(sliders.at(0), const Offset(260, 0));
    await _pause(tester, 650);

    // Enable percentage width toggle (default width vs % width comparison)
    await tester.tap(find.text('自定义百分比宽度'));
    await _pause(tester, 650);

    // Bottom gap slider -> drag right to 36dp (confirm gap inside preview grows by > 20dp!)
    await tester.drag(sliders.at(2), const Offset(280, 0));
    await _pause(tester, 750);
    final gapAfter =
        tester.getRect(previewBox).bottom - tester.getRect(previewBar).bottom;
    // ignore: avoid_print
    print('REC1_GAP_BEFORE=$gapBefore REC1_GAP_AFTER=$gapAfter DELTA=${gapAfter - gapBefore}');
    expect(gapAfter - gapBefore, greaterThan(20.0));
  });

  // Recording 2: REAL UI controls for light/dark, glass master switch, and reduced motion (zero direct controller mutation!)
  testWidgets('batch_f_rec2_real_controls_reduced_motion', (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      'subs_theme_mode': 'light',
    });
    final prefs = await SharedPreferences.getInstance();
    final container = await _buildApp(tester, prefs: prefs);
    addTearDown(container.dispose);

    await tester.tap(find.descendant(
      of: find.byType(FloatingLiquidBottomBar),
      matching: find.text('设置'),
    ));
    await _pause(tester, 650);

    // Tap REAL '深色' button in AppearancePanel
    await tester.scrollUntilVisible(find.text('深色'), 250);
    await _pause(tester, 450);
    await tester.tap(find.text('深色'));
    await _pause(tester, 700);
    expect(container.read(themeControllerProvider).themeMode, ThemeMode.dark);

    // Toggle REAL '液态玻璃效果' Switch OFF
    final glassTitle = find.text('液态玻璃效果');
    await tester.scrollUntilVisible(glassTitle, 200);
    await _pause(tester, 450);
    await tester.tap(glassTitle);
    await _pause(tester, 700);
    expect(container.read(themeControllerProvider).glassEnabled, isFalse);

    // Navigate to /settings/navigation and confirm solid fallback banner appears
    final navEntry = find.byKey(const Key('nav_glass_settings_entry'));
    await tester.scrollUntilVisible(navEntry, -200);
    await _pause(tester, 400);
    await tester.tap(navEntry);
    await _pause(tester, 700);
    await tester.tap(find.text('玻璃与按钮'));
    await _pause(tester, 650);
    expect(find.textContaining('全局液态玻璃总开关已关闭'), findsOneWidget);

    // Tap REAL '开启' button inside the banner to restore glass
    await tester.tap(find.text('开启'));
    await _pause(tester, 700);
    expect(container.read(themeControllerProvider).glassEnabled, isTrue);

    // Verify system reduced-motion fallback (disableAnimations: true -> 0 BackdropFilter)
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final reducedContainer = await _buildApp(
      tester,
      prefs: prefs,
      disableAnimations: true,
    );
    addTearDown(reducedContainer.dispose);
    await _pause(tester, 700);
    expect(find.byType(BackdropFilter), findsNothing);
  });
}
