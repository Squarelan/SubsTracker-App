import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../../core/theme/theme_controller.dart';

const _kBiometricLockKey = 'subs_biometric_lock_enabled';

class AppLockController extends Notifier<bool> {
  final LocalAuthentication _auth = LocalAuthentication();

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(_kBiometricLockKey) ?? false;
  }

  Future<bool> canUseBiometrics() async {
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      return supported || canCheck;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
    } on PlatformException {
      return false;
    }
  }

  Future<String?> setEnabled(bool enabled) async {
    if (!enabled) {
      state = false;
      await ref.read(sharedPreferencesProvider).setBool(_kBiometricLockKey, false);
      return null;
    }
    final available = await canUseBiometrics();
    if (!available) {
      return '当前设备不支持生物识别或未录入指纹/面容';
    }
    final ok = await authenticate('验证身份以开启 SubsTracker 应用锁');
    if (!ok) {
      return '身份验证未通过，未开启应用锁';
    }
    state = true;
    await ref.read(sharedPreferencesProvider).setBool(_kBiometricLockKey, true);
    return null;
  }
}

final appLockControllerProvider =
    NotifierProvider<AppLockController, bool>(AppLockController.new);
