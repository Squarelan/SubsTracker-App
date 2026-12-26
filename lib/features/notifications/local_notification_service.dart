import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/domain/date_utils.dart';
import '../../core/domain/local_reminder_scheduler.dart';
import '../../core/theme/theme_controller.dart';
import '../../data/models/subscription.dart';

const kLocalNotificationsEnabledKey = 'subs_local_notifications_enabled';
const _kDeviceOpsChannel = MethodChannel('dev.sqdevs.substracker/device_ops');
const _kReminderChannelId = 'substracker_reminders';
const _kReminderChannelName = '订阅到期提醒';
const _kReminderChannelDesc = '按服务端规则在本地准时发送的订阅到期与逾期提醒';

/// 设备通知与后台保活健康状态。
class DeviceNotificationHealth {
  const DeviceNotificationHealth({
    this.notificationsEnabled = true,
    this.exactAlarmsAllowed = true,
    this.ignoringBatteryOptimizations = true,
    this.platform = 'other',
  });

  final bool notificationsEnabled;
  final bool exactAlarmsAllowed;
  final bool ignoringBatteryOptimizations;
  final String platform;

  bool get isHealthy =>
      notificationsEnabled && exactAlarmsAllowed && ignoringBatteryOptimizations;
}

class LocalNotificationService {
  LocalNotificationService(this._prefs);

  final SharedPreferences _prefs;
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;

  bool get isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  int get platformMaxSlots => isIOS ? 60 : 120;

  bool get isEnabled => _prefs.getBool(kLocalNotificationsEnabledKey) ?? false;

  Future<void> setEnabled(bool enabled) async {
    await _prefs.setBool(kLocalNotificationsEnabledKey, enabled);
    if (!enabled && isMobilePlatform) {
      await cancelAll();
    }
  }

  Future<void> initialize({
    void Function(String? payload)? onTapPayload,
  }) async {
    if (_initialized || !isMobilePlatform) return;
    ensureTimeZonesInitialized();

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          onTapPayload?.call(response.payload);
        },
      );
      _initialized = true;

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        onTapPayload?.call(launchDetails?.notificationResponse?.payload);
      }
    } catch (e) {
      debugPrint('LocalNotificationService.initialize error: $e');
    }
  }

  Future<bool> requestPermissions() async {
    if (!isMobilePlatform) return true;
    try {
      if (isAndroid) {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        final notifGranted =
            await android?.requestNotificationsPermission() ?? true;
        await android?.requestExactAlarmsPermission();
        return notifGranted;
      }
      if (isIOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final granted = await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
    } catch (e) {
      debugPrint('LocalNotificationService.requestPermissions error: $e');
    }
    return false;
  }

  NotificationDetails _notificationDetails() {
    return const NotificationDetails(
      android: AndroidNotificationDetails(
        _kReminderChannelId,
        _kReminderChannelName,
        channelDescription: _kReminderChannelDesc,
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentSound: true,
      ),
    );
  }

  Future<void> cancelAll() async {
    if (!isMobilePlatform) return;
    try {
      await _plugin.cancelAllPendingNotifications();
    } catch (e) {
      debugPrint('LocalNotificationService.cancelAll error: $e');
    }
  }

  Future<int> syncSchedule({
    required List<Subscription> subscriptions,
    required List<String> notificationHours,
    required String timezone,
    bool force = false,
  }) async {
    if (!isMobilePlatform) return 0;
    if (!force && !isEnabled) return 0;

    if (!_initialized) {
      await initialize();
    }

    final plan = buildLocalReminderPlan(
      subscriptions: subscriptions,
      notificationHours: notificationHours,
      timezone: timezone,
      now: DateTime.now().toUtc(),
      maxSlots: platformMaxSlots,
    );

    try {
      await _plugin.cancelAllPendingNotifications();
    } catch (e) {
      debugPrint('LocalNotificationService.cancelAllPending error: $e');
    }

    final details = _notificationDetails();
    var scheduledCount = 0;

    for (final item in plan) {
      final tzDate = tz.TZDateTime.from(item.scheduledAtUtc, tz.UTC);
      try {
        await _plugin.zonedSchedule(
          id: item.id,
          title: item.title,
          body: item.body,
          scheduledDate: tzDate,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: item.deepLink,
        );
        scheduledCount++;
      } catch (e) {
        if (isAndroid) {
          try {
            await _plugin.zonedSchedule(
              id: item.id,
              title: item.title,
              body: item.body,
              scheduledDate: tzDate,
              notificationDetails: details,
              androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              payload: item.deepLink,
            );
            scheduledCount++;
          } catch (fallbackErr) {
            debugPrint('Fallback zonedSchedule failed: $fallbackErr');
          }
        } else {
          debugPrint('zonedSchedule failed: $e');
        }
      }
    }
    return scheduledCount;
  }

  Future<void> sendLocalTestNotification() async {
    if (!isMobilePlatform) return;
    if (!_initialized) {
      await initialize();
    }
    await _plugin.show(
      id: 990001,
      title: 'SubsTracker 本地提醒测试',
      body: '通知通道工作正常，点击将跳转至日志中心',
      notificationDetails: _notificationDetails(),
      payload: 'substracker://logs',
    );
  }

  Future<DeviceNotificationHealth> checkDeviceHealth() async {
    if (isAndroid) {
      try {
        final raw = await _kDeviceOpsChannel.invokeMapMethod<String, dynamic>(
          'checkHealth',
        );
        if (raw != null) {
          return DeviceNotificationHealth(
            notificationsEnabled: raw['notificationsEnabled'] != false,
            exactAlarmsAllowed: raw['exactAlarmsAllowed'] != false,
            ignoringBatteryOptimizations:
                raw['ignoringBatteryOptimizations'] != false,
            platform: 'android',
          );
        }
      } catch (e) {
        debugPrint('checkHealth android error: $e');
      }
      return const DeviceNotificationHealth(platform: 'android');
    }

    if (isIOS) {
      try {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final perms = await ios?.checkPermissions();
        final enabled = perms?.isEnabled ?? false;
        return DeviceNotificationHealth(
          notificationsEnabled: enabled,
          exactAlarmsAllowed: true,
          ignoringBatteryOptimizations: true,
          platform: 'ios',
        );
      } catch (e) {
        debugPrint('checkHealth ios error: $e');
      }
      return const DeviceNotificationHealth(platform: 'ios');
    }

    return const DeviceNotificationHealth(platform: 'other');
  }

  Future<void> openSystemSettings(String target) async {
    if (!isMobilePlatform) return;
    try {
      await _kDeviceOpsChannel.invokeMethod<void>(
        'openSettings',
        {'target': target},
      );
    } catch (e) {
      debugPrint('openSettings($target) error: $e');
    }
  }
}

final localNotificationServiceProvider =
    Provider<LocalNotificationService>((ref) {
  return LocalNotificationService(ref.watch(sharedPreferencesProvider));
});

class LocalNotificationsEnabledController extends Notifier<bool> {
  @override
  bool build() => ref.watch(localNotificationServiceProvider).isEnabled;

  Future<void> setEnabled(bool enabled) async {
    await ref.read(localNotificationServiceProvider).setEnabled(enabled);
    state = enabled;
  }
}

final localNotificationsEnabledProvider =
    NotifierProvider<LocalNotificationsEnabledController, bool>(
  LocalNotificationsEnabledController.new,
);
