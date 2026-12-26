import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';

class _MemTokenStore implements TokenStore {
  final Map<String, AuthSession> sessions = {};

  @override
  Future<void> clearSession(String serverId) async => sessions.remove(serverId);

  @override
  Future<AuthSession?> readSession(String serverId) async => sessions[serverId];

  @override
  Future<void> saveSession(String serverId, AuthSession session) async =>
      sessions[serverId] = session;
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

ResponseBody _json(Object body, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  test('updateConfig persists rotated Bearer token, testChannel & importBackup send expected payloads',
      () async {
    final store = _MemTokenStore();
    await store.saveSession(
      's1',
      AuthSession(
        token: 'old-jwt',
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
        expiresInSeconds: 2592000,
      ),
    );

    final recorded = <String, Object?>{};
    final client = ApiClient(
      serverId: 's1',
      baseUrl: 'https://sub.example.com',
      tokenStore: store,
      httpClientAdapter: _MockAdapter((options) async {
        recorded[options.path] = options.data;
        if (options.path == '/api/config') {
          return _json({
            'success': true,
            'token': 'rotated-jwt',
            'expiresAt': '2027-01-26T00:00:00.000Z',
            'expiresInSeconds': 2592000,
          });
        }
        if (options.path == '/api/test-notification') {
          return _json({'success': true, 'message': 'Bark 通知发送成功'});
        }
        if (options.path == '/api/restore') {
          return _json({
            'success': true,
            'message': '恢复完成',
            'stats': {
              'subscriptions': 3,
              'reminderRules': 10,
              'categories': 2,
              'configRestored': true,
              'secretsApplied': false,
            },
          });
        }
        return _json({'success': false}, status: 404);
      }),
    );

    final repo = ConfigRepository(client);
    final updateRes = await repo.updateConfig({'ADMIN_PASSWORD': 'new-password'});
    expect(updateRes.rotatedSession?.token, 'rotated-jwt');
    expect((await store.readSession('s1'))?.token, 'rotated-jwt');

    final msg = await repo.testChannel('bark', {'BARK_DEEPLINK_ENABLED': true});
    expect(msg, 'Bark 通知发送成功');
    expect(recorded['/api/test-notification'], {
      'type': 'bark',
      'BARK_DEEPLINK_ENABLED': true,
    });

    final restoreRes = await repo.importBackup(
      backup: {'format': 'substracker-backup', 'subscriptions': []},
      mode: 'merge',
      includeSecrets: false,
    );
    expect(restoreRes.subscriptions, 3);
    expect(restoreRes.reminderRules, 10);
    expect(recorded['/api/restore'], {
      'backup': {'format': 'substracker-backup', 'subscriptions': []},
      'mode': 'merge',
      'includeSecrets': false,
    });
  });
}
