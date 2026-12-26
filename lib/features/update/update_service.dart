import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/domain/app_update.dart';
import '../../core/theme/theme_controller.dart';

const String kGithubRepo = 'Squarelan/SubsTracker-App';
const String kLatestReleaseApiUrl =
    'https://api.github.com/repos/$kGithubRepo/releases/latest';
const String kReleasesPageUrl = 'https://github.com/$kGithubRepo/releases';

const String _kIgnoredVersionKey = 'subs_update_ignored_version';
const String _kLastCheckedMsKey = 'subs_update_last_checked_ms';
const Duration _kSilentCheckCooldown = Duration(hours: 12);

class UpdateService {
  UpdateService({
    Dio? dio,
    Future<String> Function()? currentVersionLoader,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 12),
                headers: const {
                  'Accept': 'application/vnd.github+json',
                },
              ),
            ),
        _currentVersionLoader = currentVersionLoader ?? _loadInstalledVersion;

  final Dio _dio;
  final Future<String> Function() _currentVersionLoader;

  static Future<String> _loadInstalledVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) return info.version.trim();
    } catch (_) {
      // Fallback in tests or unsupported platforms
    }
    return '1.0.0';
  }

  Future<String> getCurrentVersion() => _currentVersionLoader();

  Future<AppUpdateInfo> checkLatest() async {
    final currentVersion = await _currentVersionLoader();
    final response = await _dio.get<dynamic>(kLatestReleaseApiUrl);
    final data = response.data;
    if (data is! Map) {
      throw const FormatException('发行版响应格式异常');
    }
    return AppUpdateInfo.fromGithubReleaseJson(
      json: Map<String, dynamic>.from(data),
      currentVersion: currentVersion,
    );
  }
}

final updateServiceProvider = Provider<UpdateService>((ref) {
  return UpdateService();
});

final appVersionProvider = FutureProvider<String>((ref) {
  return ref.watch(updateServiceProvider).getCurrentVersion();
});

class UpdateState {
  const UpdateState({
    this.isChecking = false,
    this.info,
    this.error,
    this.ignoredVersion,
  });

  final bool isChecking;
  final AppUpdateInfo? info;
  final String? error;
  final String? ignoredVersion;

  bool get hasUnignoredUpdate =>
      info != null &&
      info!.hasUpdate &&
      info!.latestVersion != ignoredVersion;

  UpdateState copyWith({
    bool? isChecking,
    AppUpdateInfo? info,
    String? error,
    bool clearError = false,
    String? ignoredVersion,
  }) {
    return UpdateState(
      isChecking: isChecking ?? this.isChecking,
      info: info ?? this.info,
      error: clearError ? null : (error ?? this.error),
      ignoredVersion: ignoredVersion ?? this.ignoredVersion,
    );
  }
}

class UpdateController extends Notifier<UpdateState> {
  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  UpdateState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return UpdateState(
      ignoredVersion: prefs.getString(_kIgnoredVersionKey),
    );
  }

  Future<AppUpdateInfo?> checkForUpdates({bool silent = false}) async {
    if (state.isChecking) return state.info;
    if (silent) {
      final lastMs = _prefs.getInt(_kLastCheckedMsKey);
      if (lastMs != null) {
        final elapsed = DateTime.now()
            .difference(DateTime.fromMillisecondsSinceEpoch(lastMs));
        if (elapsed < _kSilentCheckCooldown) {
          return state.info;
        }
      }
    }

    state = state.copyWith(isChecking: true, clearError: true);
    try {
      final info = await ref.read(updateServiceProvider).checkLatest();
      await _prefs.setInt(
        _kLastCheckedMsKey,
        DateTime.now().millisecondsSinceEpoch,
      );
      state = state.copyWith(
        isChecking: false,
        info: info,
        clearError: true,
      );
      return info;
    } catch (e) {
      state = state.copyWith(
        isChecking: false,
        error: e.toString(),
      );
      return null;
    }
  }

  Future<void> ignoreVersion(String version) async {
    await _prefs.setString(_kIgnoredVersionKey, version);
    state = state.copyWith(ignoredVersion: version);
  }
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateState>(UpdateController.new);
