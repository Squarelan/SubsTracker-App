import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../../core/storage/snapshot_cache.dart';
import '../models/bootstrap_data.dart';

class BootstrapRepository {
  BootstrapRepository({
    required this.client,
    required this.cache,
  });

  final ApiClient client;
  final SnapshotCache cache;

  CachedSnapshot<BootstrapData>? loadCached() =>
      cache.loadBootstrap(client.serverId);

  Future<BootstrapData> fetchAndCache({CancelToken? cancelToken}) async {
    final raw = await client.get(
      '/api/mobile/bootstrap',
      cancelToken: cancelToken,
    );
    if (raw is! Map || raw['success'] != true || raw['data'] is! Map) {
      throw const ApiException(message: '首屏数据格式异常');
    }
    final data =
        BootstrapData.fromJson(Map<String, dynamic>.from(raw['data'] as Map));
    await cache.saveBootstrap(client.serverId, data);
    return data;
  }
}
