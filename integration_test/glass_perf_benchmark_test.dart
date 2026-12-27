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
        lastSyncedAt: DateTime(2026, 12, 27, 10, 0),
      );

  @override
  Future<void> refresh() async {}
}

List<Subscription> _thousandSubs() {
  final now = DateTime.now().toUtc();
  return [
    for (var i = 1; i <= 1000; i++)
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

Future<Map<String, Object>> _runScrollPass(
  WidgetTester tester, {
  required String label,
  required Duration duration,
}) async {
  final timings = <FrameTiming>[];
  void listener(List<FrameTiming> batch) => timings.addAll(batch);

  SchedulerBinding.instance.addTimingsCallback(listener);
  final sw = Stopwatch()..start();
  var dir = -1.0;
  final scrollFinder = find.byType(CustomScrollView).first;

  while (sw.elapsed < duration) {
    await tester.drag(scrollFinder, Offset(0, 520 * dir));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    if (sw.elapsed.inSeconds % 4 == 0 && sw.elapsedMilliseconds % 400 < 90) {
      dir = -dir;
    }
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
  SchedulerBinding.instance.removeTimingsCallback(listener);

  final backdropCount = find.byType(BackdropFilter).evaluate().length;
  final buildMs = timings
      .map((t) => t.buildDuration.inMicroseconds / 1000.0)
      .toList()
    ..sort();
  final rasterMs = timings
      .map((t) => t.rasterDuration.inMicroseconds / 1000.0)
      .toList()
    ..sort();
  final jankFrames = timings
      .where((t) => t.totalSpan.inMicroseconds / 1000.0 > 16.67)
      .length;
  final jankPct = timings.isEmpty ? 0.0 : (jankFrames / timings.length) * 100.0;

  final summary = <String, Object>{
    'label': label,
    'frames': timings.length,
    'backdropFilters': backdropCount,
    'buildP50Ms': double.parse(_percentile(buildMs, 0.50).toStringAsFixed(2)),
    'buildP95Ms': double.parse(_percentile(buildMs, 0.95).toStringAsFixed(2)),
    'rasterP50Ms': double.parse(_percentile(rasterMs, 0.50).toStringAsFixed(2)),
    'rasterP95Ms': double.parse(_percentile(rasterMs, 0.95).toStringAsFixed(2)),
    'jankFrames': jankFrames,
    'jankPercent': double.parse(jankPct.toStringAsFixed(2)),
  };
  // ignore: avoid_print
  print('V12_PERF_RESULT=$summary');
  return summary;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('v12_1000_items_glass_on_vs_off_20s', (tester) async {
    final nav = const NavigationPreferences(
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
    final data = BootstrapData(
      version: '3.2.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({'TIMEZONE': 'Asia/Shanghai'}),
      categories: const ['云服务', '流媒体', 'AI工具', '开发工具'],
      subscriptions: _thousandSubs(),
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_PerfAuth.new),
        bootstrapControllerProvider.overrideWith(() => _PerfBootstrap(data)),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
    );
    addTearDown(container.dispose);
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

    // Pass A: Glass ON (20s)
    final passOn = await _runScrollPass(
      tester,
      label: 'glass_on_1000',
      duration: const Duration(seconds: 20),
    );

    // Pass B: Glass OFF (20s)
    await container.read(themeControllerProvider.notifier).setGlassEnabled(false);
    await tester.pumpAndSettle();
    final passOff = await _runScrollPass(
      tester,
      label: 'glass_off_1000',
      duration: const Duration(seconds: 20),
    );

    // Confirm row count does not scale BackdropFilter layers unboundedly
    expect((passOn['backdropFilters'] as int), lessThanOrEqualTo(12));
    expect((passOff['backdropFilters'] as int), 0);
  });
}
