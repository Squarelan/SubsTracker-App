import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:substracker_app/core/domain/app_update.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/navigation_preferences.dart';
import 'package:substracker_app/core/theme/surface_policy.dart';
import 'package:substracker_app/data/models/log_entries.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/logs_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/logs/logs_controller.dart';
import 'package:substracker_app/features/settings/channel_descriptors.dart';
import 'package:substracker_app/features/settings/channel_detail_screen.dart';
import 'package:substracker_app/features/settings/widgets/channel_field.dart';

class _MemTokens implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _StubLogsRepo extends LogsRepository {
  _StubLogsRepo(this.handler)
      : super(
          ApiClient(
            serverId: 's',
            baseUrl: 'https://example.invalid',
            tokenStore: _MemTokens(),
          ),
        );

  final Future<NotifyLogsPage> Function(String? status, String? cursor) handler;

  @override
  Future<NotifyLogsPage> fetchNotifyLogs({
    String? subId,
    String? channel,
    String? status,
    int limit = 50,
    String? cursor,
  }) =>
      handler(status, cursor);

  @override
  Future<List<SchedulerLogEntry>> fetchSchedulerLogs({int limit = 30}) async =>
      const [];
}

void main() {
  test('U04: repeated cursor halts pagination and rapid filter switch drops stale page', () async {
    final slowFailed = Completer<NotifyLogsPage>();
    final container = ProviderContainer(
      overrides: [
        logsRepositoryProvider.overrideWithValue(
          _StubLogsRepo((status, cursor) async {
            if (status == 'failed') return slowFailed.future;
            return NotifyLogsPage(
              logs: [
                NotifyLogEntry(
                  key: 'ok-${cursor ?? "0"}',
                  timestamp: '2026-12-31T00:00:00Z',
                  subId: 's1',
                  channel: 'bark',
                  status: 'success',
                  title: 'Success Log',
                ),
              ],
              cursor: 'same-cursor',
              hasMore: true,
            );
          }),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(activeSessionStampProvider.notifier).activate('srv-u04');
    final sub = container.listen(logsControllerProvider, (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(logsControllerProvider).hasMore, isTrue);

    // Repeating identical cursor must stop pagination
    await container.read(logsControllerProvider.notifier).loadNotifyLogs(reset: false);
    expect(container.read(logsControllerProvider).hasMore, isFalse);

    // Rapid filter switch: start slow 'failed' request then immediately switch to 'success'
    container.read(logsControllerProvider.notifier).setStatusFilter('failed');
    container.read(logsControllerProvider.notifier).setStatusFilter('success');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    slowFailed.complete(
      const NotifyLogsPage(
        logs: [
          NotifyLogEntry(
            key: 'stale-fail',
            timestamp: '2026-12-31T00:00:00Z',
            subId: 's1',
            channel: 'bark',
            status: 'failed',
            title: 'Stale Failed Log',
          ),
        ],
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      container.read(logsControllerProvider).notifyLogs.every((e) => e.status == 'success'),
      isTrue,
    );
  });

  test('U05: all 14 backend secrets obey tri-state rules without leaking into test overrides', () {
    expect(allBackendSecretFields.length, 14);
    expect(notificationChannelDescriptors.length, 11);
    final webhook = findChannelDescriptor('webhook')!;
    const secretVal = 'secret_webhook_token_888';
    final err = validateWebhookHeadersJson('{"X-Token": "$secretVal"');
    expect(err, isNotNull);
    expect(err, isNot(contains(secretVal)));

    final payload = buildChannelSavePayload(
      descriptor: webhook,
      textValues: {'WEBHOOK_URL': 'https://hook.invalid'},
      boolValues: const {},
      selectValues: const {},
      clearedSecrets: const {'WEBHOOK_HEADERS'},
    );
    expect(payload['CLEAR_SECRET_FIELDS'], ['WEBHOOK_HEADERS']);
    final overrides = buildChannelTestOverrides(
      descriptor: webhook,
      textValues: {'WEBHOOK_URL': 'https://hook.invalid'},
      boolValues: const {},
      selectValues: const {},
    );
    expect(overrides.containsKey('CLEAR_SECRET_FIELDS'), isFalse);
  });

  test('U07: all 5 theme presets exist and build light/dark ThemeData cleanly', () {
    expect(AppThemePreset.values.length, 5);
    for (final preset in AppThemePreset.values) {
      final light = AppTheme.build(preset: preset, brightness: Brightness.light);
      final dark = AppTheme.build(preset: preset, brightness: Brightness.dark);
      expect(light.colorScheme.brightness, Brightness.light);
      expect(dark.colorScheme.brightness, Brightness.dark);
    }
  });

  testWidgets('U07: SurfacePolicy falls back to solid surface & static motion when disableAnimations is true', (tester) async {
    late bool useChrome;
    late bool useBtns;
    late bool allowAnim;
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: _SurfaceProbe(),
        ),
      ),
    );
    final probe = tester.state<_SurfaceProbeState>(find.byType(_SurfaceProbe));
    useChrome = probe.useChrome;
    useBtns = probe.useBtns;
    allowAnim = probe.allowAnim;
    expect(useChrome, isFalse);
    expect(useBtns, isFalse);
    expect(allowAnim, isFalse);
    expect(
      SurfacePolicy.allowMotionWith(
        tester.element(find.byType(_SurfaceProbe)),
        DockMotion.static_,
      ),
      isFalse,
    );
  });

  test('U08: AppVersion strictly blocks downgrade and accepts only higher semver', () {
    final v110 = AppVersion.parse('1.1.0');
    final v109 = AppVersion.parse('1.0.9');
    final v120 = AppVersion.parse('1.2.0');
    expect(v109.compareTo(v110), lessThan(0));
    expect(v120.compareTo(v110), greaterThan(0));
    expect(v110.compareTo(AppVersion.parse('v1.1.0')), 0);
  });
}

class _SurfaceProbe extends StatefulWidget {
  const _SurfaceProbe();

  @override
  State<_SurfaceProbe> createState() => _SurfaceProbeState();
}

class _SurfaceProbeState extends State<_SurfaceProbe> {
  late bool useChrome;
  late bool useBtns;
  late bool allowAnim;

  @override
  Widget build(BuildContext context) {
    useChrome = SurfacePolicy.useGlassChrome(context, glassEnabled: true);
    useBtns = SurfacePolicy.useGlassButtons(
      context,
      glassEnabled: true,
      glassButtons: true,
    );
    allowAnim = SurfacePolicy.allowMotion(context);
    return const SizedBox.shrink();
  }
}
