import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';

/// 提醒规则变更与会话级同步的结果状态。
enum RuleMutationStatus {
  synced,
  syncFailed,
  sessionChanged,
  writeFailed,
  unavailable,
}

/// 提醒规则变更与全局同步的结果载荷。
class RuleMutationOutcome {
  const RuleMutationOutcome({
    required this.status,
    this.error,
    this.stamp,
  });

  final RuleMutationStatus status;
  final Object? error;
  final SessionStamp? stamp;
}

/// 生命周期独立于页面的提醒规则动作与会话级同步服务。
///
/// 发起变更时捕获 [SessionStamp]，远端写入完成后仅在容器仍存活且活动会话代次未变更时
/// 触发全量 `bootstrapControllerProvider.notifier.refresh()`（继而经由 `SessionEffects`
/// 执行全量 `ScheduleReconciler.reconcile(...)`），绝不依赖发起页面的 `mounted` 或 `WidgetRef`。
class ReminderRuleActions {
  ReminderRuleActions(this._ref);

  final Ref _ref;

  Future<RuleMutationOutcome> toggleRule({
    required String subscriptionId,
    required String ruleId,
    required bool enabled,
    SessionStamp? expectedStamp,
  }) async {
    final repo = _ref.read(subscriptionRepositoryProvider);
    final stamp = expectedStamp ?? _ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null) {
      return const RuleMutationOutcome(status: RuleMutationStatus.unavailable);
    }
    try {
      await repo.updateReminderRule(
        subscriptionId,
        ruleId,
        {'isEnabled': enabled},
      );
    } catch (e) {
      return RuleMutationOutcome(
        status: RuleMutationStatus.writeFailed,
        error: e,
        stamp: stamp,
      );
    }
    return syncForSession(stamp);
  }

  Future<RuleMutationOutcome> acknowledgeRule({
    required String subscriptionId,
    required String ruleId,
    SessionStamp? expectedStamp,
  }) async {
    final repo = _ref.read(subscriptionRepositoryProvider);
    final stamp = expectedStamp ?? _ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null) {
      return const RuleMutationOutcome(status: RuleMutationStatus.unavailable);
    }
    try {
      await repo.acknowledgeRule(subscriptionId, ruleId);
    } catch (e) {
      return RuleMutationOutcome(
        status: RuleMutationStatus.writeFailed,
        error: e,
        stamp: stamp,
      );
    }
    return syncForSession(stamp);
  }

  Future<RuleMutationOutcome> syncForSession(SessionStamp stamp) async {
    if (!_ref.mounted || _ref.read(activeSessionStampProvider) != stamp) {
      return RuleMutationOutcome(
        status: RuleMutationStatus.sessionChanged,
        stamp: stamp,
      );
    }
    var refreshThrew = false;
    try {
      await _ref.read(bootstrapControllerProvider.notifier).refresh();
    } catch (_) {
      refreshThrew = true;
    }
    if (!_ref.mounted || _ref.read(activeSessionStampProvider) != stamp) {
      return RuleMutationOutcome(
        status: RuleMutationStatus.sessionChanged,
        stamp: stamp,
      );
    }
    final bootstrapErr = _ref.read(bootstrapControllerProvider).offlineError;
    if (refreshThrew || bootstrapErr != null) {
      return RuleMutationOutcome(
        status: RuleMutationStatus.syncFailed,
        error: bootstrapErr,
        stamp: stamp,
      );
    }
    return RuleMutationOutcome(
      status: RuleMutationStatus.synced,
      stamp: stamp,
    );
  }
}

final reminderRuleActionsProvider = Provider<ReminderRuleActions>(
  ReminderRuleActions.new,
);
