import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/liquid_glass.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';
import 'package:substracker_app/features/auth/session_scope.dart';

class _PerfAuth extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-perf',
            name: '压测节点',
            baseUrl: 'https://perf.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-perf',
          name: '压测节点',
          baseUrl: 'https://perf.example.invalid',
          username: 'admin',
        ),
      );
}

class _PerfBootstrap extends BootstrapController {
  _PerfBootstrap(this._data);
  final BootstrapData _data;

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: _data,
        lastSyncedAt: DateTime(2026, 12, 28, 3, 0),
      );

  @override
  Future<void> refresh() async {}
}

List<Subscription> _makeSubs(int count) {
  final now = DateTime.now().toUtc();
  return [
    for (var i = 1; i <= count; i++)
      Subscription(
        id: 'perf-$i',
        name: '压测订阅条目 #$i',
        category: i % 4 == 0
            ? '云服务'
            : (i % 4 == 1 ? '流媒体' : (i % 4 == 2 ? 'AI工具' : '开发工具')),
        expiryDate: now.add(Duration(days: (i % 365) + 1)).toIso8601String(),
        amount: 9.9 + (i % 199),
        currency: i % 5 == 0 ? 'USD' : 'CNY',
        isActive: true,
      ),
  ];
}

double _percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) return 0;
  final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
  return sorted[idx];
}

double _round2(double v) => double.parse(v.toStringAsFixed(2));

Future<Map<String, Object>> _runScrollRound(
  WidgetTester tester, {
  required String stageLabel,
  required int itemCount,
  required bool glassOn,
  required int round,
  required double frameBudgetMs,
  int steps = 16,
  double stepPx = 420,
}) async {
  final scrollFinder = find.byType(CustomScrollView).first;
  final scrollable = tester.state<ScrollableState>(
    find.descendant(
      of: scrollFinder,
      matching: find.byType(Scrollable),
    ).first,
  );
  // Reset cleanly to top before each measured round so scroll distance matches identically
  scrollable.position.jumpTo(0);
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 2),
  );

  // ignore: avoid_print
  print('V12_STAGE_READY:$itemCount:${glassOn ? 'on' : 'off'}:$round');

  final timings = <FrameTiming>[];
  void listener(List<FrameTiming> batch) => timings.addAll(batch);
  SchedulerBinding.instance.addTimingsCallback(listener);

  var peakBackdrops = 0;
  var effectiveScrollPx = 0.0;
  var lastPixels = scrollable.position.pixels;

  for (var i = 0; i < steps; i++) {
    final dir = i < steps ~/ 2 ? -1.0 : 1.0;
    await tester.fling(scrollFinder, Offset(0, stepPx * dir), 1800);
    await tester.pump(const Duration(milliseconds: 16));
    for (var f = 0; f < 4; f++) {
      await tester.pump(const Duration(milliseconds: 16));
      final nowPx = scrollable.position.pixels;
      effectiveScrollPx += (nowPx - lastPixels).abs();
      lastPixels = nowPx;
      final bf = find.byType(BackdropFilter).evaluate().length;
      if (bf > peakBackdrops) peakBackdrops = bf;
    }
  }
  await tester.pumpAndSettle(
    const Duration(milliseconds: 100),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 3),
  );
  SchedulerBinding.instance.removeTimingsCallback(listener);

  final endBf = find.byType(BackdropFilter).evaluate().length;
  if (endBf > peakBackdrops) peakBackdrops = endBf;

  final buildMs = timings
      .map((t) => t.buildDuration.inMicroseconds / 1000.0)
      .toList()
    ..sort();
  final rasterMs = timings
      .map((t) => t.rasterDuration.inMicroseconds / 1000.0)
      .toList()
    ..sort();
  final totalMs = timings
      .map((t) => t.totalSpan.inMicroseconds / 1000.0)
      .toList()
    ..sort();
  final overBudget = timings
      .where((t) => t.totalSpan.inMicroseconds / 1000.0 > frameBudgetMs)
      .length;
  final rasterOverBudget = timings
      .where((t) => t.rasterDuration.inMicroseconds / 1000.0 > frameBudgetMs)
      .length;
  final pct = timings.isEmpty ? 0.0 : (overBudget / timings.length) * 100.0;
  final rPct =
      timings.isEmpty ? 0.0 : (rasterOverBudget / timings.length) * 100.0;

  final res = <String, Object>{
    'stage': stageLabel,
    'itemCount': itemCount,
    'glassOn': glassOn,
    'round': round,
    'frames': timings.length,
    'frameBudgetMs': _round2(frameBudgetMs),
    'effectiveScrollPx': _round2(effectiveScrollPx),
    'peakBackdropFilters': peakBackdrops,
    'buildP50Ms': _round2(_percentile(buildMs, 0.50)),
    'buildP95Ms': _round2(_percentile(buildMs, 0.95)),
    'rasterP50Ms': _round2(_percentile(rasterMs, 0.50)),
    'rasterP95Ms': _round2(_percentile(rasterMs, 0.95)),
    'totalP50Ms': _round2(_percentile(totalMs, 0.50)),
    'totalP95Ms': _round2(_percentile(totalMs, 0.95)),
    'overBudgetFrames': overBudget,
    'overBudgetPercent': _round2(pct),
    'rasterOverBudgetFrames': rasterOverBudget,
    'rasterOverBudgetPercent': _round2(rPct),
  };
  // ignore: avoid_print
  print('V12_ROUND_RESULT=$res');
  return res;
}

Map<String, Object> _aggregate(List<Map<String, Object>> rounds) {
  double avg(String key) {
    if (rounds.isEmpty) return 0;
    var sum = 0.0;
    for (final r in rounds) {
      sum += (r[key] as num).toDouble();
    }
    return _round2(sum / rounds.length);
  }

  int maxInt(String key) {
    var m = 0;
    for (final r in rounds) {
      final v = (r[key] as num).toInt();
      if (v > m) m = v;
    }
    return m;
  }

  return {
    'rounds': rounds.length,
    'avgFrames': avg('frames'),
    'avgEffectiveScrollPx': avg('effectiveScrollPx'),
    'peakBackdropFilters': maxInt('peakBackdropFilters'),
    'buildP50Ms': avg('buildP50Ms'),
    'buildP95Ms': avg('buildP95Ms'),
    'rasterP50Ms': avg('rasterP50Ms'),
    'rasterP95Ms': avg('rasterP95Ms'),
    'totalP50Ms': avg('totalP50Ms'),
    'totalP95Ms': avg('totalP95Ms'),
    'overBudgetPercent': avg('overBudgetPercent'),
    'rasterOverBudgetPercent': avg('rasterOverBudgetPercent'),
  };
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    ensureTimeZonesInitialized();
    await LiquidGlassShaderCache.preload();
  });

  testWidgets('v12_profile_matrix_100_1000_5000', (tester) async {
    final refreshRate =
        PlatformDispatcher.instance.views.first.display.refreshRate;
    final safeHz = refreshRate > 1 ? refreshRate : 60.0;
    final frameBudgetMs = 1000.0 / safeHz;
    // ignore: avoid_print
    print(
      'V12_ENV={refreshRateHz: ${_round2(safeHz)}, frameBudgetMs: ${_round2(frameBudgetMs)}, shaderLoaded: ${LiquidGlassShaderCache.program != null}}',
    );

    const nav = NavigationPreferences(
      search: DockSearch.detached,
      scroll: DockScroll.compact,
      floating: true,
    );
    SharedPreferences.setMockInitialValues({
      'subs_theme_glass': true,
      'subs_theme_mode': 'dark',
      kNavigationPreferencesKey: nav.encode(),
    });
    final prefs = await SharedPreferences.getInstance();

    final datasetSizes = const [100, 1000, 5000];
    final allRounds = <Map<String, Object>>[];
    final summaryBySize = <String, Object>{};

    for (final count in datasetSizes) {
      final data = BootstrapData(
        version: '3.2.0',
        serverTime: DateTime.now().toUtc().toIso8601String(),
        timezone: 'Asia/Shanghai',
        config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
        categories: const ['云服务', '流媒体', 'AI工具', '开发工具'],
        subscriptions: _makeSubs(count),
      );

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_PerfAuth.new),
          bootstrapControllerProvider.overrideWith(() => _PerfBootstrap(data)),
          sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
        ],
      );
      container.read(activeSessionStampProvider.notifier).activate('srv-perf');
      final router = container.read(appRouterProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(themeControllerProvider);
              return MaterialApp.router(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(preset: s.preset, brightness: Brightness.light),
                darkTheme: AppTheme.build(preset: s.preset, brightness: Brightness.dark),
                themeMode: s.themeMode,
                routerConfig: router,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Warmup pass (discarded) to eliminate shader/pipeline compilation bias
      await container.read(themeControllerProvider.notifier).setGlassEnabled(true);
      await tester.pumpAndSettle();
      await _runScrollRound(
        tester,
        stageLabel: 'warmup_$count',
        itemCount: count,
        glassOn: true,
        round: 0,
        frameBudgetMs: frameBudgetMs,
        steps: 6,
      );

      final onRounds = <Map<String, Object>>[];
      final offRounds = <Map<String, Object>>[];

      // 3 alternating ON/OFF rounds per dataset size
      for (var r = 1; r <= 3; r++) {
        await container.read(themeControllerProvider.notifier).setGlassEnabled(true);
        await tester.pumpAndSettle();
        final onRes = await _runScrollRound(
          tester,
          stageLabel: 'size_${count}_on_r$r',
          itemCount: count,
          glassOn: true,
          round: r,
          frameBudgetMs: frameBudgetMs,
        );
        onRounds.add(onRes);
        allRounds.add(onRes);

        await container.read(themeControllerProvider.notifier).setGlassEnabled(false);
        await tester.pumpAndSettle();
        final offRes = await _runScrollRound(
          tester,
          stageLabel: 'size_${count}_off_r$r',
          itemCount: count,
          glassOn: false,
          round: r,
          frameBudgetMs: frameBudgetMs,
        );
        offRounds.add(offRes);
        allRounds.add(offRes);
      }

      summaryBySize['$count'] = {
        'glassOn': _aggregate(onRounds),
        'glassOff': _aggregate(offRounds),
      };
      // ignore: avoid_print
      print('V12_SUMMARY_$count=${summaryBySize['$count']}');

      // Clean unmount before switching dataset size
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      container.dispose();
    }

    binding.reportData = {
      'refreshRateHz': _round2(safeHz),
      'frameBudgetMs': _round2(frameBudgetMs),
      'shaderLoaded': LiquidGlassShaderCache.program != null,
      'summaryBySize': summaryBySize,
      'rounds': allRounds,
    };

    // Peak BackdropFilter count must remain identical (not grow with item count)
    final p100 = ((summaryBySize['100'] as Map)['glassOn'] as Map)['peakBackdropFilters'] as int;
    final p1000 = ((summaryBySize['1000'] as Map)['glassOn'] as Map)['peakBackdropFilters'] as int;
    final p5000 = ((summaryBySize['5000'] as Map)['glassOn'] as Map)['peakBackdropFilters'] as int;
    expect(p1000, p100);
    expect(p5000, p100);
    expect(p100, lessThanOrEqualTo(3));
  });
}
