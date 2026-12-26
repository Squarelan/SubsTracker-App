import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/app_update.dart';
import 'package:substracker_app/core/domain/local_reminder_scheduler.dart';
import 'package:substracker_app/core/domain/widget_snapshot.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/auth_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/update/update_service.dart';

import 'package:substracker_app/features/widgets/widget_sync_service.dart';

class _FakeWidgets extends WidgetSyncService {
  @override
  Future<bool> sync(WidgetSnapshot snapshot) async => true;
}

class _InMemoryTokenStore implements TokenStore {
  final Map<String, AuthSession> _sessions = {};

  @override
  Future<void> clearSession(String serverId) async =>
      _sessions.remove(serverId);

  @override
  Future<AuthSession?> readSession(String serverId) async =>
      _sessions[serverId];

  @override
  Future<void> saveSession(String serverId, AuthSession session) async =>
      _sessions[serverId] = session;
}

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

ResponseBody _jsonBody(Object data, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

AuthSession session(int days) => AuthSession(
  token: 'fixture',
  expiresAt: DateTime.now().toUtc().add(Duration(days: days)),
  expiresInSeconds: days * 86400,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final expiry = DateTime.utc(2026, 12, 10, 8);
  List<ScheduledLocalReminder> plan(
    ReminderRule rule,
    List<String> slots,
    DateTime now,
  ) => buildLocalReminderPlan(
    subscriptions: [
      Subscription(
        id: "a",
        name: "a",
        expiryDate: expiry.toIso8601String(),
        reminderRules: [rule],
      ),
    ],
    notificationHours: slots,
    timezone: "UTC",
    now: now,
  );

  test('once on the expiry date emits one reminder even with two slots', () {
    final p = plan(
      const ReminderRule(
        id: 'r',
        type: 'on_expiry',
        unit: 'days',
        value: 0,
        repeatInWindow: 'once',
      ),
      ['09:00', '18:00'],
      expiry,
    );
    expect(p.length, 1);
  });

  test('24h reminders still have a future occurrence two days overdue', () {
    final p = plan(
      const ReminderRule(
        id: 'r',
        type: 'after_expiry',
        unit: 'days',
        value: 0,
        repeatInterval: 24,
      ),
      ['09:00'],
      expiry.add(const Duration(days: 2)),
    );
    expect(p, isNotEmpty);
  });

  test('a delayed refresh must not recreate a cleared session', () async {
    final store = _InMemoryTokenStore();
    await store.saveSession("s", session(1));
    final pending = Completer<ResponseBody>();
    final started = Completer<void>();
    final client = ApiClient(
      serverId: 's',
      baseUrl: 'https://example.invalid',
      tokenStore: store,
      httpClientAdapter: _MockAdapter((o) async {
        if (o.path == '/api/auth/refresh') {
          started.complete();
          return pending.future;
        }
        return _jsonBody({'success': true});
      }),
    );
    final request = client.refreshNow();
    await started.future.timeout(const Duration(seconds: 2));
    await AuthRepository().logout(client);
    await store.clearSession('s');
    expect(await store.readSession('s'), isNull);
    pending.complete(
      _jsonBody({
        'success': true,
        'token': 'fixture2',
        'expiresInSeconds': 2592000,
      }),
    );
    await request;
    expect(await store.readSession('s'), isNull);
  });

  test(
    'a late response from A cannot replace the active server B data',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = _InMemoryTokenStore();
      final storage = ServerStorage(prefs: prefs, tokenStore: store);
      ServerProfile profile(String id) => ServerProfile(
        id: id,
        name: id,
        baseUrl: 'https://$id.invalid',
        username: 'test',
      );
      for (final id in ['A', 'B']) {
        await storage.upsertProfile(profile(id));
        await store.saveSession(id, session(30));
      }
      await storage.setActiveServerId('A');
      final pendingA = Completer<ResponseBody>();
      final startA = Completer<void>();
      ResponseBody data(String id) => _jsonBody({
        'success': true,
        'data': {'version': id, 'timezone': 'UTC', 'subscriptions': []},
      });
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          tokenStoreProvider.overrideWithValue(store),
          apiClientProvider.overrideWith((ref) {
            final id = ref.watch(
              authControllerProvider.select((s) => s.activeProfile?.id),
            );
            if (id == null) return null;
            return ApiClient(
              serverId: id,
              baseUrl: 'https://$id.invalid',
              tokenStore: store,
              httpClientAdapter: _MockAdapter((o) async {
                if (o.path == '/api/mobile/bootstrap' && id == 'A') {
                  if (!startA.isCompleted) startA.complete();
                  return pendingA.future;
                }
                return data(id);
              }),
            );
          }),
          dashboardRepositoryProvider.overrideWithValue(null),
          widgetSyncServiceProvider.overrideWithValue(_FakeWidgets()),
        ],
      );
      addTearDown(container.dispose);
      final bReady = Completer<void>();
      final events = <String>[];
      container.listen(bootstrapControllerProvider, (_, v) {
        if (v.data != null) events.add(v.data!.version);
        if (v.data?.version == 'B' && !bReady.isCompleted) bReady.complete();
      }, fireImmediately: true);
      await startA.future.timeout(const Duration(seconds: 3));
      await container
          .read(authControllerProvider.notifier)
          .switchServer(profile('B'));
      await bReady.future.timeout(const Duration(seconds: 3));
      pendingA.complete(data('A'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(container.read(authControllerProvider).activeProfile?.id, 'B');
      expect(
        container.read(bootstrapControllerProvider).data?.version,
        'B',
        reason: 'bootstrap versions: $events',
      );
    },
  );

  test('cancel during checksum retrieval must abort the download', () async {
    final dir = await Directory.systemTemp.createTemp('subs-review-');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    const pkg = ReleaseAsset(
      name: 'sample.apk',
      downloadUrl: 'https://example.invalid/sample.apk',
      sizeBytes: 3,
    );
    const sums = ReleaseAsset(
      name: 'SHA256SUMS.txt',
      downloadUrl: 'https://example.invalid/SHA256SUMS.txt',
      sizeBytes: 80,
    );
    final token = CancelToken();
    final dio = Dio()
      ..httpClientAdapter = _MockAdapter((o) async {
        if (o.path.endsWith('txt')) {
          token.cancel('user_cancelled');
          throw token.cancelError!;
        }
        return ResponseBody.fromBytes(
          [1, 2, 3],
          200,
          headers: {
            Headers.contentLengthHeader: ['3'],
          },
        );
      });
    final svc = UpdateService(dio: dio, tempDirLoader: () async => dir);
    await expectLater(
      svc.downloadAsset(
        asset: pkg,
        checksumAsset: sums,
        onProgress: (_, _) {},
        cancelToken: token,
      ),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
  });
}
