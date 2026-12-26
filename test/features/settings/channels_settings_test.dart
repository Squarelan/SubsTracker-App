import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/settings/channel_descriptors.dart';
import 'package:substracker_app/features/settings/channel_detail_screen.dart';
import 'package:substracker_app/features/settings/channels_list_screen.dart';

class _NoopTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _NoopAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString('{}', 200);
}

class _FakeBootstrap extends BootstrapController {
  _FakeBootstrap(this._data);
  final BootstrapData _data;
  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);
  @override
  Future<void> refresh() async {}
}

class _FakeConfigRepo extends ConfigRepository {
  _FakeConfigRepo()
      : super(
          ApiClient(
            serverId: 't',
            baseUrl: 'https://example.test',
            tokenStore: _NoopTokenStore(),
            httpClientAdapter: _NoopAdapter(),
          ),
        );

  final List<Map<String, dynamic>> savedPayloads = [];

  @override
  Future<ConfigUpdateResult> updateConfig(Map<String, dynamic> payload) async {
    savedPayloads.add(payload);
    return const ConfigUpdateResult(success: true);
  }
}

void main() {
  test('notificationChannelDescriptors covers all 11 channels and 14 secret fields', () {
    expect(notificationChannelDescriptors.length, 11);
    expect(allBackendSecretFields.length, 14);
  });

  testWidgets('ChannelsListScreen lists all 11 channels and ChannelDetailScreen protects secrets',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fakeConfigRepo = _FakeConfigRepo();

    const data = BootstrapData(
      version: '3.0.0',
      serverTime: '2026-12-26T16:00:00.000Z',
      timezone: 'Asia/Shanghai',
      config: SafeConfig({
        'ENABLED_NOTIFIERS': ['bark'],
        'BARK_SERVER': 'https://api.day.app',
        'BARK_DEVICE_KEY': '',
        'BARK_DEVICE_KEY_CONFIGURED': true,
        'BARK_DEEPLINK_ENABLED': true,
      }),
      categories: [],
      subscriptions: [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bootstrapControllerProvider.overrideWith(() => _FakeBootstrap(data)),
          configRepositoryProvider.overrideWithValue(fakeConfigRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const ChannelsListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('NotifyX'), findsOneWidget);
    expect(find.text('Bark（iOS）'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bootstrapControllerProvider.overrideWith(() => _FakeBootstrap(data)),
          configRepositoryProvider.overrideWithValue(fakeConfigRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const ChannelDetailScreen(channelId: 'bark'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已保存（留空保持不变）'), findsWidgets);
    expect(find.byKey(const Key('field_BARK_DEEPLINK_ENABLED')), findsOneWidget);

    // 留空直接保存：不传 BARK_DEVICE_KEY 且不含 CLEAR_SECRET_FIELDS
    await tester.tap(find.byKey(const Key('channel_save_button')));
    await tester.pumpAndSettle();
    expect(fakeConfigRepo.savedPayloads.last.containsKey('BARK_DEVICE_KEY'), isFalse);
    expect(
      fakeConfigRepo.savedPayloads.last.containsKey('CLEAR_SECRET_FIELDS'),
      isFalse,
    );
    expect(fakeConfigRepo.savedPayloads.last['BARK_DEEPLINK_ENABLED'], isTrue);

    // 显式点击清除此密钥再保存：必须传 CLEAR_SECRET_FIELDS: ['BARK_DEVICE_KEY']
    await tester.tap(find.byKey(const Key('clear_BARK_DEVICE_KEY')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('channel_save_button')));
    await tester.pumpAndSettle();
    expect(
      fakeConfigRepo.savedPayloads.last['CLEAR_SECRET_FIELDS'],
      ['BARK_DEVICE_KEY'],
    );
  });
}
