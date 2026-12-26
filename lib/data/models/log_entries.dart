class NotifyLogEntry {
  const NotifyLogEntry({
    required this.key,
    required this.timestamp,
    required this.subId,
    this.ruleId,
    required this.channel,
    required this.status,
    this.title,
    this.content,
    this.error,
    this.raw,
  });

  final String key;
  final String timestamp;
  final String subId;
  final String? ruleId;
  final String channel;
  final String status; // 'success' | 'failed'
  final String? title;
  final String? content;
  final String? error;
  final Object? raw;

  bool get isSuccess => status == 'success';

  factory NotifyLogEntry.fromJson(Map<String, dynamic> json) {
    return NotifyLogEntry(
      key: json['key'] as String? ?? '',
      timestamp: json['timestamp'] as String? ?? '',
      subId: json['subId'] as String? ?? '',
      ruleId: json['ruleId'] as String?,
      channel: json['channel'] as String? ?? '',
      status: json['status'] as String? ?? 'failed',
      title: json['title'] as String?,
      content: json['content'] as String?,
      error: json['error'] as String?,
      raw: json['raw'],
    );
  }
}

class NotifyLogsPage {
  const NotifyLogsPage({
    required this.logs,
    this.cursor,
    this.hasMore = false,
    this.truncated = false,
  });

  final List<NotifyLogEntry> logs;
  final String? cursor;
  final bool hasMore;
  final bool truncated;

  factory NotifyLogsPage.fromJson(Map<String, dynamic> json) {
    final rawLogs = json['logs'];
    final logs = rawLogs is List
        ? rawLogs
            .whereType<Map>()
            .map((e) => NotifyLogEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <NotifyLogEntry>[];
    return NotifyLogsPage(
      logs: logs,
      cursor: json['cursor'] as String?,
      hasMore: json['hasMore'] == true,
      truncated: json['truncated'] == true,
    );
  }
}

class SchedulerLogEntry {
  const SchedulerLogEntry({
    required this.key,
    required this.startedAt,
    required this.finishedAt,
    this.timezone = 'UTC',
    this.currentHour = '',
    this.configuredHours = const [],
    this.inWindow = false,
    this.checkedCount = 0,
    this.matchedCount = 0,
    this.dedupedCount = 0,
    this.sentCount = 0,
    this.autoRenewedCount = 0,
    this.status = 'ok',
    this.attempted,
    this.successCount,
    this.failedCount,
    this.reason,
    this.extra,
  });

  final String key;
  final String startedAt;
  final String finishedAt;
  final String timezone;
  final String currentHour;
  final List<String> configuredHours;
  final bool inWindow;
  final int checkedCount;
  final int matchedCount;
  final int dedupedCount;
  final int sentCount;
  final int autoRenewedCount;
  final String status; // 'ok' | 'partial' | 'skipped' | 'error'
  final int? attempted;
  final int? successCount;
  final int? failedCount;
  final String? reason;
  final Object? extra;

  factory SchedulerLogEntry.fromJson(Map<String, dynamic> json) {
    final sr = json['sendResult'];
    final hours = json['configuredHours'];
    return SchedulerLogEntry(
      key: json['key'] as String? ?? '',
      startedAt: json['startedAt'] as String? ?? '',
      finishedAt: json['finishedAt'] as String? ?? '',
      timezone: json['timezone'] as String? ?? 'UTC',
      currentHour: json['currentHour'] as String? ?? '',
      configuredHours: hours is List
          ? hours.map((e) => e.toString()).toList()
          : const [],
      inWindow: json['inWindow'] == true,
      checkedCount: (json['checkedCount'] as num?)?.toInt() ?? 0,
      matchedCount: (json['matchedCount'] as num?)?.toInt() ?? 0,
      dedupedCount: (json['dedupedCount'] as num?)?.toInt() ?? 0,
      sentCount: (json['sentCount'] as num?)?.toInt() ?? 0,
      autoRenewedCount: (json['autoRenewedCount'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'ok',
      attempted: sr is Map ? (sr['attempted'] as num?)?.toInt() : null,
      successCount: sr is Map ? (sr['successCount'] as num?)?.toInt() : null,
      failedCount: sr is Map ? (sr['failedCount'] as num?)?.toInt() : null,
      reason: json['reason'] as String?,
      extra: json['extra'],
    );
  }
}
