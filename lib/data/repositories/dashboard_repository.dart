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

  /// 仅拉取网络数据，不写缓存（供控制器核对会话代次与请求票号后再落盘）。
  Future<DashboardStats> fetch({CancelToken? cancelToken}) async {
    final raw = await client.get(
      '/api/dashboard/stats',
      cancelToken: cancelToken,
    );
    if (raw is! Map || raw['success'] != true || raw['data'] is! Map) {
      throw const ApiException(message: '仪表盘数据格式异常');
    }
    return DashboardStats.fromJson(
      Map<String, dynamic>.from(raw['data'] as Map),
    );
  }

  Future<void> saveCached(DashboardStats stats) =>
      cache.saveDashboard(client.serverId, stats);

  Future<DashboardStats> fetchAndCache({CancelToken? cancelToken}) async {
    final stats = await fetch(cancelToken: cancelToken);
    await saveCached(stats);
    return stats;
  }
}
