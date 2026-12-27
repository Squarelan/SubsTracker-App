import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/domain/local_reminder_scheduler.dart';
import '../../core/theme/theme_controller.dart';
import '../../data/models/subscription.dart';

const String kScheduledIdsPrefix = 'subs_scheduled_notif_ids_';
const String kReminderLedgerPrefix = 'subs_reminder_ledger_v1_';
const String kLastReconcileAtKey = 'subs_last_reminder_sync_at';
const String kLastReconcileCountKey = 'subs_last_reminder_sync_count';

/// 提醒投递状态台账（严格区分已排、已推定消费、已取消、失败）。
///
/// 说明：由于应用在后台被系统终止时无法观测操作系统级本地通知的真实送达回执，
/// [consumed] 表示「计划触发时刻已到达且此前状态为 [scheduled]，按计划时间推定已消费」。
/// [failed]、[cancelled] 与尚未到期的 [scheduled] 绝不会被视作已投递。
enum ReminderDeliveryState {
  scheduled,
  consumed,
  cancelled,
  failed;

  static ReminderDeliveryState parse(String? raw) {
    return switch (raw) {
      'consumed' => ReminderDeliveryState.consumed,
      'cancelled' => ReminderDeliveryState.cancelled,
      'failed' => ReminderDeliveryState.failed,
      _ => ReminderDeliveryState.scheduled,
    };
  }
}

class ReminderLedgerEntry {
  const ReminderLedgerEntry({
    required this.id,
    required this.scheduledAtUtc,
    required this.status,
    this.onceKey,
    this.intervalKey,
  });

  final int id;
  final DateTime scheduledAtUtc;

  /// 当为 [ReminderDeliveryState.consumed] 时，代表按触发时刻推定的消费记录（非系统送达回执）。
  final ReminderDeliveryState status;
  final String? onceKey;

  /// 逾期重复规则键（`serverId|subId|ruleId|expiryDate`），用于跨刷新保留最近有效时刻。
  final String? intervalKey;

  ReminderLedgerEntry copyWith({ReminderDeliveryState? status}) =>
      ReminderLedgerEntry(
        id: id,
        scheduledAtUtc: scheduledAtUtc,
        status: status ?? this.status,
        onceKey: onceKey,
        intervalKey: intervalKey,
      );

  factory ReminderLedgerEntry.fromJson(Map<String, dynamic> json) {
    return ReminderLedgerEntry(
      id: (json['id'] as num).toInt(),
      scheduledAtUtc:
          DateTime.parse(json['scheduledAtUtc'] as String).toUtc(),
      status: ReminderDeliveryState.parse(json['status'] as String?),
      onceKey: json['onceKey'] as String?,
      intervalKey: json['intervalKey'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'scheduledAtUtc': scheduledAtUtc.toUtc().toIso8601String(),
        'status': status.name,
        if (onceKey != null) 'onceKey': onceKey,
        if (intervalKey != null) 'intervalKey': intervalKey,
      };
}

/// 平台无关的本地通知执行器接口（测试可注入内存假实现）。
abstract class LocalNotificationGateway {
  int get platformMaxSlots;
  bool get isSupported;
  bool get isEnabled;
  Future<void> setEnabledFlag(bool enabled);
  Future<void> ensureInitialized();
  Future<void> cancelById(int id);
  Future<void> cancelAllPending();
  Future<bool> scheduleReminder(ScheduledLocalReminder reminder);
}

class ReconcileResult {
  const ReconcileResult({
    required this.scheduledCount,
    required this.cancelledCount,
    required this.failedCount,
    required this.skipped,
    this.reason,
  });

  final int scheduledCount;
  final int cancelledCount;
  final int failedCount;
  final bool skipped;
  final String? reason;
}

/// 串行化、按服务器归属的本地提醒对账器：
/// - 所有重排 / 清理 / 关闭操作严格串行执行，杜绝并发混排；
/// - 持久化记录每个 `serverId` 已注册的通知 ID 与投递状态台账；
/// - 严格区分 `scheduled` / `consumed` / `cancelled` / `failed`，
///   确保 `repeatInWindow: 'once'` 刷新或重启后不会重排当天第二个时段，
///   同时避免把未送达、已取消或失败的排程误标为已消费。
class ScheduleReconciler {
  ScheduleReconciler({
    required this._prefs,
    required this._gateway,
    DateTime Function()? nowProvider,
  }) : _now = nowProvider ?? (() => DateTime.now().toUtc());

  final SharedPreferences _prefs;
  final LocalNotificationGateway _gateway;
  final DateTime Function() _now;

  Future<void> _queue = Future<void>.value();
  int _generation = 0;

  String? _activeServerId;
  int _activeEpoch = 0;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final res = await action();
        if (!completer.isCompleted) completer.complete(res);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  String _idsKey(String serverId) => '$kScheduledIdsPrefix$serverId';
  String _ledgerKey(String serverId) => '$kReminderLedgerPrefix$serverId';

  Set<int> _loadOwnedIds(String serverId) {
    final raw = _prefs.getString(_idsKey(serverId));
    if (raw == null || raw.isEmpty) return <int>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <int>{};
      return decoded.whereType<num>().map((e) => e.toInt()).toSet();
    } catch (_) {
      return <int>{};
    }
  }

  Future<void> _saveOwnedIds(String serverId, Set<int> ids) async {
    if (ids.isEmpty) {
      await _prefs.remove(_idsKey(serverId));
    } else {
      await _prefs.setString(_idsKey(serverId), jsonEncode(ids.toList()));
    }
  }

  Map<int, ReminderLedgerEntry> _loadLedger(String serverId) {
    final raw = _prefs.getString(_ledgerKey(serverId));
    if (raw == null || raw.isEmpty) return <int, ReminderLedgerEntry>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <int, ReminderLedgerEntry>{};
      final map = <int, ReminderLedgerEntry>{};
      for (final item in decoded) {
        if (item is Map) {
          final entry =
              ReminderLedgerEntry.fromJson(Map<String, dynamic>.from(item));
          map[entry.id] = entry;
        }
      }
      return map;
    } catch (_) {
      return <int, ReminderLedgerEntry>{};
    }
  }

  Future<void> _saveLedger(
    String serverId,
    Map<int, ReminderLedgerEntry> ledger,
    DateTime nowUtc,
  ) async {
    // 1) 为每条逾期规则仅保留最近一条已推定消费记录（最多 45 天，覆盖最长 720h=30d 间隔）。
    final latestConsumedByInterval = <String, ReminderLedgerEntry>{};
    for (final entry in ledger.values) {
      if (entry.status != ReminderDeliveryState.consumed ||
          entry.intervalKey == null) {
        continue;
      }
      if (nowUtc.difference(entry.scheduledAtUtc).inDays > 45) continue;
      final prev = latestConsumedByInterval[entry.intervalKey!];
      if (prev == null || entry.scheduledAtUtc.isAfter(prev.scheduledAtUtc)) {
        latestConsumedByInterval[entry.intervalKey!] = entry;
      }
    }
    final keepIds = <int>{
      for (final e in latestConsumedByInterval.values) e.id,
    };

    // 2) 常规记录保留未来计划与近 7 天历史，避免台账无限增长。
    final pruned = ledger.values
        .where(
          (e) =>
              e.scheduledAtUtc.isAfter(nowUtc) ||
              nowUtc.difference(e.scheduledAtUtc).inDays <= 7 ||
              keepIds.contains(e.id),
        )
        .map((e) => e.toJson())
        .toList();
    if (pruned.isEmpty) {
      await _prefs.remove(_ledgerKey(serverId));
    } else {
      await _prefs.setString(_ledgerKey(serverId), jsonEncode(pruned));
    }
  }

  /// 将已到达触发时刻且仍为 `scheduled` 的记录晋升为 `consumed`。
  void _promoteDueScheduledEntries(
    Map<int, ReminderLedgerEntry> ledger,
    DateTime nowUtc,
  ) {
    for (final entry in ledger.values.toList()) {
      if (entry.status == ReminderDeliveryState.scheduled &&
          !entry.scheduledAtUtc.isAfter(nowUtc)) {
        ledger[entry.id] =
            entry.copyWith(status: ReminderDeliveryState.consumed);
      }
    }
  }

  /// 撤销所有尚未到达触发时刻的 `scheduled` 记录（标记为 `cancelled`，不误记为已消费）。
  void _markFutureScheduledCancelled(
    Map<int, ReminderLedgerEntry> ledger,
    DateTime nowUtc,
  ) {
    _promoteDueScheduledEntries(ledger, nowUtc);
    for (final entry in ledger.values.toList()) {
      if (entry.status == ReminderDeliveryState.scheduled &&
          entry.scheduledAtUtc.isAfter(nowUtc)) {
        ledger[entry.id] =
            entry.copyWith(status: ReminderDeliveryState.cancelled);
      }
    }
  }

  List<String> _allTrackedServerIds() {
    final ids = <String>{};
    for (final k in _prefs.getKeys()) {
      if (k.startsWith(kScheduledIdsPrefix)) {
        ids.add(k.substring(kScheduledIdsPrefix.length));
      } else if (k.startsWith(kReminderLedgerPrefix)) {
        ids.add(k.substring(kReminderLedgerPrefix.length));
      }
    }
    return ids.toList();
  }

  /// 读取某服务器台账快照（便于诊断与测试断言）。
  List<ReminderLedgerEntry> readLedgerSnapshot(String serverId) {
    final list = _loadLedger(serverId).values.toList()
      ..sort((a, b) => a.scheduledAtUtc.compareTo(b.scheduledAtUtc));
    return list;
  }

  DateTime? get lastSyncAt {
    final raw = _prefs.getString(kLastReconcileAtKey);
    return raw != null ? DateTime.tryParse(raw)?.toLocal() : null;
  }

  int get lastScheduledCount => _prefs.getInt(kLastReconcileCountKey) ?? 0;

  /// 绑定当前活动会话代次；切服/退出时调用会使旧排程任务失效。
  void setActiveSession(String? serverId, int epoch) {
    _activeServerId = serverId;
    _activeEpoch = epoch;
    _generation++;
  }

  /// 对账并差量更新指定服务器的本地提醒计划。
  Future<ReconcileResult> reconcile({
    required String serverId,
    required int epoch,
    required List<Subscription> subscriptions,
    required List<String> notificationHours,
    required String timezone,
    required bool notifyEveryAllowedHour,
    bool force = false,
  }) {
    final capturedGen = _generation;
    return _enqueue(() async {
      if (!_gateway.isSupported) {
        return const ReconcileResult(
          scheduledCount: 0,
          cancelledCount: 0,
          failedCount: 0,
          skipped: true,
          reason: 'unsupported_platform',
        );
      }
      if (!_gateway.isEnabled && !force) {
        await _clearAllInternal();
        return const ReconcileResult(
          scheduledCount: 0,
          cancelledCount: 0,
          failedCount: 0,
          skipped: true,
          reason: 'disabled',
        );
      }
      // 即使 force == true，若用户主动关闭开关也不得重排。
      if (!_gateway.isEnabled && force) {
        return const ReconcileResult(
          scheduledCount: 0,
          cancelledCount: 0,
          failedCount: 0,
          skipped: true,
          reason: 'disabled',
        );
      }
      if (capturedGen != _generation ||
          (_activeServerId != null &&
              (_activeServerId != serverId || _activeEpoch != epoch))) {
        return const ReconcileResult(
          scheduledCount: 0,
          cancelledCount: 0,
          failedCount: 0,
          skipped: true,
          reason: 'stale_session',
        );
      }

      await _gateway.ensureInitialized();
      final nowUtc = _now().toUtc();

      // 撤销其他服务器残留的通知 ID，并把未来排程标为已取消。
      var cancelledCount = 0;
      for (final other in _allTrackedServerIds()) {
        if (other != serverId) {
          final staleIds = _loadOwnedIds(other);
          for (final id in staleIds) {
            await _gateway.cancelById(id);
            cancelledCount++;
          }
          await _saveOwnedIds(other, const <int>{});
          final otherLedger = _loadLedger(other);
          if (otherLedger.isNotEmpty) {
            _markFutureScheduledCancelled(otherLedger, nowUtc);
            await _saveLedger(other, otherLedger, nowUtc);
          }
        }
      }

      final ledger = _loadLedger(serverId);
      _promoteDueScheduledEntries(ledger, nowUtc);

      final consumedOnceKeys = <String>{
        for (final entry in ledger.values)
          if (entry.status == ReminderDeliveryState.consumed &&
              entry.onceKey != null)
            entry.onceKey!,
      };

      final lastEmittedByIntervalKey = <String, DateTime>{};
      for (final entry in ledger.values) {
        if (entry.status == ReminderDeliveryState.consumed &&
            entry.intervalKey != null) {
          final prev = lastEmittedByIntervalKey[entry.intervalKey!];
          if (prev == null || entry.scheduledAtUtc.isAfter(prev)) {
            lastEmittedByIntervalKey[entry.intervalKey!] = entry.scheduledAtUtc;
          }
        }
      }

      final plan = buildLocalReminderPlan(
        subscriptions: subscriptions,
        notificationHours: notificationHours,
        timezone: timezone,
        now: nowUtc,
        maxSlots: _gateway.platformMaxSlots,
        notifyEveryAllowedHour: notifyEveryAllowedHour,
        serverId: serverId,
        consumedOnceKeys: consumedOnceKeys,
        lastEmittedByIntervalKey: lastEmittedByIntervalKey,
      );

      final previousIds = _loadOwnedIds(serverId);
      final targetIds = plan.map((e) => e.id).toSet();

      // 差量撤销已过期或被删除/禁用的旧提醒。
      for (final oldId in previousIds.difference(targetIds)) {
        await _gateway.cancelById(oldId);
        cancelledCount++;
        final existing = ledger[oldId];
        if (existing != null &&
            existing.status == ReminderDeliveryState.scheduled &&
            existing.scheduledAtUtc.isAfter(nowUtc)) {
          ledger[oldId] =
              existing.copyWith(status: ReminderDeliveryState.cancelled);
        }
      }

      // 再次核对开关与代次（防止在撤销期间用户刚关闭或切服）。
      if (!_gateway.isEnabled ||
          capturedGen != _generation ||
          (_activeServerId != null &&
              (_activeServerId != serverId || _activeEpoch != epoch))) {
        await _clearAllInternal();
        return ReconcileResult(
          scheduledCount: 0,
          cancelledCount: cancelledCount,
          failedCount: 0,
          skipped: true,
          reason: 'cancelled_mid_flight',
        );
      }

      final scheduledIds = <int>{};
      var failedCount = 0;
      for (final item in plan) {
        if (!_gateway.isEnabled || capturedGen != _generation) {
          await _clearAllInternal();
          return ReconcileResult(
            scheduledCount: 0,
            cancelledCount: cancelledCount + scheduledIds.length,
            failedCount: failedCount,
            skipped: true,
            reason: 'cancelled_mid_flight',
          );
        }
        final ok = await _gateway.scheduleReminder(item);
        if (ok) {
          scheduledIds.add(item.id);
          ledger[item.id] = ReminderLedgerEntry(
            id: item.id,
            scheduledAtUtc: item.scheduledAtUtc.toUtc(),
            status: ReminderDeliveryState.scheduled,
            onceKey: item.onceKey,
            intervalKey: item.intervalKey,
          );
        } else {
          failedCount++;
          ledger[item.id] = ReminderLedgerEntry(
            id: item.id,
            scheduledAtUtc: item.scheduledAtUtc.toUtc(),
            status: ReminderDeliveryState.failed,
            onceKey: item.onceKey,
            intervalKey: item.intervalKey,
          );
        }
      }

      await _saveOwnedIds(serverId, scheduledIds);
      await _saveLedger(serverId, ledger, nowUtc);
      await _prefs.setString(kLastReconcileAtKey, nowUtc.toIso8601String());
      await _prefs.setInt(kLastReconcileCountKey, scheduledIds.length);

      return ReconcileResult(
        scheduledCount: scheduledIds.length,
        cancelledCount: cancelledCount,
        failedCount: failedCount,
        skipped: false,
      );
    });
  }

  Future<void> clearForServer(String serverId) {
    _generation++;
    return _enqueue(() async {
      final nowUtc = _now().toUtc();
      final owned = _loadOwnedIds(serverId);
      for (final id in owned) {
        await _gateway.cancelById(id);
      }
      await _saveOwnedIds(serverId, const <int>{});
      final ledger = _loadLedger(serverId);
      if (ledger.isNotEmpty) {
        _markFutureScheduledCancelled(ledger, nowUtc);
        await _saveLedger(serverId, ledger, nowUtc);
      }
      if (_activeServerId == serverId) {
        await _prefs.setInt(kLastReconcileCountKey, 0);
      }
    });
  }

  Future<void> clearAll() {
    _generation++;
    return _enqueue(_clearAllInternal);
  }

  Future<void> disableAndClearAll() async {
    _generation++;
    await _gateway.setEnabledFlag(false);
    await _enqueue(_clearAllInternal);
  }

  Future<void> _clearAllInternal() async {
    final nowUtc = _now().toUtc();
    if (_gateway.isSupported) {
      await _gateway.cancelAllPending();
    }
    for (final sid in _allTrackedServerIds()) {
      await _saveOwnedIds(sid, const <int>{});
      final ledger = _loadLedger(sid);
      if (ledger.isNotEmpty) {
        _markFutureScheduledCancelled(ledger, nowUtc);
        await _saveLedger(sid, ledger, nowUtc);
      }
    }
    await _prefs.setInt(kLastReconcileCountKey, 0);
  }
}

/// 由 `local_notification_service.dart` 或测试覆盖。
final localNotificationGatewayProvider =
    Provider<LocalNotificationGateway>((ref) {
  throw UnimplementedError(
    'localNotificationGatewayProvider must be overridden or imported via local_notification_service.dart',
  );
});

final scheduleReconcilerProvider = Provider<ScheduleReconciler>((ref) {
  return ScheduleReconciler(
    prefs: ref.watch(sharedPreferencesProvider),
    gateway: ref.watch(localNotificationGatewayProvider),
  );
});
