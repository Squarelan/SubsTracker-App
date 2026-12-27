import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 单一实例单一代次的会话凭证，防止旧异步响应、旧 401 或切服前副作用覆盖当前活动会话。
@immutable
class SessionStamp {
  const SessionStamp({
    required this.serverId,
    required this.epoch,
  });

  final String serverId;
  final int epoch;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SessionStamp &&
          serverId == other.serverId &&
          epoch == other.epoch;

  @override
  int get hashCode => Object.hash(serverId, epoch);

  @override
  String toString() => 'SessionStamp($serverId#$epoch)';
}

/// 活动会话作用域控制器（维护单调递增代次）。
class SessionScopeController extends Notifier<SessionStamp?> {
  int _nextEpoch = 1;

  @override
  SessionStamp? build() => null;

  SessionStamp activate(String serverId) {
    final stamp = SessionStamp(serverId: serverId, epoch: _nextEpoch++);
    state = stamp;
    return stamp;
  }

  void clear() {
    _nextEpoch++;
    state = null;
  }

  bool isCurrent(SessionStamp stamp) => state == stamp;
}

final activeSessionStampProvider =
    NotifierProvider<SessionScopeController, SessionStamp?>(
  SessionScopeController.new,
);
