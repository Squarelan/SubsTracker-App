import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../models/server_profile.dart';

class AuthRepository {
  AuthRepository({this._httpClientAdapter});

  final HttpClientAdapter? _httpClientAdapter;

  Future<AuthSession> login({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final normalized = ServerProfile.normalizeBaseUrl(baseUrl);
    if (normalized.isEmpty) {
      throw const ApiException(message: '请输入有效的服务器地址');
    }
    final dio = Dio(
      BaseOptions(
        baseUrl: normalized,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 15),
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'X-Auth-Mode': 'bearer',
        },
      ),
    );
    if (_httpClientAdapter != null) {
      dio.httpClientAdapter = _httpClientAdapter;
    }

    try {
      final res = await dio.post<dynamic>(
        '/api/login',
        data: {
          'username': username.trim(),
          'password': password,
          'returnToken': true,
        },
      );
      final body = res.data;
      if (body is! Map) {
        throw const ApiException(message: '服务端返回了非 JSON 响应，请检查地址');
      }
      final map = Map<String, dynamic>.from(body);
      if (map['success'] != true) {
        throw ApiException(
          message: map['message'] as String? ?? '用户名或密码错误',
        );
      }
      final token = map['token'];
      if (token is! String || token.isEmpty) {
        throw const ApiException(
          message: '服务端未返回 Bearer Token，请先升级 SubsTracker 后端',
        );
      }
      return AuthSession.fromJson(map);
    } on DioException catch (e) {
      final body = e.response?.data;
      final serverMsg =
          body is Map && body['message'] is String ? body['message'] as String : null;
      throw ApiException(
        message: serverMsg ??
            (e.response?.statusCode == 429
                ? '登录尝试过多，请 5 分钟后再试'
                : '连接服务器失败，请检查地址与网络'),
        statusCode: e.response?.statusCode,
        isNetworkError: e.response == null,
      );
    }
  }

  Future<AuthSession?> refreshToken(ApiClient client) => client.refreshNow();

  Future<void> logout(ApiClient client, {String? preLogoutToken}) async {
    // 立即失效客户端代次，阻止在途静默续期与旧 401 写回。
    client.invalidateSession();
    try {
      await client.post(
        '/api/logout',
        headers: preLogoutToken != null && preLogoutToken.isNotEmpty
            ? {'Authorization': 'Bearer $preLogoutToken'}
            : null,
        extra: const {'skipRefresh': true},
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      );
    } catch (_) {
      // 登出失败仍继续清除本地凭证。
    }
  }

  Future<String?> checkVersion(ApiClient client) async {
    final data = await client.get('/api/version');
    if (data is Map && data['version'] is String) {
      return data['version'] as String;
    }
    return null;
  }
}
