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

  /// 仅拉取网络数据，不写缓存（供控制器核对会话代次与请求票号后再落盘）。
  Future<BootstrapData> fetch({CancelToken? cancelToken}) async {
    final raw = await client.get(
      '/api/mobile/bootstrap',
      cancelToken: cancelToken,
    );
    if (raw is! Map || raw['success'] != true || raw['data'] is! Map) {
      throw const ApiException(message: '首屏数据格式异常');
    }
    return BootstrapData.fromJson(
      Map<String, dynamic>.from(raw['data'] as Map),
    );
  }

  Future<void> saveCached(BootstrapData data) =>
      cache.saveBootstrap(client.serverId, data);

  Future<BootstrapData> fetchAndCache({CancelToken? cancelToken}) async {
    final data = await fetch(cancelToken: cancelToken);
    await saveCached(data);
    return data;
  }
}
