import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/app.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/server_profile.dart';

class _EmptyTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}

  @override
  Future<AuthSession?> readSession(String serverId) async => null;

  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

void main() {
  testWidgets('unauthenticated boot shows Login screen and applies theme preset',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        tokenStoreProvider.overrideWithValue(_EmptyTokenStore()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SubsTrackerApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('登录 SubsTracker'), findsOneWidget);
    expect(find.text('登录并同步'), findsOneWidget);

    await container
        .read(themeControllerProvider.notifier)
        .setPreset(AppThemePreset.warmBlack);
    await container
        .read(themeControllerProvider.notifier)
        .setThemeMode(ThemeMode.dark);
    await tester.pumpAndSettle();

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.themeMode, ThemeMode.dark);
    expect(materialApp.darkTheme?.colorScheme.primary, const Color(0xFFFBBF24));
    expect(materialApp.darkTheme?.scaffoldBackgroundColor, const Color(0xFF0C0907));
  });
}
