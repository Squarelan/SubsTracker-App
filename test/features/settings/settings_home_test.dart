import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/app_update.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/features/settings/settings_screen.dart';
import 'package:substracker_app/features/update/update_service.dart';

class _PresetUpdateController extends UpdateController {
  _PresetUpdateController(this._preset);

  final UpdateState _preset;

  @override
  UpdateState build() => _preset;
}

AppUpdateInfo _sampleUpdate() => AppUpdateInfo(
      currentVersion: '1.0.0',
      latestVersion: '1.1.0',
      hasUpdate: true,
      releaseTitle: 'v1.1.0',
      releaseNotes: 'notes',
      releaseUrl: 'https://example.invalid/release',
      publishedAt: DateTime.utc(2026, 12, 1),
      assets: const [],
    );

void main() {
  testWidgets(
      'SettingsScreen shows exact 5 groups and hides badge for ignored update',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          updateControllerProvider.overrideWith(
            () => _PresetUpdateController(
              UpdateState(info: _sampleUpdate(), ignoredVersion: '1.1.0'),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final listView = find.byType(Scrollable).first;
    expect(find.text('账号与服务器'), findsOneWidget);
    expect(find.text('通知与小组件'), findsOneWidget);
    expect(find.text('外观'), findsOneWidget);
    final lunarSwitch = tester.widget<SwitchListTile>(
      find.byKey(const Key('show_lunar_switch')),
    );
    expect(lunarSwitch.onChanged, isNull);

    await tester.scrollUntilVisible(
      find.text('数据与集成'),
      300,
      scrollable: listView,
    );
    expect(find.text('数据与集成'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('关于'),
      300,
      scrollable: listView,
    );
    expect(find.text('关于'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('退出当前实例'),
      300,
      scrollable: listView,
    );
    expect(find.text('退出当前实例'), findsOneWidget);
    expect(find.text('新版本'), findsNothing);
  });

  testWidgets('SettingsScreen shows badge for unignored update',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          updateControllerProvider.overrideWith(
            () => _PresetUpdateController(
              UpdateState(info: _sampleUpdate()),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('新版本'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('新版本'), findsOneWidget);
  });
}
