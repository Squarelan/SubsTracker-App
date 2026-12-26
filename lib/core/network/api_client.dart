import 'dart:async';

import 'package:dio/dio.dart';

import '../../data/models/server_profile.dart';
import '../storage/server_storage.dart';

class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.isNetworkError = false,
  });

  final String message;
  final int? statusCode;
  final bool isNetworkError;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

typedef UnauthorizedCallback = Future<void> Function(String serverId);

/// 按实例绑定的 Dio API 客户端：
/// - 自动注入 `Authorization: Bearer <token>`（跳过 `/api/login` 与 `/api/version`）
/// - 令牌剩余有效期 < 15 天时单飞静默调用 `POST /api/auth/refresh` 续期
/// - 401 时触发 `onUnauthorized` 清理当前实例 Token（保留服务器配置与用户名）
class ApiClient {
  ApiClient({
    required this.serverId,
    required this.baseUrl,
    required this.tokenStore,
    this.onUnauthorized,
    HttpClientAdapter? httpClientAdapter,
  }) : _dio = Dio(
          BaseOptions(
            baseUrl: ServerProfile.normalizeBaseUrl(baseUrl),
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 20),
            sendTimeout: const Duration(seconds: 15),
            headers: const {'Accept': 'application/json'},
            responseType: ResponseType.json,
          ),
        ) {
    if (httpClientAdapter != null) {
      _dio.httpClientAdapter = httpClientAdapter;
    }

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final isPublic = options.path == '/api/login';
          if (!isPublic) {
            final session = await tokenStore.readSession(serverId);
            if (session != null && session.token.isNotEmpty) {
              options.headers['Authorization'] = 'Bearer ${session.token}';
              if (session.needsRefresh &&
                  options.path != '/api/auth/refresh' &&
                  options.extra['skipRefresh'] != true) {
                unawaited(_refreshInBackground(session.token));
              }
            }
          }
          handler.next(options);
        },
        onError: (err, handler) async {
          final status = err.response?.statusCode;
          if (status == 401 && err.requestOptions.path != '/api/login') {
            await tokenStore.clearSession(serverId);
            if (onUnauthorized != null) {
              await onUnauthorized!(serverId);
            }
          }
          handler.next(err);
        },
      ),
    );
  }

  final String serverId;
  final String baseUrl;
  final TokenStore tokenStore;
  final UnauthorizedCallback? onUnauthorized;
  final Dio _dio;

  Future<void>? _refreshInFlight;

  Future<void> _refreshInBackground(String currentToken) {
    return _refreshInFlight ??= _doRefresh(currentToken).whenComplete(() {
      _refreshInFlight = null;
    });
  }

  Future<void> _doRefresh(String currentToken) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/auth/refresh',
        options: Options(
          headers: {'Authorization': 'Bearer $currentToken'},
          extra: const {'skipRefresh': true},
        ),
      );
      final data = response.data;
      if (data != null &&
          data['success'] == true &&
          data['token'] is String &&
          (data['token'] as String).isNotEmpty) {
        await tokenStore.saveSession(serverId, AuthSession.fromJson(data));
      }
    } catch (_) {
      // 静默续期失败不阻塞正常请求；真正过期时由 401 统一引导重登。
    }
  }

  Future<AuthSession?> refreshNow() async {
    final session = await tokenStore.readSession(serverId);
    if (session == null || session.token.isEmpty) return null;
    await _refreshInBackground(session.token);
    return tokenStore.readSession(serverId);
  }

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final res = await _dio.get<dynamic>(
        path,
        queryParameters: queryParameters,
      );
      return res.data;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, String>? headers,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        path,
        data: data,
        options: headers != null ? Options(headers: headers) : null,
      );
      return res.data;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<dynamic> put(
    String path, {
    Object? data,
  }) async {
    try {
      final res = await _dio.put<dynamic>(path, data: data);
      return res.data;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<dynamic> delete(String path) async {
    try {
      final res = await _dio.delete<dynamic>(path);
      return res.data;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  ApiException _mapError(DioException err) {
    final status = err.response?.statusCode;
    final body = err.response?.data;
    String? serverMsg;
    if (body is Map && body['message'] is String) {
      serverMsg = body['message'] as String;
    }
    final isNetwork = err.type == DioExceptionType.connectionError ||
        err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.receiveTimeout;
    if (serverMsg != null && serverMsg.isNotEmpty) {
      return ApiException(
        message: serverMsg,
        statusCode: status,
        isNetworkError: isNetwork,
      );
    }
    if (isNetwork) {
      return const ApiException(
        message: '网络连接失败，请检查服务器地址与网络状态',
        isNetworkError: true,
      );
    }
    if (status == 401) {
      return const ApiException(message: '登录已过期，请重新登录', statusCode: 401);
    }
    if (status == 429) {
      return const ApiException(
        message: '请求过于频繁，请稍后再试',
        statusCode: 429,
      );
    }
    return ApiException(
      message: status != null ? '请求失败 (HTTP $status)' : (err.message ?? '请求失败'),
      statusCode: status,
    );
  }
}
