import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/auth_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_effects.dart';

class _InMemoryTokenStore implements TokenStore {
  final Map<String, AuthSession> _sessions = {};

  @override
  Future<void> clearSession(String serverId) async => _sessions.remove(serverId);

  @override
  Future<AuthSession?> readSession(String serverId) async => _sessions[serverId];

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
  ) =>
      handler(options);
}

ResponseBody _jsonBody(Object data, {int statusCode = 200}) =>
    ResponseBody.fromString(
      jsonEncode(data),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

AuthSession _session(int days, {String token = 'fixture'}) => AuthSession(
      token: token,
      expiresAt: DateTime.now().toUtc().add(Duration(days: days)),
      expiresInSeconds: days * 86400,
    );

void main() {
  test('delayed refresh after logout never recreates cleared session', () async {
    final store = _InMemoryTokenStore();
    await store.saveSession('s', _session(1));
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

    final req = client.refreshNow();
    await started.future.timeout(const Duration(seconds: 2));
    await AuthRepository().logout(client);
    await store.clearSession('s');
    expect(await store.readSession('s'), isNull);

    pending.complete(
      _jsonBody({
        'success': true,
        'token': 'stale-refreshed-token',
        'expiresInSeconds': 2592000,
      }),
    );
    await req;
    expect(await store.readSession('s'), isNull);
  });

  test('late 401 from pre-rotation request never wipes rotated session', () async {
    final store = _InMemoryTokenStore();
    await store.saveSession('s', _session(30, token: 'old-token'));
    final pending401 = Completer<ResponseBody>();
    final started = Completer<void>();
    var unauthorizedCalled = false;

    final client = ApiClient(
      serverId: 's',
      baseUrl: 'https://example.invalid',
      tokenStore: store,
      onUnauthorized: (_) async => unauthorizedCalled = true,
      httpClientAdapter: _MockAdapter((o) async {
        if (o.path == '/api/config') {
          started.complete();
          return pending401.future;
        }
        return _jsonBody({'success': true});
      }),
    );

    final reqFuture = client.get('/api/config').catchError((_) => null);
    await started.future.timeout(const Duration(seconds: 2));

    await client.commitRotatedSession(_session(30, token: 'new-rotated-token'));
    pending401.complete(_jsonBody({'success': false, 'message': 'unauthorized'}, statusCode: 401));
    await reqFuture;

    expect(unauthorizedCalled, isFalse);
    expect((await store.readSession('s'))?.token, 'new-rotated-token');
  });

  test('late bootstrap response from A cannot replace active server B data', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = _InMemoryTokenStore();
    final storage = ServerStorage(prefs: prefs, tokenStore: store);
    final events = <SessionEffectEvent>[];

    ServerProfile profile(String id) => ServerProfile(
          id: id,
          name: id,
          baseUrl: 'https://$id.invalid',
          username: 'test',
        );

    for (final id in ['A', 'B']) {
      await storage.upsertProfile(profile(id));
      await store.saveSession(id, _session(30, token: 'tok-$id'));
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
        sessionEffectsHandlerProvider.overrideWithValue((event) {
          events.add(event);
          return null;
        }),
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
      ],
    );
    addTearDown(container.dispose);

    final bReady = Completer<void>();
    final versions = <String>[];
    container.listen(bootstrapControllerProvider, (_, v) {
      if (v.data != null) versions.add(v.data!.version);
      if (v.data?.version == 'B' && !bReady.isCompleted) bReady.complete();
    }, fireImmediately: true);

    await startA.future.timeout(const Duration(seconds: 3));
    await container.read(authControllerProvider.notifier).switchServer(profile('B'));
    await bReady.future.timeout(const Duration(seconds: 3));

    pendingA.complete(data('A'));
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(container.read(authControllerProvider).activeProfile?.id, 'B');
    expect(container.read(bootstrapControllerProvider).data?.version, 'B');
    expect(versions, isNot(contains('A')));
    expect(
      events.where((e) => e.kind == SessionEventKind.refreshedBootstrap && e.bootstrap?.version == 'A'),
      isEmpty,
    );
  });
}
