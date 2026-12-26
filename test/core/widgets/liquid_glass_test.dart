import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/core/widgets/liquid_glass.dart';

void main() {
  test('AppTheme unifies buttons and chips to StadiumBorder pill shape', () {
    final theme = AppTheme.build(
      preset: AppThemePreset.classicBlueBlack,
      brightness: Brightness.dark,
    );

    expect(theme.filledButtonTheme.style?.shape?.resolve({}), isA<StadiumBorder>());
    expect(theme.outlinedButtonTheme.style?.shape?.resolve({}), isA<StadiumBorder>());
    expect(theme.textButtonTheme.style?.shape?.resolve({}), isA<StadiumBorder>());
    expect(theme.elevatedButtonTheme.style?.shape?.resolve({}), isA<StadiumBorder>());
    expect(theme.floatingActionButtonTheme.shape, isA<StadiumBorder>());
    expect(theme.chipTheme.shape, isA<StadiumBorder>());
  });

  testWidgets('LiquidGlassSurface renders child cleanly in glass and solid modes', (tester) async {
    SharedPreferences.setMockInitialValues({'subs_theme_glass': true});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const Scaffold(
            body: Center(
              child: LiquidGlassSurface(
                padding: EdgeInsets.all(16),
                child: Text('Glass Content'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Glass Content'), findsOneWidget);

    await prefs.setBool('subs_theme_glass', false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.light,
          ),
          home: const Scaffold(
            body: Center(
              child: LiquidGlassSurface(
                borderRadius: 20,
                padding: EdgeInsets.all(16),
                child: Text('Solid Content'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Solid Content'), findsOneWidget);
  });
}
