import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/reminder_rule.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/notifications/local_notification_service.dart';
import 'package:substracker_app/features/settings/local_notify_settings_screen.dart';

class _UnknownHealthService extends LocalNotificationService {
  _UnknownHealthService(super.prefs);

  @override
  Future<DeviceNotificationHealth> checkDeviceHealth() async {
    return const DeviceNotificationHealth(
      platform: 'android',
      isUnknown: true,
    );
  }
}

class _FakeBootstrap extends BootstrapController {
  _FakeBootstrap(this._data);
  final BootstrapData _data;
  @override
  BootstrapViewState build() => BootstrapViewState(data: _data);
  @override
  Future<void> refresh() async {}
}

void main() {
  testWidgets('LocalNotifySettingsScreen renders controls, health checks, and reminder preview',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final futureDate =
        DateTime.now().toUtc().add(const Duration(days: 5)).toIso8601String();

    final data = BootstrapData(
      version: '3.0.0',
      serverTime: DateTime.now().toUtc().toIso8601String(),
      timezone: 'Asia/Shanghai',
      config: const SafeConfig({
        'NOTIFICATION_HOURS': ['09:30'],
      }),
      categories: const [],
      subscriptions: [
        Subscription(
          id: 'sub-preview-1',
          name: 'iCloud+',
          expiryDate: futureDate,
          amount: 21,
          currency: 'CNY',
          isActive: true,
          reminderRules: const [
            ReminderRule(
              id: 'r1',
              type: 'before_expiry',
              value: 2,
              unit: 'days',
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          bootstrapControllerProvider.overrideWith(() => _FakeBootstrap(data)),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.dark,
          ),
          home: const LocalNotifySettingsScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('本地通知与小组件'), findsOneWidget);
    expect(find.text('启用本机精准到期提醒'), findsOneWidget);
    expect(find.text('发送本地测试通知'), findsOneWidget);
    expect(find.text('同步桌面小组件'), findsOneWidget);
    expect(find.text('系统通知权限'), findsOneWidget);
    expect(find.textContaining('iCloud+'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(prefs.getBool('subs_local_notifications_enabled'), isTrue);
  });

  testWidgets('disables reschedule when off and displays unknown health state',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'subs_local_notifications_enabled': false,
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          localNotificationServiceProvider.overrideWithValue(
            _UnknownHealthService(prefs),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const LocalNotifySettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('检测状态未知'), findsWidgets);
    final resyncBtn = tester.widget<OutlinedButton>(
      find.byKey(const Key('resync_local_reminders_button')),
    );
    expect(resyncBtn.onPressed, isNull);
  });
}
