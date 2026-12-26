import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/domain/widget_snapshot.dart';
import '../../core/network/api_client.dart';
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
import '../notifications/local_notification_service.dart';
import '../widgets/widget_sync_service.dart';

enum AuthStatus { loading, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    this.status = AuthStatus.loading,
    this.profiles = const [],
    this.activeProfile,
    this.errorMessage,
    this.isSubmitting = false,
  });

  final AuthStatus status;
  final List<ServerProfile> profiles;
  final ServerProfile? activeProfile;
  final String? errorMessage;
  final bool isSubmitting;

  AuthState copyWith({
    AuthStatus? status,
    List<ServerProfile>? profiles,
    ServerProfile? activeProfile,
    bool clearActiveProfile = false,
    String? errorMessage,
    bool clearError = false,
    bool? isSubmitting,
  }) {
    return AuthState(
      status: status ?? this.status,
      profiles: profiles ?? this.profiles,
      activeProfile:
          clearActiveProfile ? null : (activeProfile ?? this.activeProfile),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      isSubmitting: isSubmitting ?? this.isSubmitting,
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

  Future<void> _restoreSession(
    List<ServerProfile> profiles,
    ServerProfile? active,
  ) async {
    if (active == null) {
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        profiles: profiles,
        clearActiveProfile: true,
      );
      return;
    }
    final storage = ref.read(serverStorageProvider);
    final session = await storage.readSession(active.id);
    if (session != null && session.token.isNotEmpty) {
      state = state.copyWith(
        status: AuthStatus.authenticated,
        profiles: profiles,
        activeProfile: active,
        clearError: true,
      );
    } else {
      state = state.copyWith(
        status: AuthStatus.unauthenticated,
        profiles: profiles,
        activeProfile: active,
      );
    }
  }

  Future<bool> login({
    required String baseUrl,
    required String username,
    required String password,
    String? alias,
  }) async {
    state = state.copyWith(isSubmitting: true, clearError: true);
    final storage = ref.read(serverStorageProvider);
    final repo = ref.read(authRepositoryProvider);

    try {
      final normalizedUrl = ServerProfile.normalizeBaseUrl(baseUrl);
      final trimmedUser = username.trim();
      if (normalizedUrl.isEmpty || trimmedUser.isEmpty || password.isEmpty) {
        state = state.copyWith(
          isSubmitting: false,
          errorMessage: '请完整填写服务器地址、用户名和密码',
        );
        return false;
      }

      final session = await repo.login(
        baseUrl: normalizedUrl,
        username: trimmedUser,
        password: password,
      );

      final existingProfiles = storage.loadProfiles();
      ServerProfile? matched;
      for (final p in existingProfiles) {
        if (p.baseUrl == normalizedUrl && p.username == trimmedUser) {
          matched = p;
          break;
        }
      }

      final hostFallback = Uri.tryParse(normalizedUrl)?.host ?? normalizedUrl;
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

      state = AuthState(
        status: AuthStatus.authenticated,
        profiles: storage.loadProfiles(),
        activeProfile: profile,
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
    final storage = ref.read(serverStorageProvider);
    await storage.setActiveServerId(profile.id);
    final session = await storage.readSession(profile.id);
    state = state.copyWith(
      profiles: storage.loadProfiles(),
      activeProfile: profile,
      status: (session != null && session.token.isNotEmpty)
          ? AuthStatus.authenticated
          : AuthStatus.unauthenticated,
      clearError: true,
    );
  }

  Future<void> removeServer(String serverId) async {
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
      return;
    }
    final session = await storage.readSession(active.id);
    state = AuthState(
      status: (session != null && session.token.isNotEmpty)
          ? AuthStatus.authenticated
          : AuthStatus.unauthenticated,
      profiles: profiles,
      activeProfile: active,
    );
  }

  Future<void> handleUnauthorized(String serverId) async {
    if (state.activeProfile?.id != serverId) return;
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      errorMessage: '登录已过期，请重新登录',
    );
  }

  Future<void> updateActiveProfileUsername(String newUsername) async {
    final active = state.activeProfile;
    final trimmed = newUsername.trim();
    if (active == null || trimmed.isEmpty || active.username == trimmed) return;
    final updated = active.copyWith(username: trimmed);
    final storage = ref.read(serverStorageProvider);
    await storage.upsertProfile(updated);
    state = state.copyWith(
      profiles: storage.loadProfiles(),
      activeProfile: updated,
    );
  }

  Future<void> logout() async {
    final active = state.activeProfile;
    if (active != null) {
      final client = ref.read(apiClientProvider);
      if (client != null) {
        await ref.read(authRepositoryProvider).logout(client);
      }
      await ref.read(serverStorageProvider).clearSession(active.id);
    }
    state = state.copyWith(
      status: AuthStatus.unauthenticated,
      clearError: true,
    );
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

final apiClientProvider = Provider<ApiClient?>((ref) {
  final active = ref.watch(
    authControllerProvider.select((s) => s.activeProfile),
  );
  if (active == null) return null;
  final tokenStore = ref.watch(tokenStoreProvider);
  return ApiClient(
    serverId: active.id,
    baseUrl: active.baseUrl,
    tokenStore: tokenStore,
    onUnauthorized: (serverId) =>
        ref.read(authControllerProvider.notifier).handleUnauthorized(serverId),
  );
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

class BootstrapController extends Notifier<BootstrapViewState> {
  @override
  BootstrapViewState build() {
    final repo = ref.watch(bootstrapRepositoryProvider);
    final authStatus = ref.watch(authControllerProvider.select((s) => s.status));
    if (repo == null || authStatus != AuthStatus.authenticated) {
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
    final repo = ref.read(bootstrapRepositoryProvider);
    if (repo == null) return;
    state = state.copyWith(isRefreshing: true);
    try {
      final fresh = await repo.fetchAndCache();
      state = BootstrapViewState(
        data: fresh,
        lastSyncedAt: DateTime.now(),
        isRefreshing: false,
      );
      unawaited(
        ref.read(localNotificationServiceProvider).syncSchedule(
              subscriptions: fresh.subscriptions,
              notificationHours: fresh.config.notificationHours,
              timezone: fresh.timezone,
            ),
      );
      final dashboard = ref.read(dashboardControllerProvider).stats;
      unawaited(
        ref.read(widgetSyncServiceProvider).sync(
              WidgetSnapshot.fromAppData(
                bootstrap: fresh,
                dashboard: dashboard,
              ),
            ),
      );
    } catch (e) {
      state = state.copyWith(
        isRefreshing: false,
        offlineError: e.toString(),
      );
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
  @override
  DashboardViewState build() {
    final repo = ref.watch(dashboardRepositoryProvider);
    final authStatus = ref.watch(authControllerProvider.select((s) => s.status));
    if (repo == null || authStatus != AuthStatus.authenticated) {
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
    if (repo == null) return;
    state = state.copyWith(isRefreshing: true);
    try {
      final stats = await repo.fetchAndCache();
      state = DashboardViewState(
        stats: stats,
        lastSyncedAt: DateTime.now(),
        isRefreshing: false,
      );
      final bootstrap = ref.read(bootstrapControllerProvider).data;
      if (bootstrap != null) {
        unawaited(
          ref.read(widgetSyncServiceProvider).sync(
                WidgetSnapshot.fromAppData(
                  bootstrap: bootstrap,
                  dashboard: stats,
                ),
              ),
        );
      }
    } catch (e) {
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
