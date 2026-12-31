import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/date_utils.dart';
import '../../data/models/subscription.dart';
import '../auth/session_scope.dart';

enum UnknownWriteKind { create, renew, edit }

enum UnknownWriteStatus { unverified, verifiedApplied, ambiguous }

class UnknownWriteRecord {
  const UnknownWriteRecord({
    required this.kind,
    required this.message,
    required this.recordedAt,
    this.status = UnknownWriteStatus.unverified,
    this.subscriptionId,
    this.draftFingerprint,
    this.expectedName,
    this.expectedExpiryDate,
    this.expectedAmount,
    this.expectedCurrency,
    this.expectedNotes,
    this.expectedIsActive,
    this.expectedRuleCount,
    this.expectedPaymentDate,
    this.expectedPaymentNote,
    this.baselineExpiry,
    this.baselineAmount,
    this.baselinePaymentIds = const {},
    this.baselineSubIds = const {},
    this.manualRetryAllowed = false,
  });

  final UnknownWriteKind kind;
  final String message;
  final DateTime recordedAt;
  final UnknownWriteStatus status;
  final String? subscriptionId;
  final String? draftFingerprint;
  final String? expectedName;
  final String? expectedExpiryDate;
  final double? expectedAmount;
  final String? expectedCurrency;
  final String? expectedNotes;
  final bool? expectedIsActive;
  final int? expectedRuleCount;
  final String? expectedPaymentDate;
  final String? expectedPaymentNote;
  final String? baselineExpiry;
  final double? baselineAmount;
  final Set<String> baselinePaymentIds;
  final Set<String> baselineSubIds;
  final bool manualRetryAllowed;

  UnknownWriteRecord copyWith({
    UnknownWriteStatus? status,
    String? message,
    bool? manualRetryAllowed,
  }) {
    return UnknownWriteRecord(
      kind: kind,
      message: message ?? this.message,
      recordedAt: recordedAt,
      status: status ?? this.status,
      subscriptionId: subscriptionId,
      draftFingerprint: draftFingerprint,
      expectedName: expectedName,
      expectedExpiryDate: expectedExpiryDate,
      expectedAmount: expectedAmount,
      expectedCurrency: expectedCurrency,
      expectedNotes: expectedNotes,
      expectedIsActive: expectedIsActive,
      expectedRuleCount: expectedRuleCount,
      expectedPaymentDate: expectedPaymentDate,
      expectedPaymentNote: expectedPaymentNote,
      baselineExpiry: baselineExpiry,
      baselineAmount: baselineAmount,
      baselinePaymentIds: baselinePaymentIds,
      baselineSubIds: baselineSubIds,
      manualRetryAllowed: manualRetryAllowed ?? this.manualRetryAllowed,
    );
  }
}

class UnknownWriteReconcileResult {
  const UnknownWriteReconcileResult(this.status, this.message, {this.matched});

  final UnknownWriteStatus status;
  final String message;
  final Subscription? matched;
}

/// K06–K07 不确定写入追踪器与跨组件单飞提交守卫。
/// 绝不存储密码、密钥或完整备份；会话切换/退出时按代次隔离清理。
class UnknownWriteTracker {
  final Set<String> _inFlight = {};
  final Map<String, UnknownWriteRecord> _records = {};

  static String scopeKey(SessionStamp stamp, String targetKey) =>
      '${stamp.serverId}::${stamp.epoch}::$targetKey';

  bool beginInFlight(SessionStamp stamp, String targetKey) {
    final key = scopeKey(stamp, targetKey);
    if (_inFlight.contains(key)) return false;
    _inFlight.add(key);
    return true;
  }

  void endInFlight(SessionStamp stamp, String targetKey) {
    _inFlight.remove(scopeKey(stamp, targetKey));
  }

  bool isInFlight(SessionStamp stamp, String targetKey) =>
      _inFlight.contains(scopeKey(stamp, targetKey));

  void recordUnknown(
    SessionStamp stamp,
    String targetKey,
    UnknownWriteRecord record,
  ) {
    _records[scopeKey(stamp, targetKey)] = record;
  }

  UnknownWriteRecord? getRecord(SessionStamp stamp, String targetKey) =>
      _records[scopeKey(stamp, targetKey)];

  void allowManualRetryOnce(SessionStamp stamp, String targetKey) {
    final key = scopeKey(stamp, targetKey);
    final existing = _records[key];
    if (existing != null) {
      _records[key] = existing.copyWith(manualRetryAllowed: true);
    }
  }

  void clear(SessionStamp stamp, String targetKey) {
    _records.remove(scopeKey(stamp, targetKey));
  }

  void clearForServer(String serverId) {
    _inFlight.removeWhere((k) => k.startsWith('$serverId::'));
    _records.removeWhere((k, _) => k.startsWith('$serverId::'));
  }

  void clearAll() {
    _inFlight.clear();
    _records.clear();
  }

  static bool _sameDate(String? a, String? b, String timezone) {
    if (a == null || b == null) return a == b;
    final da = DateTime.tryParse(a)?.toUtc();
    final db = DateTime.tryParse(b)?.toUtc();
    if (da != null && db != null) {
      return formatDateInTimezone(da, timezone) ==
          formatDateInTimezone(db, timezone);
    }
    return a.trim() == b.trim();
  }

  static bool _sameAmount(double? a, double? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return (a - b).abs() < 0.005;
  }

  /// 基于刷新后的真实列表核对不确定写入结果（不会自动重放写入）。
  UnknownWriteReconcileResult reconcileAfterRefresh(
    SessionStamp stamp,
    String targetKey,
    List<Subscription> refreshed, {
    String timezone = 'Asia/Shanghai',
  }) {
    final key = scopeKey(stamp, targetKey);
    final record = _records[key];
    if (record == null) {
      return const UnknownWriteReconcileResult(
        UnknownWriteStatus.verifiedApplied,
        '无待核对写入',
      );
    }

    switch (record.kind) {
      case UnknownWriteKind.create:
        final candidates = refreshed.where((s) {
          if (record.baselineSubIds.contains(s.id)) return false;
          if (record.expectedName != null &&
              s.name.trim() != record.expectedName!.trim()) {
            return false;
          }
          if (record.expectedExpiryDate != null &&
              !_sameDate(s.expiryDate, record.expectedExpiryDate, timezone)) {
            return false;
          }
          if (!_sameAmount(s.amount, record.expectedAmount)) return false;
          if (record.expectedCurrency != null &&
              s.currency.toUpperCase() !=
                  record.expectedCurrency!.toUpperCase()) {
            return false;
          }
          return true;
        }).toList();
        if (candidates.length == 1) {
          _records.remove(key);
          return UnknownWriteReconcileResult(
            UnknownWriteStatus.verifiedApplied,
            '已核对：服务端已存在唯一匹配的新建订阅',
            matched: candidates.first,
          );
        }
        final status = UnknownWriteStatus.ambiguous;
        final msg = candidates.isEmpty
            ? '未在服务端找到匹配记录，请再次核对或确认后手动重试'
            : '发现多条同名匹配候选，请先检查列表避免重复创建';
        _records[key] = record.copyWith(status: status, message: msg);
        return UnknownWriteReconcileResult(status, msg);

      case UnknownWriteKind.renew:
        Subscription? target;
        for (final s in refreshed) {
          if (s.id == record.subscriptionId) {
            target = s;
            break;
          }
        }
        if (target == null) {
          const msg = '未找到该订阅，可能已被删除';
          _records[key] = record.copyWith(
            status: UnknownWriteStatus.ambiguous,
            message: msg,
          );
          return const UnknownWriteReconcileResult(
            UnknownWriteStatus.ambiguous,
            msg,
          );
        }
        final newPayments = target.paymentHistory
            .where((p) => !record.baselinePaymentIds.contains(p.id))
            .toList();
        final expiryChanged = record.baselineExpiry != null &&
            !_sameDate(target.expiryDate, record.baselineExpiry, timezone);
        final matchingPayments = newPayments.where((p) {
          if (record.expectedAmount != null &&
              !_sameAmount(p.amount, record.expectedAmount)) {
            return false;
          }
          if (record.expectedCurrency != null &&
              p.currency.toUpperCase() !=
                  record.expectedCurrency!.toUpperCase()) {
            return false;
          }
          if (record.expectedPaymentDate != null &&
              !_sameDate(p.date, record.expectedPaymentDate, timezone)) {
            return false;
          }
          if (record.expectedPaymentNote != null &&
              record.expectedPaymentNote!.trim().isNotEmpty &&
              p.note.trim() != record.expectedPaymentNote!.trim()) {
            return false;
          }
          return true;
        }).toList();

        if (matchingPayments.length == 1 && expiryChanged) {
          _records.remove(key);
          return UnknownWriteReconcileResult(
            UnknownWriteStatus.verifiedApplied,
            '已核对：续订付款与到期日均已更新',
            matched: target,
          );
        }
        final msg = (newPayments.isNotEmpty || expiryChanged)
            ? '检测到外部变动或金额/日期不完全一致，请人工核对后再决定是否重试'
            : '暂未检测到新增付款或到期变动，可再次核对或确认后重试';
        _records[key] = record.copyWith(
          status: UnknownWriteStatus.ambiguous,
          message: msg,
        );
        return UnknownWriteReconcileResult(
          UnknownWriteStatus.ambiguous,
          msg,
          matched: target,
        );

      case UnknownWriteKind.edit:
        Subscription? target;
        for (final s in refreshed) {
          if (s.id == record.subscriptionId) {
            target = s;
            break;
          }
        }
        if (target == null) {
          const msg = '未找到该订阅，无法核对编辑结果';
          _records[key] = record.copyWith(
            status: UnknownWriteStatus.ambiguous,
            message: msg,
          );
          return const UnknownWriteReconcileResult(
            UnknownWriteStatus.ambiguous,
            msg,
          );
        }
        final matches = (record.expectedName == null ||
                target.name.trim() == record.expectedName!.trim()) &&
            (record.expectedExpiryDate == null ||
                _sameDate(
                  target.expiryDate,
                  record.expectedExpiryDate,
                  timezone,
                )) &&
            _sameAmount(target.amount, record.expectedAmount) &&
            (record.expectedCurrency == null ||
                target.currency.toUpperCase() ==
                    record.expectedCurrency!.toUpperCase()) &&
            (record.expectedNotes == null ||
                target.notes.trim() == record.expectedNotes!.trim()) &&
            (record.expectedIsActive == null ||
                target.isActive == record.expectedIsActive) &&
            (record.expectedRuleCount == null ||
                target.reminderRules.length == record.expectedRuleCount);
        if (matches) {
          _records.remove(key);
          return UnknownWriteReconcileResult(
            UnknownWriteStatus.verifiedApplied,
            '已核对：服务端字段与本次编辑一致',
            matched: target,
          );
        }
        const msg = '服务端字段与本次草稿不一致，请人工核对后再提交';
        _records[key] = record.copyWith(
          status: UnknownWriteStatus.ambiguous,
          message: msg,
        );
        return UnknownWriteReconcileResult(
          UnknownWriteStatus.ambiguous,
          msg,
          matched: target,
        );
    }
  }
}

final unknownWriteTrackerProvider = Provider<UnknownWriteTracker>((ref) {
  return UnknownWriteTracker();
});
