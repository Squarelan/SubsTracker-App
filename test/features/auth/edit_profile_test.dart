import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/auth_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';

class _InMemoryTokenStore implements TokenStore {
  final Map<String, AuthSession> sessions = {};

  @override
  Future<void> clearSession(String serverId) async => sessions.remove(serverId);

  @override
  Future<AuthSession?> readSession(String serverId) async => sessions[serverId];

  @override
  Future<void> saveSession(String serverId, AuthSession session) async {
    sessions[serverId] = session;
  }
}

class _FakeAuthRepo extends AuthRepository {
  int loginCalls = 0;
  String? failWith;
  String? lastBaseUrl;
  String? lastUsername;

  @override
  Future<AuthSession> login({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    loginCalls++;
    lastBaseUrl = baseUrl;
    lastUsername = username;
    if (failWith != null) throw Exception(failWith);
    return AuthSession(
      token: 'tok-$username-$loginCalls',
      expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
      expiresInSeconds: 30 * 86400,
    );
  }
}

void main() {
  test('editProfile K04 validates URLs, skips login on alias-only, and isolates identity edits',
      () async {
    final srvA = const ServerProfile(
      id: 'srv-a',
      name: 'Home',
      baseUrl: 'https://a.example',
      username: 'alice',
    );
    final srvB = const ServerProfile(
      id: 'srv-b',
      name: 'Work',
      baseUrl: 'https://b.example',
      username: 'bob',
    );
    SharedPreferences.setMockInitialValues({
      'subs_active_server_id_v1': 'srv-a',
      'subs_server_profiles_v1': jsonEncode([srvA.toJson(), srvB.toJson()]),
      'cache_dashboard_v2_srv-b': '{"timezone":"Asia/Shanghai"}',
    });
    final prefs = await SharedPreferences.getInstance();
    final tokens = _InMemoryTokenStore()
      ..sessions['srv-a'] = AuthSession(
        token: 'tok-a',
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
        expiresInSeconds: 30 * 86400,
      )
      ..sessions['srv-b'] = AuthSession(
        token: 'tok-b',
        expiresAt: DateTime.now().toUtc().add(const Duration(days: 30)),
        expiresInSeconds: 30 * 86400,
      );
    final repo = _FakeAuthRepo();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenStoreProvider.overrideWithValue(tokens),
        authRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    container.read(authControllerProvider);
    await Future<void>.delayed(Duration.zero);

    final authCtrl = container.read(authControllerProvider.notifier);

    // 1. Alias-only edit: zero network calls, preserves ID & session
    final aliasErr = await authCtrl.editProfile(
      srvA,
      alias: 'Home Renamed',
      baseUrl: srvA.baseUrl,
      username: srvA.username,
      password: '',
    );
    expect(aliasErr, isNull);
    expect(repo.loginCalls, 0);
    expect(container.read(authControllerProvider).activeProfile?.id, 'srv-a');
    expect(
      container.read(authControllerProvider).activeProfile?.name,
      'Home Renamed',
    );

    // 2. Reject embedded credentials, query, fragment, duplicate target
    for (final badUrl in [
      'https://user:pass@new.example',
      'https://new.example?foo=1',
      'https://new.example#hash',
      'https://b.example',
    ]) {
      final err = await authCtrl.editProfile(
        container.read(authControllerProvider).activeProfile!,
        alias: 'Bad',
        baseUrl: badUrl,
        username: badUrl == 'https://b.example' ? 'bob' : 'alice',
        password: 'secret',
      );
      expect(err, isNotNull, reason: 'Expected rejection for $badUrl');
    }
    expect(repo.loginCalls, 0);

    // 3. Identity edit with wrong password leaves original untouched
    repo.failWith = '401';
    final failErr = await authCtrl.editProfile(
      srvB,
      alias: 'Work 2',
      baseUrl: 'https://b2.example',
      username: 'bob2',
      password: 'wrong',
    );
    expect(failErr, isNotNull);
    expect(repo.loginCalls, 1);
    expect(
      container.read(authControllerProvider).profiles.any((p) => p.id == 'srv-b'),
      isTrue,
    );
    expect(container.read(authControllerProvider).activeProfile?.id, 'srv-a');

    // 4. Editing INACTIVE server B with valid password rotates ID & clears cache WITHOUT hijacking active server A
    repo.failWith = null;
    final okErr = await authCtrl.editProfile(
      srvB,
      alias: 'Work 2',
      baseUrl: 'https://b2.example',
      username: 'bob2',
      password: 'valid',
    );
    expect(okErr, isNull);
    expect(repo.loginCalls, 2);
    expect(container.read(authControllerProvider).activeProfile?.id, 'srv-a');
    final profilesAfter = container.read(authControllerProvider).profiles;
    expect(profilesAfter.any((p) => p.id == 'srv-b'), isFalse);
    final newB = profilesAfter.firstWhere((p) => p.baseUrl == 'https://b2.example');
    expect(newB.id, isNot('srv-b'));
    expect(tokens.sessions['srv-b'], isNull);
    expect(tokens.sessions[newB.id], isNotNull);
    expect(prefs.getString('cache_dashboard_v2_srv-b'), isNull);
  });
}
