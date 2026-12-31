import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/session_scope.dart';

/// K05 会话级请求票号分配器（键为 serverId + epoch + resource）。
/// 用于防止反序响应覆盖新数据、防止过期读回包污染缓存，以及避免旧失败关闭新 loading。
class SessionRequestTicketAllocator {
  final Map<String, int> _latest = {};

  String _key(SessionStamp stamp, String resource) =>
      '${stamp.serverId}::${stamp.epoch}::$resource';

  int issue(SessionStamp stamp, String resource) {
    final k = _key(stamp, resource);
    final next = (_latest[k] ?? 0) + 1;
    _latest[k] = next;
    return next;
  }

  bool isCurrent(SessionStamp stamp, String resource, int ticket) {
    return _latest[_key(stamp, resource)] == ticket;
  }

  /// 写入成功后作废同资源所有在途读票号，防止旧读回包写回缓存。
  void invalidateResource(SessionStamp stamp, String resource) {
    final k = _key(stamp, resource);
    _latest[k] = (_latest[k] ?? 0) + 1;
  }

  void clearForServer(String serverId) {
    _latest.removeWhere((key, _) => key.startsWith('$serverId::'));
  }

  void clear() {
    _latest.clear();
  }
}

final requestTicketAllocatorProvider =
    Provider<SessionRequestTicketAllocator>((ref) {
  return SessionRequestTicketAllocator();
});
