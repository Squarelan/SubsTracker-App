import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

import '../../core/theme/theme_controller.dart';

const _kBiometricLockKey = 'subs_biometric_lock_enabled';

/// Android 系统 BiometricPrompt 统一中文本地化文案（保留设备密码/PIN/图案回退）。
const AndroidAuthMessages kAndroidAppLockAuthMessages = AndroidAuthMessages(
  signInTitle: '身份验证',
  signInHint: '请验证你的身份',
  cancelButton: '取消',
);

/// 统一的应用锁四类触发场景提示文案。
const String kAppLockEnableReason = '请验证身份以开启 SubsTracker 应用锁';
const String kAppLockColdStartReason = '请验证身份以解锁 SubsTracker';
const String kAppLockResumeReason = '返回应用，请验证身份以解锁 SubsTracker';
const String kAppLockRetryReason = '请验证身份以解锁 SubsTracker';

enum AppLockAuthStatus { success, cancelled, lockedOut, unavailable, error }

class AppLockAuthResult {
  const AppLockAuthResult(this.status, {this.message});

  final AppLockAuthStatus status;
  final String? message;

  bool get isSuccess => status == AppLockAuthStatus.success;
}

abstract class BiometricAuthAdapter {
  Future<bool> isAvailable();
  Future<AppLockAuthResult> authenticate(String reason);
}

class _SystemBiometricAdapter implements BiometricAuthAdapter {
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      return supported || canCheck;
    } on LocalAuthException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<AppLockAuthResult> authenticate(String reason) async {
    try {
      final ok = await _auth.authenticate(
        localizedReason: reason,
        authMessages: const [kAndroidAppLockAuthMessages],
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
      return ok
          ? const AppLockAuthResult(AppLockAuthStatus.success)
          : const AppLockAuthResult(
              AppLockAuthStatus.cancelled,
              message: '身份验证已取消，请重试',
            );
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled =>
          const AppLockAuthResult(
            AppLockAuthStatus.cancelled,
            message: '已取消解锁，点击按钮重试',
          ),
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout =>
          const AppLockAuthResult(
            AppLockAuthStatus.lockedOut,
            message: '生物识别已临时锁定，请稍后重试或退出重登',
          ),
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.noCredentialsSet =>
          const AppLockAuthResult(
            AppLockAuthStatus.unavailable,
            message: '当前设备未配置可用的生物识别或锁屏凭据',
          ),
        _ => const AppLockAuthResult(
            AppLockAuthStatus.error,
            message: '身份验证失败，请重试',
          ),
      };
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      if (code.contains('lockout')) {
        return const AppLockAuthResult(
          AppLockAuthStatus.lockedOut,
          message: '生物识别已临时锁定，请稍后重试',
        );
      }
      if (code.contains('notavailable') || code.contains('notenrolled')) {
        return const AppLockAuthResult(
          AppLockAuthStatus.unavailable,
          message: '当前设备不支持生物识别或未录入指纹/面容',
        );
      }
      return const AppLockAuthResult(
        AppLockAuthStatus.error,
        message: '身份验证异常，请重试',
      );
    } catch (_) {
      return const AppLockAuthResult(
        AppLockAuthStatus.error,
        message: '身份验证异常，请重试',
      );
    }
  }
}

final biometricAuthAdapterProvider = Provider<BiometricAuthAdapter>((ref) {
  return _SystemBiometricAdapter();
});

final appLockClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// 实时暴露当前应用是否处于锁屏遮罩状态（供深链延迟消费使用）。
class AppLockLockedController extends Notifier<bool> {
  @override
  bool build() => ref.watch(appLockControllerProvider);

  void setLocked(bool locked) {
    state = locked;
  }
}

final appLockLockedProvider =
    NotifierProvider<AppLockLockedController, bool>(
  AppLockLockedController.new,
);

class AppLockController extends Notifier<bool> {
  BiometricAuthAdapter get _adapter => ref.read(biometricAuthAdapterProvider);

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(_kBiometricLockKey) ?? false;
  }

  Future<bool> canUseBiometrics() => _adapter.isAvailable();

  Future<AppLockAuthResult> authenticateDetailed(String reason) =>
      _adapter.authenticate(reason);

  Future<bool> authenticate(String reason) async =>
      (await _adapter.authenticate(reason)).isSuccess;

  Future<String?> setEnabled(bool enabled) async {
    if (!enabled) {
      state = false;
      ref.read(appLockLockedProvider.notifier).setLocked(false);
      await ref.read(sharedPreferencesProvider).setBool(_kBiometricLockKey, false);
      return null;
    }
    final available = await canUseBiometrics();
    if (!available) {
      return '当前设备不支持生物识别或未录入指纹/面容';
    }
    final res = await authenticateDetailed(kAppLockEnableReason);
    if (!res.isSuccess) {
      return res.message ?? '身份验证未通过，未开启应用锁';
    }
    state = true;
    await ref.read(sharedPreferencesProvider).setBool(_kBiometricLockKey, true);
    return null;
  }
}

final appLockControllerProvider =
    NotifierProvider<AppLockController, bool>(AppLockController.new);
