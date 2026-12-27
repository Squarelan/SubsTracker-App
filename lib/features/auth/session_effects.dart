import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/bootstrap_data.dart';
import '../../data/models/dashboard_stats.dart';
import '../notifications/schedule_reconciler.dart';
import 'session_scope.dart';

enum SessionEventKind {
  loggedIn,
  switched,
  loggedOut,
  removed,
  unauthorized,
  refreshedBootstrap,
  refreshedDashboard,
}

class SessionEffectEvent {
  const SessionEffectEvent({
    required this.kind,
    this.previousServerId,
    this.stamp,
    this.bootstrap,
    this.dashboard,
  });

  final SessionEventKind kind;
  final String? previousServerId;
  final SessionStamp? stamp;
  final BootstrapData? bootstrap;
  final DashboardStats? dashboard;
}

/// 仅首屏数据刷新返回本次设备排程任务，供规则操作等待同一次对账结果。
typedef SessionEffectsCallback = Future<ReconcileResult>? Function(
  SessionEffectEvent event,
);

/// 会话副作用总线：默认空实现，由整合层 S 统一绑定提醒排程、小组件与深链清理。
final sessionEffectsHandlerProvider = Provider<SessionEffectsCallback>((ref) {
  return (_) => null;
});
