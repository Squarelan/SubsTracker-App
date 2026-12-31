import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/bootstrap_data.dart';
import '../../data/models/dashboard_stats.dart';
import '../theme/theme_controller.dart';

class CachedSnapshot<T> {
  const CachedSnapshot({required this.data, required this.savedAt});

  final T data;
  final DateTime savedAt;
}

class SnapshotCache {
  SnapshotCache(this._prefs);

  final SharedPreferences _prefs;

  String _bootstrapKey(String serverId) => 'cache_bootstrap_$serverId';
  String _bootstrapTsKey(String serverId) => 'cache_bootstrap_ts_$serverId';
  String _legacyDashboardKey(String serverId) => 'cache_dashboard_$serverId';
  String _legacyDashboardTsKey(String serverId) => 'cache_dashboard_ts_$serverId';
  String _dashboardKey(String serverId) => 'cache_dashboard_v2_$serverId';
  String _dashboardTsKey(String serverId) => 'cache_dashboard_ts_v2_$serverId';

  CachedSnapshot<BootstrapData>? loadBootstrap(String serverId) {
    final raw = _prefs.getString(_bootstrapKey(serverId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final tsRaw = _prefs.getString(_bootstrapTsKey(serverId));
      final savedAt =
          tsRaw != null ? (DateTime.tryParse(tsRaw) ?? DateTime.now()) : DateTime.now();
      return CachedSnapshot(
        data: BootstrapData.fromJson(Map<String, dynamic>.from(decoded)),
        savedAt: savedAt,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveBootstrap(String serverId, BootstrapData data) async {
    await _prefs.setString(_bootstrapKey(serverId), jsonEncode(data.toJson()));
    await _prefs.setString(
      _bootstrapTsKey(serverId),
      DateTime.now().toUtc().toIso8601String(),
    );
  }

  CachedSnapshot<DashboardStats>? loadDashboard(String serverId) {
    final raw = _prefs.getString(_dashboardKey(serverId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final tsRaw = _prefs.getString(_dashboardTsKey(serverId));
      final savedAt =
          tsRaw != null ? (DateTime.tryParse(tsRaw) ?? DateTime.now()) : DateTime.now();
      return CachedSnapshot(
        data: DashboardStats.fromJson(Map<String, dynamic>.from(decoded)),
        savedAt: savedAt,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveDashboard(String serverId, DashboardStats stats) async {
    await _prefs.setString(_dashboardKey(serverId), jsonEncode(stats.toJson()));
    await _prefs.setString(
      _dashboardTsKey(serverId),
      DateTime.now().toUtc().toIso8601String(),
    );
  }

  Future<void> clearForServer(String serverId) async {
    await _prefs.remove(_bootstrapKey(serverId));
    await _prefs.remove(_bootstrapTsKey(serverId));
    await _prefs.remove(_legacyDashboardKey(serverId));
    await _prefs.remove(_legacyDashboardTsKey(serverId));
    await _prefs.remove(_dashboardKey(serverId));
    await _prefs.remove(_dashboardTsKey(serverId));
  }
}

final snapshotCacheProvider = Provider<SnapshotCache>((ref) {
  return SnapshotCache(ref.watch(sharedPreferencesProvider));
});
