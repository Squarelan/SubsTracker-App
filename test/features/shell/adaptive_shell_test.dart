import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/adaptive_page_scaffold.dart';
import 'package:substracker_app/core/widgets/collapsing_header.dart';
import 'package:substracker_app/core/widgets/responsive_layout.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/shell/floating_liquid_bottom_bar.dart';
import 'package:substracker_app/features/shell/floating_liquid_side_rail.dart';

class _FakeAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-a',
            name: 'Home',
            baseUrl: 'https://a.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-a',
          name: 'Home',
          baseUrl: 'https://a.example.invalid',
          username: 'admin',
        ),
      );
}

class _CountingBootstrap extends BootstrapController {
  int refreshCalls = 0;

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: BootstrapData(
          version: '3.1.0',
          serverTime: DateTime.now().toUtc().toIso8601String(),
          timezone: 'Asia/Shanghai',
          config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
          categories: const [],
          subscriptions: const [],
        ),
        lastSyncedAt: DateTime(2026, 12, 27, 8, 30),
      );

  @override
  Future<void> refresh() async {
    refreshCalls++;
  }
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('ShellLayoutScope reports exact metrics for portrait, short landscape, keyboard, search and tablet',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();
    final bootstrap = _CountingBootstrap();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_FakeAuth.new),
        bootstrapControllerProvider.overrideWith(() => bootstrap),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    ShellLayoutMetrics readMetrics() {
      final ctx = tester.element(find.byType(CustomScrollView).first);
      return ShellLayoutScope.of(ctx);
    }

    // 1. Phone portrait root: bottom bar visible (64 + 10 = 74, +12 = 86)
    final portrait = readMetrics();
    expect(portrait.useSideRail, isFalse);
    expect(portrait.showBottomBar, isTrue);
    expect(portrait.bottomBarOccupiedHeight, 74.0);
    expect(portrait.contentBottomPadding, 86.0);
    expect(find.byType(FloatingLiquidBottomBar), findsOneWidget);

    // 2. Re-tapping active tab increments reselectCounts[0] with zero extra refresh
    final beforeRefresh = bootstrap.refreshCalls;
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingLiquidBottomBar),
        matching: find.text('订阅'),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(shellChromeProvider).reselectCounts[0], 1);
    expect(bootstrap.refreshCalls, beforeRefresh);

    // 3. Suppress bottom nav (e.g. search mode): bottom bar hides & padding drops
    container.read(shellChromeProvider.notifier).setSuppressBottomNav(true);
    await tester.pumpAndSettle();
    final suppressed = readMetrics();
    expect(suppressed.showBottomBar, isFalse);
    expect(suppressed.bottomBarOccupiedHeight, 0.0);
    expect(suppressed.contentBottomPadding, 12.0);
    expect(find.byType(FloatingLiquidBottomBar), findsNothing);

    // Restore then verify short landscape (844x390): bar margin is 6 (64 + 6 = 70, +12 = 82)
    container.read(shellChromeProvider.notifier).setSuppressBottomNav(false);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    final shortLand = readMetrics();
    expect(shortLand.useSideRail, isFalse);
    expect(shortLand.showBottomBar, isTrue);
    expect(shortLand.bottomBarOccupiedHeight, 70.0);
    expect(shortLand.contentBottomPadding, 82.0);

    // 4. Keyboard open on phone hides bottom bar automatically
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    final withKeyboard = readMetrics();
    expect(withKeyboard.showBottomBar, isFalse);
    expect(withKeyboard.contentBottomPadding, 12.0);
    tester.view.viewInsets = FakeViewPadding.zero;

    // 5. Tablet (1280x800): switches to side rail
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    final tablet = readMetrics();
    expect(tablet.useSideRail, isTrue);
    expect(tablet.showBottomBar, isFalse);
    expect(tablet.contentBottomPadding, 24.0);
    expect(find.byType(FloatingLiquidSideRail), findsOneWidget);
  });

  testWidgets('MiuixCollapsingHeaderSliver collapses smoothly, isolates hidden hit-tests, and honors forceCompact',
      (tester) async {
    var compactTaps = 0;
    var bottomTaps = 0;
    final ctrl = ScrollController();
    addTearDown(ctrl.dispose);

    Widget buildDemo({required bool forceCompact}) => MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: CustomScrollView(
              controller: ctrl,
              slivers: [
                MiuixCollapsingHeaderSliver(
                  title: '订阅',
                  subtitle: '家庭节点 · 同步于 08:30',
                  compactBadge: const Text('12 项'),
                  forceCompact: forceCompact,
                  compactOnlyActions: [
                    IconButton(
                      key: const Key('compact_action'),
                      icon: const Icon(Icons.search_rounded),
                      onPressed: () => compactTaps++,
                    ),
                  ],
                  expandedBottom: SizedBox(
                    height: 48,
                    child: FilledButton(
                      key: const Key('expanded_bottom_action'),
                      onPressed: () => bottomTaps++,
                      child: const Text('搜索入口'),
                    ),
                  ),
                ),
                SliverList.builder(
                  itemCount: 40,
                  itemBuilder: (_, i) => ListTile(title: Text('Row $i')),
                ),
              ],
            ),
          ),
        );

    await tester.pumpWidget(buildDemo(forceCompact: false));
    await tester.pumpAndSettle();

    // Expanded state: expandedBottom interactive, compact action ignored
    expect(
      tester.widget<Text>(find.text('订阅')).style?.fontSize,
      30.0,
    );
    await tester.tap(find.byKey(const Key('expanded_bottom_action')));
    expect(bottomTaps, 1);
    await tester.tap(
      find.byKey(const Key('compact_action')),
      warnIfMissed: false,
    );
    expect(compactTaps, 0);

    // Scroll past collapse range: compact title 20sp, compact action active, expanded bottom ignored
    ctrl.jumpTo(180);
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('订阅')).style?.fontSize,
      20.0,
    );
    await tester.tap(find.byKey(const Key('compact_action')));
    expect(compactTaps, 1);
    expect(find.byKey(const Key('expanded_bottom_action')), findsNothing);
    expect(bottomTaps, 1);

    // forceCompact starts immediately at 20sp
    ctrl.jumpTo(0);
    await tester.pumpWidget(buildDemo(forceCompact: true));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('订阅')).style?.fontSize,
      20.0,
    );
    expect(find.byKey(const Key('expanded_bottom_action')), findsNothing);
    final compactCtx = tester.element(find.byKey(const Key('compact_action')));
    expect(compactCtx.isCompactLandscape, isFalse);
  });
}
