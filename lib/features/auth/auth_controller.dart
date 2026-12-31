import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/request_ticket.dart';
import '../../core/storage/server_storage.dart';
import '../../core/storage/snapshot_cache.dart';
import '../../data/models/bootstrap_data.dart';
import '../../data/models/dashboard_stats.dart';
import '../../data/models/server_profile.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/bootstrap_repository.dart';
import '../../data/repositories/config_repository.dart';
import '../../data/repositories/dashboard_repository.dart';
import '../../data/repositories/logs_repository.dart';
import '../../data/repositories/subscription_repository.dart';
import 'session_effects.dart';
import 'session_scope.dart';

enum AuthStatus { loading, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    this.status = AuthStatus.loading,
    this.profiles = const [],
    this.activeProfile,
    this.errorMessage,
    this.isSubmitting = false,
    this.isSwitching = false,
    this.isLoggingOut = false,
  });

  final AuthStatus status;
  final List<ServerProfile> profiles;
  final ServerProfile? activeProfile;
  final String? errorMessage;
  final bool isSubmitting;
  final bool isSwitching;
  final bool isLoggingOut;

  AuthState copyWith({
    AuthStatus? status,
    List<ServerProfile>? profiles,
    ServerProfile? activeProfile,
    bool clearActiveProfile = false,
    String? errorMessage,
    bool clearError = false,
    bool? isSubmitting,
    bool? isSwitching,
    bool? isLoggingOut,
  }) {
    return AuthState(
      status: status ?? this.status,
      profiles: profiles ?? this.profiles,
      activeProfile:
          clearActiveProfile ? null : (activeProfile ?? this.activeProfile),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isSwitching: isSwitching ?? this.isSwitching,
      isLoggingOut: isLoggingOut ?? this.isLoggingOut,
    );
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository();
});

class AuthController extends Notifier<AuthState> {
  static String _newId() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  AuthState build() {
    final storage = ref.watch(serverStorageProvider);
    final profiles = storage.loadProfiles();
    final activeId = storage.getActiveServerId();
    ServerProfile? active;
    if (activeId != null) {
      for (final p in profiles) {
        if (p.id == activeId) {
          active = p;
          break;
        }
      }
    }
    active ??= profiles.isNotEmpty ? profiles.first : null;

    Future.microtask(() => _restoreSession(profiles, active));
    return AuthState(
      status: AuthStatus.loading,
      profiles: profiles,
      activeProfile: active,
    );
  }

  void _emit(SessionEffectEvent event) {
    ref.read(sessionEffectsHandlerProvider)(event);
  }

  Future<void> retryRestore() async {
    final storage = ref.read(serverStorageProvider);
    final profiles = storage.loadProfiles();
    final activeId = storage.getActiveServerId();
    ServerProfile? active;
    if (activeId != null) {
      for (final p in profiles) {
        if (p.id == activeId) {
          active = p;
          break;
        }
      }
    }
    active ??= profiles.isNotEmpty ? profiles.first : null;
    state = state.copyWith(
      status: AuthStatus.loading,
      profiles: profiles,
      activeProfile: active,
      clearError: true,
    );
    await _restoreSession(profiles, active);
  }

  void fallbackToLogin() {
    ref.read(activeSessionStampProvider.notifier).clear();
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      clearError: true,
    );
  }

  Future<void> _restoreSession(
    List<ServerProfile> profiles,
    ServerProfile? active,
  ) async {
    if (!ref.mounted) return;
    if (active == null) {
      ref.read(activeSessionStampProvider.notifier).clear();
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        profiles: profiles,
        clearActiveProfile: true,
        clearError: true,
      );
      return;
    }
    try {
      final storage = ref.read(serverStorageProvider);
      final session = await storage.readSession(active.id);
      if (!ref.mounted) return;
      if (session != null && session.token.isNotEmpty) {
        final stamp =
            ref.read(activeSessionStampProvider.notifier).activate(active.id);
        state = state.copyWith(
          status: AuthStatus.authenticated,
          profiles: profiles,
          activeProfile: active,
          clearError: true,
        );
        _emit(SessionEffectEvent(kind: SessionEventKind.loggedIn, stamp: stamp));
      } else {
        ref.read(activeSessionStampProvider.notifier).clear();
        state = state.copyWith(
          status: AuthStatus.unauthenticated,
          profiles: profiles,
          activeProfile: active,
          clearError: true,
        );
      }
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        status: AuthStatus.loading,
        profiles: profiles,
        activeProfile: active,
        errorMessage: '读取安全存储失败，请重试或返回登录（不会删除已保存实例）',
      );
    }
  }

  Future<bool> login({
    required String baseUrl,
    required String username,
    required String password,
    String? alias,
  }) async {
    if (state.isSubmitting) return false;
    state = state.copyWith(isSubmitting: true, clearError: true);
    final storage = ref.read(serverStorageProvider);
    final repo = ref.read(authRepositoryProvider);

    try {
      final normalizedUrl = ServerProfile.normalizeBaseUrl(baseUrl);
      final uri = Uri.tryParse(normalizedUrl);
      final trimmedUser = username.trim();
      if (normalizedUrl.isEmpty ||
          uri == null ||
          !uri.hasAuthority ||
          uri.host.trim().isEmpty) {
        state = state.copyWith(
          isSubmitting: false,
          errorMessage: '请输入合法的服务器地址（如 https://sub.example.com）',
        );
        return false;
      }
      if (trimmedUser.isEmpty || password.isEmpty) {
        state = state.copyWith(
          isSubmitting: false,
          errorMessage: '请完整填写用户名和密码',
        );
        return false;
      }

      final session = await repo.login(
        baseUrl: normalizedUrl,
        username: trimmedUser,
        password: password,
      );

      final prevServerId = state.activeProfile?.id;
      final existingProfiles = storage.loadProfiles();
      ServerProfile? matched;
      for (final p in existingProfiles) {
        if (p.baseUrl == normalizedUrl && p.username == trimmedUser) {
          matched = p;
          break;
        }
      }

      final hostFallback = uri.host;
      final profileName = (alias != null && alias.trim().isNotEmpty)
          ? alias.trim()
          : (matched?.name.isNotEmpty == true ? matched!.name : hostFallback);

      final profile = ServerProfile(
        id: matched?.id ?? _newId(),
        name: profileName,
        baseUrl: normalizedUrl,
        username: trimmedUser,
        lastSyncedAt: matched?.lastSyncedAt,
      );

      await storage.upsertProfile(profile);
      await storage.setActiveServerId(profile.id);
      await storage.saveSession(profile.id, session);

      final stamp =
          ref.read(activeSessionStampProvider.notifier).activate(profile.id);

      state = AuthState(
        status: AuthStatus.authenticated,
        profiles: storage.loadProfiles(),
        activeProfile: profile,
      );
      _emit(
        SessionEffectEvent(
          kind: prevServerId != null && prevServerId != profile.id
              ? SessionEventKind.switched
              : SessionEventKind.loggedIn,
          previousServerId: prevServerId,
          stamp: stamp,
        ),
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: e.toString(),
      );
      return false;
    }
  }

  Future<void> switchServer(ServerProfile profile) async {
    if (state.isSwitching) return;
    final previousId = state.activeProfile?.id;
    state = state.copyWith(isSwitching: true, clearError: true);

    // 立即作废旧客户端与旧会话代次（经由无环 Holder 避免 AuthController -> apiClientProvider 循环依赖）。
    ref.read(activeApiClientHolderProvider).current?.invalidateSession();
    ref.read(activeSessionStampProvider.notifier).clear();

    try {
      final storage = ref.read(serverStorageProvider);
      await storage.setActiveServerId(profile.id);
      final session = await storage.readSession(profile.id);
      final isAuthed = session != null && session.token.isNotEmpty;
      final stamp = isAuthed
          ? ref.read(activeSessionStampProvider.notifier).activate(profile.id)
          : null;

      state = AuthState(
        status: isAuthed ? AuthStatus.authenticated : AuthStatus.unauthenticated,
        profiles: storage.loadProfiles(),
        activeProfile: profile,
      );
      _emit(
        SessionEffectEvent(
          kind: SessionEventKind.switched,
          previousServerId: previousId,
          stamp: stamp,
        ),
      );
    } finally {
      if (state.isSwitching) {
        state = state.copyWith(isSwitching: false);
      }
    }
  }

  Future<void> removeServer(String serverId) async {
    final wasActive = state.activeProfile?.id == serverId;
    if (wasActive) {
      ref.read(activeApiClientHolderProvider).current?.invalidateSession();
      ref.read(activeSessionStampProvider.notifier).clear();
    }

    final storage = ref.read(serverStorageProvider);
    final cache = ref.read(snapshotCacheProvider);
    await storage.deleteProfile(serverId);
    await cache.clearForServer(serverId);

    final profiles = storage.loadProfiles();
    final activeId = storage.getActiveServerId();
    ServerProfile? active;
    if (activeId != null) {
      for (final p in profiles) {
        if (p.id == activeId) {
          active = p;
          break;
        }
      }
    }

    if (active == null) {
      state = AuthState(
        status: AuthStatus.unauthenticated,
        profiles: profiles,
      );
      _emit(
        SessionEffectEvent(
          kind: SessionEventKind.removed,
          previousServerId: serverId,
        ),
      );
      return;
    }

    final session = await storage.readSession(active.id);
    final isAuthed = session != null && session.token.isNotEmpty;
    final stamp = isAuthed
        ? ref.read(activeSessionStampProvider.notifier).activate(active.id)
        : null;
    state = AuthState(
      status: isAuthed ? AuthStatus.authenticated : AuthStatus.unauthenticated,
      profiles: profiles,
      activeProfile: active,
    );
    _emit(
      SessionEffectEvent(
        kind: SessionEventKind.removed,
        previousServerId: serverId,
        stamp: stamp,
      ),
    );
  }

  Future<void> handleUnauthorized(String serverId) async {
    if (state.activeProfile?.id != serverId) return;
    ref.read(activeSessionStampProvider.notifier).clear();
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      errorMessage: '登录已过期，请重新登录',
    );
    _emit(
      SessionEffectEvent(
        kind: SessionEventKind.unauthorized,
        previousServerId: serverId,
      ),
    );
  }

  /// K04：编辑已保存实例。
  /// - 仅改别名：零网络请求，保留 ID、会话、缓存与当前活动状态；
  /// - 改地址或用户名：必须提供新密码并先独立验证登录，验证通过才分配新 ID、写入新会话并清理旧身份隔离数据；
  /// - 编辑非活动实例绝不抢占当前活动会话。
  Future<String?> editProfile(
    ServerProfile original, {
    required String alias,
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final normalizedUrl = ServerProfile.normalizeBaseUrl(baseUrl);
    final uri = Uri.tryParse(normalizedUrl);
    final trimmedUser = username.trim();
    if (normalizedUrl.isEmpty ||
        uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        !uri.hasAuthority ||
        uri.host.trim().isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return '请输入合法的服务器地址（不含账号密码、查询参数或锚点）';
    }
    if (trimmedUser.isEmpty) {
      return '请填写用户名';
    }

    final storage = ref.read(serverStorageProvider);
    final existingProfiles = storage.loadProfiles();
    final duplicate = existingProfiles.any(
      (p) =>
          p.id != original.id &&
          p.baseUrl == normalizedUrl &&
          p.username == trimmedUser,
    );
    if (duplicate) {
      return '已存在相同地址与用户名的实例';
    }

    final nextName = alias.trim().isNotEmpty ? alias.trim() : uri.host;
    final identityChanged =
        normalizedUrl != original.baseUrl || trimmedUser != original.username;

    if (!identityChanged) {
      final updated = original.copyWith(name: nextName);
      await storage.upsertProfile(updated);
      final isActive = state.activeProfile?.id == original.id;
      state = state.copyWith(
        profiles: storage.loadProfiles(),
        activeProfile: isActive ? updated : state.activeProfile,
        clearError: true,
      );
      return null;
    }

    if (password.isEmpty) {
      return '修改服务器地址或用户名时，请输入新密码以验证身份';
    }

    final repo = ref.read(authRepositoryProvider);
    AuthSession newSession;
    try {
      newSession = await repo.login(
        baseUrl: normalizedUrl,
        username: trimmedUser,
        password: password,
      );
    } catch (e) {
      return '身份验证失败，未保存修改：$e';
    }

    final newProfile = ServerProfile(
      id: _newId(),
      name: nextName,
      baseUrl: normalizedUrl,
      username: trimmedUser,
    );
    final wasActive = state.activeProfile?.id == original.id;
    final cache = ref.read(snapshotCacheProvider);

    try {
      // 先写新凭据，成功后再提交新资料并删除旧身份记录。
      await storage.saveSession(newProfile.id, newSession);
      await storage.upsertProfile(newProfile);
    } catch (e) {
      await storage.clearSession(newProfile.id);
      return '保存新凭据失败，已保留原实例：$e';
    }

    if (wasActive) {
      ref.read(activeApiClientHolderProvider).current?.invalidateSession();
      ref.read(activeSessionStampProvider.notifier).clear();
      await storage.setActiveServerId(newProfile.id);
    }
    await storage.deleteProfile(original.id);
    await cache.clearForServer(original.id);

    if (wasActive) {
      final stamp =
          ref.read(activeSessionStampProvider.notifier).activate(newProfile.id);
      state = AuthState(
        status: AuthStatus.authenticated,
        profiles: storage.loadProfiles(),
        activeProfile: newProfile,
      );
      _emit(
        SessionEffectEvent(
          kind: SessionEventKind.switched,
          previousServerId: original.id,
          stamp: stamp,
        ),
      );
    } else {
      state = state.copyWith(
        profiles: storage.loadProfiles(),
        clearError: true,
      );
    }
    return null;
  }

  Future<void> updateActiveProfileUsername(String newUsername) async {
    final active = state.activeProfile;
    final trimmed = newUsername.trim();
    if (active == null || trimmed.isEmpty || active.username == trimmed) return;
    final updated = active.copyWith(username: trimmed);
    final storage = ref.read(serverStorageProvider);
    await storage.upsertProfile(updated);
    if (state.activeProfile?.id != active.id) return;
    state = state.copyWith(
      profiles: storage.loadProfiles(),
      activeProfile: updated,
    );
  }

  Future<void> logout() async {
    if (state.isLoggingOut) return;
    final active = state.activeProfile;
    final client = ref.read(activeApiClientHolderProvider).current;
    final storage = ref.read(serverStorageProvider);
    state = state.copyWith(isLoggingOut: true, clearError: true);

    // 立即作废会话代次，避免在途续期写回本地。
    ref.read(activeSessionStampProvider.notifier).clear();
    client?.invalidateSession();

    String? preLogoutToken;
    if (active != null) {
      try {
        preLogoutToken = (await storage.readSession(active.id))?.token;
      } catch (_) {}
      // 本地清理不依赖远端网络结果。
      await storage.clearSession(active.id);
      if (client != null) {
        await ref
            .read(authRepositoryProvider)
            .logout(client, preLogoutToken: preLogoutToken);
      }
    }

    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      isLoggingOut: false,
      clearError: true,
    );
    _emit(
      SessionEffectEvent(
        kind: SessionEventKind.loggedOut,
        previousServerId: active?.id,
      ),
    );
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

class ActiveApiClientHolder {
  ApiClient? current;
}

final activeApiClientHolderProvider = Provider<ActiveApiClientHolder>((ref) {
  return ActiveApiClientHolder();
});

final apiClientProvider = Provider<ApiClient?>((ref) {
  final active = ref.watch(
    authControllerProvider.select((s) => s.activeProfile),
  );
  final holder = ref.watch(activeApiClientHolderProvider);
  if (active == null) {
    holder.current = null;
    return null;
  }
  final tokenStore = ref.watch(tokenStoreProvider);
  final client = ApiClient(
    serverId: active.id,
    baseUrl: active.baseUrl,
    tokenStore: tokenStore,
    onUnauthorized: (serverId) =>
        ref.read(authControllerProvider.notifier).handleUnauthorized(serverId),
  );
  holder.current = client;
  ref.onDispose(() {
    client.invalidateSession();
    if (identical(holder.current, client)) {
      holder.current = null;
    }
  });
  return client;
});

final bootstrapRepositoryProvider = Provider<BootstrapRepository?>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client == null) return null;
  return BootstrapRepository(
    client: client,
    cache: ref.watch(snapshotCacheProvider),
  );
});

final subscriptionRepositoryProvider = Provider<SubscriptionRepository?>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client == null) return null;
  return SubscriptionRepository(client);
});

final dashboardRepositoryProvider = Provider<DashboardRepository?>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client == null) return null;
  return DashboardRepository(
    client: client,
    cache: ref.watch(snapshotCacheProvider),
  );
});

final configRepositoryProvider = Provider<ConfigRepository?>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client == null) return null;
  return ConfigRepository(client);
});

final logsRepositoryProvider = Provider<LogsRepository?>((ref) {
  final client = ref.watch(apiClientProvider);
  if (client == null) return null;
  return LogsRepository(client);
});

class BootstrapViewState {
  const BootstrapViewState({
    this.data,
    this.lastSyncedAt,
    this.isRefreshing = false,
    this.offlineError,
  });

  final BootstrapData? data;
  final DateTime? lastSyncedAt;
  final bool isRefreshing;
  final String? offlineError;

  BootstrapViewState copyWith({
    BootstrapData? data,
    DateTime? lastSyncedAt,
    bool? isRefreshing,
    String? offlineError,
    bool clearOfflineError = false,
  }) {
    return BootstrapViewState(
      data: data ?? this.data,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      offlineError:
          clearOfflineError ? null : (offlineError ?? this.offlineError),
    );
  }
}

enum BootstrapSyncStatus { synced, failed, superseded }

class BootstrapController extends Notifier<BootstrapViewState> {
  int _requestSeq = 0;
  CancelToken? _activeCancel;

  @override
  BootstrapViewState build() {
    ref.onDispose(() {
      _requestSeq++;
      _activeCancel?.cancel('provider_disposed');
      _activeCancel = null;
    });

    final repo = ref.watch(bootstrapRepositoryProvider);
    final authStatus = ref.watch(authControllerProvider.select((s) => s.status));
    final stamp = ref.watch(activeSessionStampProvider);
    if (repo == null || authStatus != AuthStatus.authenticated || stamp == null) {
      return const BootstrapViewState();
    }
    final cached = repo.loadCached();
    Future.microtask(refresh);
    return BootstrapViewState(
      data: cached?.data,
      lastSyncedAt: cached?.savedAt,
      isRefreshing: true,
    );
  }

  Future<void> refresh() async {
    await _refresh(waitForSchedule: false);
  }

  Future<BootstrapSyncStatus> refreshAndSyncReminders() =>
      _refresh(waitForSchedule: true);

  Future<BootstrapSyncStatus> _refresh({required bool waitForSchedule}) async {
    final repo = ref.read(bootstrapRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null) return BootstrapSyncStatus.failed;

    _activeCancel?.cancel('superseded');
    final cancel = CancelToken();
    _activeCancel = cancel;
    final seq = ++_requestSeq;
    final tickets = ref.read(requestTicketAllocatorProvider);
    final ticket = tickets.issue(stamp, 'bootstrap');

    bool isCurrent() =>
        ref.mounted &&
        seq == _requestSeq &&
        ref.read(activeSessionStampProvider) == stamp &&
        tickets.isCurrent(stamp, 'bootstrap', ticket);

    state = state.copyWith(isRefreshing: true);
    try {
      // K05：先获取网络数据，核对代次与票号通过后再写缓存和更新 UI。
      final fresh = await repo.fetch(cancelToken: cancel);
      if (!isCurrent()) return BootstrapSyncStatus.superseded;
      await repo.saveCached(fresh);
      if (!isCurrent()) return BootstrapSyncStatus.superseded;
      state = BootstrapViewState(
        data: fresh,
        lastSyncedAt: DateTime.now(),
        isRefreshing: false,
      );
      final schedule = ref.read(sessionEffectsHandlerProvider)(
        SessionEffectEvent(
          kind: SessionEventKind.refreshedBootstrap,
          stamp: stamp,
          bootstrap: fresh,
        ),
      );
      if (schedule == null) return BootstrapSyncStatus.synced;
      // 常规刷新不阻塞界面。用户修改提醒时等待同一任务，不重复排程。
      if (!waitForSchedule) {
        schedule.ignore();
        return BootstrapSyncStatus.synced;
      }
      try {
        final result = await schedule;
        if (!isCurrent()) return BootstrapSyncStatus.superseded;
        if (result.skipped) {
          return result.reason == 'disabled' || result.reason == 'unsupported_platform'
              ? BootstrapSyncStatus.synced
              : BootstrapSyncStatus.superseded;
        }
        return result.failedCount == 0
            ? BootstrapSyncStatus.synced
            : BootstrapSyncStatus.failed;
      } catch (_) {
        // 本机排程错误不能把已成功拉取的数据标成离线。
        return isCurrent()
            ? BootstrapSyncStatus.failed
            : BootstrapSyncStatus.superseded;
      }
    } catch (e) {
      if (!isCurrent() || (e is DioException && e.type == DioExceptionType.cancel)) {
        return BootstrapSyncStatus.superseded;
      }
      state = state.copyWith(
        isRefreshing: false,
        offlineError: e.toString(),
      );
      return BootstrapSyncStatus.failed;
    }
  }
}

final bootstrapControllerProvider =
    NotifierProvider<BootstrapController, BootstrapViewState>(
  BootstrapController.new,
);

class DashboardViewState {
  const DashboardViewState({
    this.stats,
    this.lastSyncedAt,
    this.isRefreshing = false,
    this.error,
  });

  final DashboardStats? stats;
  final DateTime? lastSyncedAt;
  final bool isRefreshing;
  final String? error;

  DashboardViewState copyWith({
    DashboardStats? stats,
    DateTime? lastSyncedAt,
    bool? isRefreshing,
    String? error,
    bool clearError = false,
  }) {
    return DashboardViewState(
      stats: stats ?? this.stats,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class DashboardController extends Notifier<DashboardViewState> {
  int _requestSeq = 0;
  CancelToken? _activeCancel;

  @override
  DashboardViewState build() {
    ref.onDispose(() {
      _requestSeq++;
      _activeCancel?.cancel('provider_disposed');
      _activeCancel = null;
    });

    final repo = ref.watch(dashboardRepositoryProvider);
    final authStatus = ref.watch(authControllerProvider.select((s) => s.status));
    final stamp = ref.watch(activeSessionStampProvider);
    if (repo == null || authStatus != AuthStatus.authenticated || stamp == null) {
      return const DashboardViewState();
    }
    final cached = repo.loadCached();
    Future.microtask(refresh);
    return DashboardViewState(
      stats: cached?.data,
      lastSyncedAt: cached?.savedAt,
      isRefreshing: true,
    );
  }

  Future<void> refresh() async {
    final repo = ref.read(dashboardRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null) return;

    _activeCancel?.cancel('superseded');
    final cancel = CancelToken();
    _activeCancel = cancel;
    final seq = ++_requestSeq;
    final tickets = ref.read(requestTicketAllocatorProvider);
    final ticket = tickets.issue(stamp, 'dashboard');

    bool isCurrent() =>
        ref.mounted &&
        seq == _requestSeq &&
        ref.read(activeSessionStampProvider) == stamp &&
        tickets.isCurrent(stamp, 'dashboard', ticket);

    state = state.copyWith(isRefreshing: true);
    try {
      final stats = await repo.fetch(cancelToken: cancel);
      if (!isCurrent()) return;
      await repo.saveCached(stats);
      if (!isCurrent()) return;
      state = DashboardViewState(
        stats: stats,
        lastSyncedAt: DateTime.now(),
        isRefreshing: false,
      );
      ref.read(sessionEffectsHandlerProvider)(
        SessionEffectEvent(
          kind: SessionEventKind.refreshedDashboard,
          stamp: stamp,
          dashboard: stats,
        ),
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) return;
      if (!isCurrent()) return;
      state = state.copyWith(
        isRefreshing: false,
        error: e.toString(),
      );
    } catch (e) {
      if (!isCurrent()) return;
      state = state.copyWith(
        isRefreshing: false,
        error: e.toString(),
      );
    }
  }
}

final dashboardControllerProvider =
    NotifierProvider<DashboardController, DashboardViewState>(
  DashboardController.new,
);
