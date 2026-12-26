import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/auth_repository.dart';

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

void main() {
  test('AuthRepository.login sends X-Auth-Mode: bearer and parses session',
      () async {
    RequestOptions? captured;
    final repo = AuthRepository(
      httpClientAdapter: _MockAdapter((options) async {
        captured = options;
        return _jsonBody({
          'success': true,
          'token': 'jwt-abc',
          'expiresAt': '2027-01-25T00:00:00.000Z',
          'expiresInSeconds': 2592000,
        });
      }),
    );

    final session = await repo.login(
      baseUrl: 'https://sub.example.com/',
      username: 'admin',
      password: 'secret',
    );
    expect(captured?.headers['X-Auth-Mode'], 'bearer');
    expect(captured?.path, '/api/login');
    expect(session.token, 'jwt-abc');
    expect(session.expiresInSeconds, 2592000);
  });

  test('ApiClient injects Bearer token, refreshes <15d TTL once, and handles 401',
      () async {
    final store = _InMemoryTokenStore();
    await store.saveSession(
      'srv-1',
      AuthSession(
        token: 'expiring-token',
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 10)),
        expiresInSeconds: 10 * 86400,
      ),
    );

    var refreshCalls = 0;
    final authHeaders = <String?>[];
    String? unauthorizedServer;

    final client = ApiClient(
      serverId: 'srv-1',
      baseUrl: 'https://sub.example.com',
      tokenStore: store,
      onUnauthorized: (id) async => unauthorizedServer = id,
      httpClientAdapter: _MockAdapter((options) async {
        authHeaders.add(options.headers['Authorization'] as String?);
        if (options.path == '/api/auth/refresh') {
          refreshCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return _jsonBody({
            'success': true,
            'token': 'fresh-token',
            'expiresAt':
                DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String(),
            'expiresInSeconds': 2592000,
          });
        }
        if (options.path == '/api/mobile/bootstrap') {
          return _jsonBody({
            'success': true,
            'data': {
              'version': '3.0.0',
              'serverTime': '2026-12-26T16:00:00.000Z',
              'timezone': 'Asia/Shanghai',
              'config': {
                'TIMEZONE': 'Asia/Shanghai',
                'TG_BOT_TOKEN': '',
                'TG_BOT_TOKEN_CONFIGURED': true,
                'BARK_DEEPLINK_ENABLED': true,
              },
              'categories': ['云服务'],
              'subscriptions': [
                {
                  'id': 'sub-1',
                  'name': 'iCloud+',
                  'expiryDate': '2027-01-10T00:00:00.000Z',
                  'amount': 21,
                  'currency': 'CNY',
                  'isActive': true,
                }
              ],
            },
          });
        }
        return _jsonBody({'success': false, 'message': '未授权'}, statusCode: 401);
      }),
    );

    final responses = await Future.wait([
      client.get('/api/mobile/bootstrap'),
      client.get('/api/mobile/bootstrap'),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(refreshCalls, 1);
    expect(authHeaders.first, 'Bearer expiring-token');
    expect((await store.readSession('srv-1'))?.token, 'fresh-token');

    final bootstrap = BootstrapData.fromJson(
      Map<String, dynamic>.from((responses.first as Map)['data'] as Map),
    );
    expect(bootstrap.version, '3.0.0');
    expect(bootstrap.config.isSecretConfigured('TG_BOT_TOKEN'), isTrue);
    expect(bootstrap.config.barkDeeplinkEnabled, isTrue);
    expect(bootstrap.subscriptions.single.name, 'iCloud+');

    await expectLater(
      client.get('/api/config'),
      throwsA(isA<ApiException>().having((e) => e.isUnauthorized, '401', isTrue)),
    );
    expect(unauthorizedServer, 'srv-1');
    expect(await store.readSession('srv-1'), isNull);
  });
}
