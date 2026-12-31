import 'dart:async';

import 'package:dio/dio.dart';

import '../../data/models/server_profile.dart';
import '../storage/server_storage.dart';

class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.isNetworkError = false,
    this.responseData,
  });

  final String message;
  final int? statusCode;
  final bool isNetworkError;
  final dynamic responseData;

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

typedef UnauthorizedCallback = Future<void> Function(String serverId);

/// 按实例绑定的 Dio API 客户端：
/// - 自动注入 `Authorization: Bearer <token>`（跳过 `/api/login`）
/// - 令牌剩余有效期 < 15 天时单飞静默调用 `POST /api/auth/refresh` 续期
/// - 串行化令牌读改写并维护会话代次 `_sessionGen`，防止退出/切服/改密后旧续期或旧 401 污染当前会话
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
            headers: const {
              'Accept': 'application/json',
              'X-SubsTracker-Modes': '1',
            },
            responseType: ResponseType.json,
          ),
        ) {
    if (httpClientAdapter != null) {
      _dio.httpClientAdapter = httpClientAdapter;
    }

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final isLogin = options.path == '/api/login';
          final isLogout = options.path == '/api/logout';
          final capturedGen = options.extra['sessionGen'] is int
              ? options.extra['sessionGen'] as int
              : _sessionGen;
          options.extra['sessionGen'] = capturedGen;

          if (!isLogin) {
            final presetAuth = options.headers['Authorization'];
            if (presetAuth is String && presetAuth.isNotEmpty) {
              options.extra['authToken'] = presetAuth.replaceFirst(
                RegExp(r'^Bearer\s+', caseSensitive: false),
                '',
              );
            } else {
              final session = await tokenStore.readSession(serverId);
              if (session != null && session.token.isNotEmpty) {
                options.headers['Authorization'] = 'Bearer ${session.token}';
                options.extra['authToken'] = session.token;
                if (session.needsRefresh &&
                    !isLogout &&
                    options.path != '/api/auth/refresh' &&
                    options.extra['skipRefresh'] != true &&
                    !_invalidated) {
                  unawaited(_refreshInBackground(session.token, capturedGen));
                }
              }
            }
          }
          handler.next(options);
        },
        onError: (err, handler) async {
          final status = err.response?.statusCode;
          final path = err.requestOptions.path;
          final isExcluded = path == '/api/login' || path == '/api/logout';
          if (status == 401 && !isExcluded) {
            final capturedGen = err.requestOptions.extra['sessionGen'] as int?;
            final requestToken = err.requestOptions.extra['authToken'] as String?;
            var shouldNotify = false;
            await _synchronized(() async {
              if (_invalidated) return;
              if (capturedGen != null && capturedGen != _sessionGen) return;
              final latest = await tokenStore.readSession(serverId);
              if (latest == null) return;
              if (requestToken != null && latest.token != requestToken) {
                // 请求发出后会话已被续期或改密轮换，丢弃迟到 401。
                return;
              }
              await tokenStore.clearSession(serverId);
              _sessionGen++;
              shouldNotify = true;
            });
            if (shouldNotify && onUnauthorized != null) {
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
  Future<void> _tokenLock = Future<void>.value();
  int _sessionGen = 0;
  bool _invalidated = false;

  Future<T> _synchronized<T>(Future<T> Function() fn) {
    final completer = Completer<T>();
    _tokenLock = _tokenLock.then((_) async {
      try {
        final result = await fn();
        if (!completer.isCompleted) completer.complete(result);
      } catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// 立即作废当前客户端会话代次，阻止任何在途静默续期或 401 写回。
  void invalidateSession() {
    _invalidated = true;
    _sessionGen++;
  }

  /// 原子提交改密/改用户名后服务端轮换的新会话，使先前在途的旧续期/旧 401 全部失效。
  Future<void> commitRotatedSession(AuthSession rotated) {
    return _synchronized(() async {
      if (_invalidated) return;
      _sessionGen++;
      await tokenStore.saveSession(serverId, rotated);
    });
  }

  Future<void> _refreshInBackground(String currentToken, int capturedGen) {
    return _refreshInFlight ??=
        _doRefresh(currentToken, capturedGen).whenComplete(() {
      _refreshInFlight = null;
    });
  }

  Future<void> _doRefresh(String currentToken, int capturedGen) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/auth/refresh',
        options: Options(
          headers: {'Authorization': 'Bearer $currentToken'},
          extra: {'skipRefresh': true, 'sessionGen': capturedGen},
        ),
      );
      final data = response.data;
      if (data == null ||
          data['success'] != true ||
          data['token'] is! String ||
          (data['token'] as String).isEmpty) {
        return;
      }
      final newSession = AuthSession.fromJson(data);
      await _synchronized(() async {
        // 核对代次与原令牌：退出、切服、重新登录或轮换后均不得复活旧会话。
        if (_invalidated || capturedGen != _sessionGen) return;
        final latest = await tokenStore.readSession(serverId);
        if (latest == null || latest.token != currentToken) return;
        await tokenStore.saveSession(serverId, newSession);
      });
    } catch (_) {
      // 静默续期失败不阻塞正常请求；真正过期时由 401 统一引导重登。
    }
  }

  Future<AuthSession?> refreshNow() async {
    if (_invalidated) return null;
    final capturedGen = _sessionGen;
    final session = await tokenStore.readSession(serverId);
    if (session == null || session.token.isEmpty) return null;
    await _refreshInBackground(session.token, capturedGen);
    if (_invalidated) return null;
    return tokenStore.readSession(serverId);
  }

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Map<String, dynamic>? extra,
  }) async {
    try {
      final res = await _dio.get<dynamic>(
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        options: extra != null ? Options(extra: extra) : null,
      );
      return res.data;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      throw _mapError(e);
    }
  }

  Future<dynamic> post(
    String path, {
    Object? data,
    Map<String, String>? headers,
    CancelToken? cancelToken,
    Map<String, dynamic>? extra,
    Duration? sendTimeout,
    Duration? receiveTimeout,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        path,
        data: data,
        cancelToken: cancelToken,
        options: (headers != null ||
                extra != null ||
                sendTimeout != null ||
                receiveTimeout != null)
            ? Options(
                headers: headers,
                extra: extra,
                sendTimeout: sendTimeout,
                receiveTimeout: receiveTimeout,
              )
            : null,
      );
      return res.data;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      throw _mapError(e);
    }
  }

  Future<dynamic> put(
    String path, {
    Object? data,
    CancelToken? cancelToken,
    Map<String, dynamic>? extra,
  }) async {
    try {
      final res = await _dio.put<dynamic>(
        path,
        data: data,
        cancelToken: cancelToken,
        options: extra != null ? Options(extra: extra) : null,
      );
      return res.data;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      throw _mapError(e);
    }
  }

  Future<dynamic> delete(
    String path, {
    CancelToken? cancelToken,
    Map<String, dynamic>? extra,
  }) async {
    try {
      final res = await _dio.delete<dynamic>(
        path,
        cancelToken: cancelToken,
        options: extra != null ? Options(extra: extra) : null,
      );
      return res.data;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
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
        responseData: body,
      );
    }
    if (isNetwork) {
      return const ApiException(
        message: '网络连接失败，请检查服务器地址与网络状态',
        isNetworkError: true,
      );
    }
    if (status == 401) {
      return ApiException(
        message: '登录已过期，请重新登录',
        statusCode: 401,
        responseData: body,
      );
    }
    if (status == 429) {
      return ApiException(
        message: '请求过于频繁，请稍后再试',
        statusCode: 429,
        responseData: body,
      );
    }
    return ApiException(
      message: status != null ? '请求失败 (HTTP $status)' : (err.message ?? '请求失败'),
      statusCode: status,
      responseData: body,
    );
  }
}
