import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/domain/local_reminder_scheduler.dart';
import '../../core/theme/theme_controller.dart';
import '../../data/models/subscription.dart';

const String kScheduledIdsPrefix = 'subs_scheduled_notif_ids_';
const String kLastReconcileAtKey = 'subs_last_reminder_sync_at';
const String kLastReconcileCountKey = 'subs_last_reminder_sync_count';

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
/// - 持久化记录每个 `serverId` 已注册的通知 ID，切服或退出时精准撤销旧归属；
/// - 任何时刻关闭开关并递增代次后，队列中尚未执行或进行中的旧任务立即失效，确保待发为零。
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

  List<String> _allTrackedServerIds() {
    return _prefs
        .getKeys()
        .where((k) => k.startsWith(kScheduledIdsPrefix))
        .map((k) => k.substring(kScheduledIdsPrefix.length))
        .toList();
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
      // 开关已关闭时禁止任何同步或重排绕过。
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

      // 撤销其他服务器残留的通知 ID，避免串服提醒。
      var cancelledCount = 0;
      for (final other in _allTrackedServerIds()) {
        if (other != serverId) {
          final staleIds = _loadOwnedIds(other);
          for (final id in staleIds) {
            await _gateway.cancelById(id);
            cancelledCount++;
          }
          await _saveOwnedIds(other, const <int>{});
        }
      }

      final plan = buildLocalReminderPlan(
        subscriptions: subscriptions,
        notificationHours: notificationHours,
        timezone: timezone,
        now: _now(),
        maxSlots: _gateway.platformMaxSlots,
        notifyEveryAllowedHour: notifyEveryAllowedHour,
        serverId: serverId,
      );

      final previousIds = _loadOwnedIds(serverId);
      final targetIds = plan.map((e) => e.id).toSet();

      // 差量撤销已过期或被删除/禁用的旧提醒。
      for (final oldId in previousIds.difference(targetIds)) {
        await _gateway.cancelById(oldId);
        cancelledCount++;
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
        } else {
          failedCount++;
        }
      }

      await _saveOwnedIds(serverId, scheduledIds);
      await _prefs.setString(kLastReconcileAtKey, _now().toIso8601String());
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
      final owned = _loadOwnedIds(serverId);
      for (final id in owned) {
        await _gateway.cancelById(id);
      }
      await _saveOwnedIds(serverId, const <int>{});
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
    if (_gateway.isSupported) {
      await _gateway.cancelAllPending();
    }
    for (final sid in _allTrackedServerIds()) {
      await _saveOwnedIds(sid, const <int>{});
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
