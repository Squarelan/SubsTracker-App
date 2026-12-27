import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/settings/channel_descriptors.dart';
import 'package:substracker_app/features/settings/channel_detail_screen.dart';
import 'package:substracker_app/features/settings/channels_list_screen.dart';
import 'package:substracker_app/features/settings/widgets/channel_field.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _RecordingConfigRepo extends ConfigRepository {
  _RecordingConfigRepo() : super(_FakeApiClient());
  final List<Map<String, dynamic>> saved = [];
  final List<(String, Map<String, dynamic>)> tested = [];

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    saved.add(Map<String, dynamic>.from(payload));
    return const ConfigUpdateResult(success: true);
  }

  @override
  Future<String> testChannel(
    String type, [
    Map<String, dynamic>? overrides,
  ]) async {
    tested.add((type, Map<String, dynamic>.from(overrides ?? const {})));
    return '模拟测试已发送';
  }
}

class _FixedBootstrap extends BootstrapController {
  _FixedBootstrap(this._data);
  final BootstrapData _data;

  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);

  @override
  Future<void> refresh() async {}
}

void main() {
  test('all 11 channels and 32 fields match contract', () {
    expect(notificationChannelDescriptors.length, 11);
    final totalFields = notificationChannelDescriptors
        .fold<int>(0, (sum, d) => sum + d.fields.length);
    expect(totalFields, 32);
    expect(allBackendSecretFields.length, 14);
  });

  test('3-state secret payload omits blank, replaces value, clears explicitly', () {
    final bark = findChannelDescriptor('bark')!;

    final blankSave = buildChannelSavePayload(
      descriptor: bark,
      textValues: {'BARK_SERVER': 'https://api.day.app', 'BARK_DEVICE_KEY': ''},
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
      clearedSecrets: const {},
    );
    expect(blankSave.containsKey('BARK_DEVICE_KEY'), isFalse);
    expect(blankSave.containsKey('CLEAR_SECRET_FIELDS'), isFalse);

    final replaceSave = buildChannelSavePayload(
      descriptor: bark,
      textValues: {
        'BARK_SERVER': 'https://api.day.app',
        'BARK_DEVICE_KEY': 'new-key',
      },
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
      clearedSecrets: {'BARK_DEVICE_KEY'},
    );
    expect(replaceSave['BARK_DEVICE_KEY'], 'new-key');
    expect(replaceSave.containsKey('CLEAR_SECRET_FIELDS'), isFalse);

    final clearSave = buildChannelSavePayload(
      descriptor: bark,
      textValues: {'BARK_SERVER': 'https://api.day.app', 'BARK_DEVICE_KEY': ''},
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
      clearedSecrets: {'BARK_DEVICE_KEY'},
    );
    expect(clearSave.containsKey('BARK_DEVICE_KEY'), isFalse);
    expect(clearSave['CLEAR_SECRET_FIELDS'], ['BARK_DEVICE_KEY']);

    final testOverrides = buildChannelTestOverrides(
      descriptor: bark,
      textValues: {'BARK_SERVER': 'https://api.day.app', 'BARK_DEVICE_KEY': ''},
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
    );
    expect(testOverrides.containsKey('CLEAR_SECRET_FIELDS'), isFalse);
  });

  test('toggleChannelIdPreservingUnknown preserves unknown server channel ids', () {
    final result = toggleChannelIdPreservingUnknown(
      ['bark', 'future_channel_x'],
      'bark',
      false,
    );
    expect(result, ['future_channel_x']);
    expect(
      toggleChannelIdPreservingUnknown(result, 'telegram', true),
      ['future_channel_x', 'telegram'],
    );
  });

  test('validateWebhookHeadersJson reports syntax error without echoing secret', () {
    const secretValue = 'super-secret-bearer-token-999';
    final err = validateWebhookHeadersJson('{"Authorization": "$secretValue"');
    expect(err, isNotNull);
    expect(err!.contains(secretValue), isFalse);
    expect(validateWebhookHeadersJson('{"X-Test": "ok"}'), isNull);
    expect(validateWebhookHeadersJson('["not-an-object"]'), isNotNull);
  });

  testWidgets('all 11 channels (C01-C11) round-trip test, save, reload blank-preserve and explicit clear',
      (tester) async {
    SharedPreferences.setMockInitialValues({'subs_glass_enabled': false});
    final prefs = await SharedPreferences.getInstance();

    for (final desc in notificationChannelDescriptors) {
      final repo = _RecordingConfigRepo();
      final configuredMap = <String, dynamic>{
        'ENABLED_NOTIFIERS': [desc.id],
        for (final sk in desc.secretKeys) '${sk}_CONFIGURED': true,
      };
      final data = BootstrapData(
        version: '3.1.0',
        serverTime: '2026-12-27T00:00:00Z',
        timezone: 'Asia/Shanghai',
        config: SafeConfig(configuredMap),
        categories: const [],
        subscriptions: const [],
      );

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            configRepositoryProvider.overrideWithValue(repo),
            bootstrapControllerProvider
                .overrideWith(() => _FixedBootstrap(data)),
          ],
          child: MaterialApp(
            theme: AppTheme.build(
              preset: AppThemePreset.vercelBlack,
              brightness: Brightness.dark,
            ),
            home: ChannelDetailScreen(channelId: desc.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify all descriptor field keys exist
      for (final f in desc.fields) {
        expect(
          find.byKey(Key('field_${f.key}')),
          findsOneWidget,
          reason: '${desc.id} missing field_${f.key}',
        );
      }

      // Test notification: asks confirmation, sends draft overrides, NO write & NO CLEAR_SECRET_FIELDS
      await tester.tap(find.byKey(const Key('channel_test_button')));
      await tester.pumpAndSettle();
      expect(find.text('发送测试通知'), findsOneWidget);
      await tester.tap(find.text('发送测试'));
      await tester.pumpAndSettle();
      expect(repo.tested.length, 1, reason: '${desc.id} test not triggered');
      expect(repo.tested.first.$1, desc.id);
      expect(
        repo.tested.first.$2.containsKey('CLEAR_SECRET_FIELDS'),
        isFalse,
        reason: '${desc.id} test must omit CLEAR_SECRET_FIELDS',
      );
      expect(repo.saved, isEmpty, reason: '${desc.id} test must not save');

      // Blank save preserves existing secrets (omits secret keys & CLEAR_SECRET_FIELDS)
      await tester.tap(find.byKey(const Key('channel_save_button')));
      await tester.pumpAndSettle();
      expect(repo.saved.length, 1, reason: '${desc.id} save not triggered');
      for (final sk in desc.secretKeys) {
        expect(
          repo.saved.last.containsKey(sk),
          isFalse,
          reason: '${desc.id} blank save leaked $sk',
        );
      }
      expect(repo.saved.last.containsKey('CLEAR_SECRET_FIELDS'), isFalse);

      // Explicit clear on first secret sends ONLY that key in CLEAR_SECRET_FIELDS
      if (desc.secretKeys.isNotEmpty) {
        final targetSecret = desc.secretKeys.first;
        final clearFinder = find.byKey(Key('clear_$targetSecret'));
        await tester.ensureVisible(clearFinder);
        await tester.tap(clearFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('channel_save_button')));
        await tester.pumpAndSettle();
        expect(
          repo.saved.last['CLEAR_SECRET_FIELDS'],
          [targetSecret],
          reason: '${desc.id} clear did not send $targetSecret',
        );
      }
    }
  });
}
