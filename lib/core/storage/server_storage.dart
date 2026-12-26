import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/server_profile.dart';
import '../theme/theme_controller.dart';

const _kProfilesKey = 'subs_server_profiles_v1';
const _kActiveServerIdKey = 'subs_active_server_id_v1';

/// 可测试的 Token 存储抽象。
abstract class TokenStore {
  Future<AuthSession?> readSession(String serverId);
  Future<void> saveSession(String serverId, AuthSession session);
  Future<void> clearSession(String serverId);
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _tokenKey(String serverId) => 'token_$serverId';
  String _expiresKey(String serverId) => 'expires_$serverId';

  @override
  Future<AuthSession?> readSession(String serverId) async {
    final token = await _storage.read(key: _tokenKey(serverId));
    if (token == null || token.isEmpty) return null;
    final expRaw = await _storage.read(key: _expiresKey(serverId));
    final expiresAt = expRaw != null
        ? (DateTime.tryParse(expRaw)?.toUtc() ??
            DateTime.now().toUtc().add(const Duration(days: 30)))
        : DateTime.now().toUtc().add(const Duration(days: 30));
    final ttl = expiresAt.difference(DateTime.now().toUtc()).inSeconds;
    return AuthSession(
      token: token,
      expiresAt: expiresAt,
      expiresInSeconds: ttl > 0 ? ttl : 0,
    );
  }

  @override
  Future<void> saveSession(String serverId, AuthSession session) async {
    await _storage.write(key: _tokenKey(serverId), value: session.token);
    await _storage.write(
      key: _expiresKey(serverId),
      value: session.expiresAt.toUtc().toIso8601String(),
    );
  }

  @override
  Future<void> clearSession(String serverId) async {
    await _storage.delete(key: _tokenKey(serverId));
    await _storage.delete(key: _expiresKey(serverId));
  }
}

class ServerStorage {
  ServerStorage({
    required this._prefs,
    required this._tokenStore,
  });

  final SharedPreferences _prefs;
  final TokenStore _tokenStore;

  List<ServerProfile> loadProfiles() {
    final raw = _prefs.getString(_kProfilesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => ServerProfile.fromJson(Map<String, dynamic>.from(e)))
          .where((p) => p.id.isNotEmpty && p.baseUrl.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveProfiles(List<ServerProfile> profiles) async {
    await _prefs.setString(
      _kProfilesKey,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
  }

  String? getActiveServerId() => _prefs.getString(_kActiveServerIdKey);

  Future<void> setActiveServerId(String? serverId) async {
    if (serverId == null || serverId.isEmpty) {
      await _prefs.remove(_kActiveServerIdKey);
    } else {
      await _prefs.setString(_kActiveServerIdKey, serverId);
    }
  }

  Future<void> upsertProfile(ServerProfile profile) async {
    final list = List<ServerProfile>.from(loadProfiles());
    final idx = list.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      list[idx] = profile;
    } else {
      list.add(profile);
    }
    await saveProfiles(list);
  }

  Future<void> deleteProfile(String serverId) async {
    final list = loadProfiles().where((p) => p.id != serverId).toList();
    await saveProfiles(list);
    await _tokenStore.clearSession(serverId);
    if (getActiveServerId() == serverId) {
      await setActiveServerId(list.isNotEmpty ? list.first.id : null);
    }
  }

  Future<AuthSession?> readSession(String serverId) =>
      _tokenStore.readSession(serverId);

  Future<void> saveSession(String serverId, AuthSession session) =>
      _tokenStore.saveSession(serverId, session);

  Future<void> clearSession(String serverId) =>
      _tokenStore.clearSession(serverId);
}

final tokenStoreProvider = Provider<TokenStore>((ref) {
  return SecureTokenStore();
});

final serverStorageProvider = Provider<ServerStorage>((ref) {
  return ServerStorage(
    prefs: ref.watch(sharedPreferencesProvider),
    tokenStore: ref.watch(tokenStoreProvider),
  );
});
