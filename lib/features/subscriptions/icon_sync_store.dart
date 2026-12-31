import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/domain/subscription_icon.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/theme_controller.dart';
import '../../data/models/subscription.dart';
import '../../data/repositories/subscription_repository.dart';

class IconFlushSummary {
  const IconFlushSummary({
    this.applied = 0,
    this.conflicts = 0,
    this.failed = 0,
  });

  final int applied;
  final int conflicts;
  final int failed;

  bool get hasPendingLeft => conflicts > 0 || failed > 0;
}

class PendingIconMutation {
  const PendingIconMutation({
    required this.subscriptionId,
    required this.expectedRevision,
    required this.mutationId,
    required this.icon,
    required this.createdAtMs,
  });

  final String subscriptionId;
  final int expectedRevision;
  final String mutationId;
  final SubscriptionIconPreference icon;
  final int createdAtMs;

  static PendingIconMutation? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final subId = map['subscriptionId'] as String?;
    final mutationId = map['mutationId'] as String?;
    final expRev = (map['expectedRevision'] as num?)?.toInt();
    final createdAtMs = (map['createdAtMs'] as num?)?.toInt() ?? 0;
    final icon = SubscriptionIconPreference.tryParseStrict(map['icon']);
    if (subId == null ||
        subId.isEmpty ||
        mutationId == null ||
        mutationId.isEmpty ||
        expRev == null ||
        expRev < 0 ||
        icon == null) {
      return null;
    }
    return PendingIconMutation(
      subscriptionId: subId,
      expectedRevision: expRev,
      mutationId: mutationId,
      icon: icon,
      createdAtMs: createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'subscriptionId': subscriptionId,
        'expectedRevision': expectedRevision,
        'mutationId': mutationId,
        'icon': icon.toJson(),
        'createdAtMs': createdAtMs,
      };
}

/// 按 `serverId` 隔离的图标状态与离线待同步队列（仅保存在本机 SharedPreferences）。
class IconSyncStore {
  IconSyncStore([this._prefs]);

  final SharedPreferences? _prefs;
  static const String _keyPrefix = 'substracker.icon_sync.v1.';
  final Map<String, Map<String, SubscriptionIconState>> _memConfirmed = {};
  final Map<String, Map<String, PendingIconMutation>> _memPending = {};
  final Map<String, Map<String, SubscriptionIconPreference>> _memLocal = {};

  static String newMutationId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  String _storageKey(String serverId) =>
      '$_keyPrefix${serverId.length}:$serverId';

  void _ensureLoaded(String serverId) {
    if (_memConfirmed.containsKey(serverId)) return;
    final confirmed = <String, SubscriptionIconState>{};
    final pending = <String, PendingIconMutation>{};
    final local = <String, SubscriptionIconPreference>{};
    final raw = _prefs?.getString(_storageKey(serverId));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final cMap = decoded['confirmed'];
          if (cMap is Map) {
            for (final e in cMap.entries) {
              final st = SubscriptionIconState.tryParse(e.value);
              if (e.key is String && st != null) confirmed[e.key as String] = st;
            }
          }
          final pMap = decoded['pending'];
          if (pMap is Map) {
            for (final e in pMap.entries) {
              final m = PendingIconMutation.tryParse(e.value);
              if (e.key is String && m != null) pending[e.key as String] = m;
            }
          }
          final lMap = decoded['local'];
          if (lMap is Map) {
            for (final e in lMap.entries) {
              final pref = SubscriptionIconPreference.tryParseLenient(e.value);
              if (e.key is String && pref != null) local[e.key as String] = pref;
            }
          }
        }
      } catch (_) {}
    }
    _memConfirmed[serverId] = confirmed;
    _memPending[serverId] = pending;
    _memLocal[serverId] = local;
  }

  Future<void> _persist(String serverId) async {
    final prefs = _prefs;
    if (prefs == null) return;
    final confirmed = _memConfirmed[serverId] ?? const {};
    final pending = _memPending[serverId] ?? const {};
    final local = _memLocal[serverId] ?? const {};
    final payload = jsonEncode({
      'confirmed': {for (final e in confirmed.entries) e.key: e.value.toJson()},
      'pending': {for (final e in pending.entries) e.key: e.value.toJson()},
      'local': {for (final e in local.entries) e.key: e.value.toJson()},
    });
    await prefs.setString(_storageKey(serverId), payload);
  }

  SubscriptionIconState? getConfirmed(String serverId, String subId) {
    _ensureLoaded(serverId);
    return _memConfirmed[serverId]?[subId];
  }

  PendingIconMutation? getPending(String serverId, String subId) {
    _ensureLoaded(serverId);
    return _memPending[serverId]?[subId];
  }

  SubscriptionIconPreference? getLocalOnly(String serverId, String subId) {
    _ensureLoaded(serverId);
    return _memLocal[serverId]?[subId];
  }

  List<PendingIconMutation> listPending(String serverId) {
    _ensureLoaded(serverId);
    return List.unmodifiable(_memPending[serverId]?.values ?? const []);
  }

  /// 解析当前展示的图标偏好与版本（优先级：离线待同步 -> 较新的服务器状态/缓存 -> 本机兜底 -> auto）。
  SubscriptionIconState effectiveStateFor(
    String? serverId,
    Subscription sub,
  ) {
    final remote = sub.iconState;
    if (serverId == null || serverId.isEmpty) {
      return remote ??
          const SubscriptionIconState(
            revision: 0,
            icon: SubscriptionIconPreference.auto(),
          );
    }
    _ensureLoaded(serverId);
    final pending = _memPending[serverId]?[sub.id];
    if (pending != null) {
      return SubscriptionIconState(
        revision: pending.expectedRevision,
        icon: pending.icon,
      );
    }
    final confirmed = _memConfirmed[serverId]?[sub.id];
    if (remote != null && (confirmed == null || remote.revision >= confirmed.revision)) {
      return remote;
    }
    if (confirmed != null) return confirmed;
    final local = _memLocal[serverId]?[sub.id];
    if (local != null) {
      return SubscriptionIconState(revision: 0, icon: local);
    }
    return const SubscriptionIconState(
      revision: 0,
      icon: SubscriptionIconPreference.auto(),
    );
  }

  ResolvedSubscriptionIcon resolveFor(String? serverId, Subscription sub) {
    final state = effectiveStateFor(serverId, sub);
    return resolveSubscriptionIcon(
      fields: [sub.name, sub.customType, sub.category],
      choice: state.icon,
    );
  }

  Future<void> saveConfirmed(
    String serverId,
    String subId,
    SubscriptionIconState state,
  ) async {
    _ensureLoaded(serverId);
    _memConfirmed[serverId]![subId] = state;
    _memPending[serverId]!.remove(subId);
    _memLocal[serverId]!.remove(subId);
    await _persist(serverId);
  }

  Future<void> saveLocalOnly(
    String serverId,
    String subId,
    SubscriptionIconPreference pref,
  ) async {
    _ensureLoaded(serverId);
    if (pref.isAutoDefault) {
      _memLocal[serverId]!.remove(subId);
    } else {
      _memLocal[serverId]![subId] = pref;
    }
    await _persist(serverId);
  }

  Future<PendingIconMutation> queuePending(
    String serverId, {
    required String subId,
    required int expectedRevision,
    required SubscriptionIconPreference icon,
    String? mutationId,
  }) async {
    _ensureLoaded(serverId);
    final entry = PendingIconMutation(
      subscriptionId: subId,
      expectedRevision: expectedRevision,
      mutationId: mutationId ?? newMutationId(),
      icon: icon,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _memPending[serverId]![subId] = entry;
    await _persist(serverId);
    return entry;
  }

  Future<void> removePending(String serverId, String subId) async {
    _ensureLoaded(serverId);
    _memPending[serverId]!.remove(subId);
    await _persist(serverId);
  }

  Future<void> clearForServer(String serverId) async {
    _memConfirmed.remove(serverId);
    _memPending.remove(serverId);
    _memLocal.remove(serverId);
    await _prefs?.remove(_storageKey(serverId));
  }

  /// 按原始 `mutationId` 与 `expectedRevision` 幂等回放待同步图标变更。
  /// - 成功：写入已确认状态并移除队列；
  /// - 409 冲突：保留队列并计入 `conflicts`，绝不静默覆盖服务器版本；
  /// - 网络/其他错误：保留队列并计入 `failed`。
  Future<IconFlushSummary> flushPending(
    String serverId,
    SubscriptionRepository repo,
  ) async {
    _ensureLoaded(serverId);
    final entries = List<PendingIconMutation>.from(
      _memPending[serverId]?.values ?? const [],
    );
    var applied = 0;
    var conflicts = 0;
    var failed = 0;
    for (final entry in entries) {
      try {
        final saved = await repo.putIcon(
          entry.subscriptionId,
          expectedRevision: entry.expectedRevision,
          mutationId: entry.mutationId,
          icon: entry.icon,
        );
        await saveConfirmed(serverId, entry.subscriptionId, saved);
        applied++;
      } on IconConflictException {
        conflicts++;
      } on ApiException {
        failed++;
      } catch (_) {
        failed++;
      }
    }
    return IconFlushSummary(
      applied: applied,
      conflicts: conflicts,
      failed: failed,
    );
  }
}

/// 递增版本号以触发列表/详情在图标保存或同步后局部重绘。
class IconRevisionTick extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

final iconRevisionTickProvider =
    NotifierProvider<IconRevisionTick, int>(IconRevisionTick.new);

final iconSyncStoreProvider = Provider<IconSyncStore>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPreferencesProvider);
  } catch (_) {
    prefs = null;
  }
  return IconSyncStore(prefs);
});
