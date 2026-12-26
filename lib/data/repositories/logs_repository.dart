import '../../core/network/api_client.dart';
import '../models/log_entries.dart';

class LogsRepository {
  LogsRepository(this.client);

  final ApiClient client;

  Future<NotifyLogsPage> fetchNotifyLogs({
    String? subId,
    String? channel,
    String? status,
    int limit = 50,
    String? cursor,
  }) async {
    final raw = await client.get(
      '/api/notification-logs',
      queryParameters: {
        'limit': limit,
        if (subId != null && subId.isNotEmpty) 'subId': subId,
        if (channel != null && channel.isNotEmpty) 'channel': channel,
        if (status != null && status.isNotEmpty) 'status': status,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    if (raw is! Map) {
      throw const ApiException(message: '通知日志响应格式异常');
    }
    return NotifyLogsPage.fromJson(Map<String, dynamic>.from(raw));
  }

  Future<List<SchedulerLogEntry>> fetchSchedulerLogs({int limit = 30}) async {
    final raw = await client.get(
      '/api/scheduler-logs',
      queryParameters: {'limit': limit},
    );
    if (raw is! Map || raw['logs'] is! List) {
      return const [];
    }
    return (raw['logs'] as List)
        .whereType<Map>()
        .map((e) => SchedulerLogEntry.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }
}
