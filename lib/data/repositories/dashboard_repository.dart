import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/snapshot_cache.dart';
import '../models/dashboard_stats.dart';

class DashboardRepository {
  DashboardRepository({
    required this.client,
    required this.cache,
  });

  final ApiClient client;
  final SnapshotCache cache;

  CachedSnapshot<DashboardStats>? loadCached() =>
      cache.loadDashboard(client.serverId);

  Future<DashboardStats> fetchAndCache({CancelToken? cancelToken}) async {
    final raw = await client.get(
      '/api/dashboard/stats',
      cancelToken: cancelToken,
    );
    if (raw is! Map || raw['success'] != true || raw['data'] is! Map) {
      throw const ApiException(message: '仪表盘数据格式异常');
    }
    final stats =
        DashboardStats.fromJson(Map<String, dynamic>.from(raw['data'] as Map));
    await cache.saveDashboard(client.serverId, stats);
    return stats;
  }
}
