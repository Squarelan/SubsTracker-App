import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';

const _kThemePresetKey = 'subs_theme_preset';
const _kThemeModeKey = 'subs_theme_mode';
const _kGlassEnabledKey = 'subs_theme_glass';

@immutable
class ThemeSettings {
  const ThemeSettings({
    this.preset = AppThemePreset.vercelBlack,
    this.themeMode = ThemeMode.dark,
    this.glassEnabled = true,
  });

  final AppThemePreset preset;
  final ThemeMode themeMode;
  final bool glassEnabled;

  ThemeSettings copyWith({
    AppThemePreset? preset,
    ThemeMode? themeMode,
    bool? glassEnabled,
  }) {
    return ThemeSettings(
      preset: preset ?? this.preset,
      themeMode: themeMode ?? this.themeMode,
      glassEnabled: glassEnabled ?? this.glassEnabled,
    );
  }
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPreferencesProvider must be overridden in ProviderScope.',
  );
});

class ThemeController extends Notifier<ThemeSettings> {
  @override
  ThemeSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final preset = AppThemePreset.fromId(prefs.getString(_kThemePresetKey));
    final modeStr = prefs.getString(_kThemeModeKey);
    final mode = switch (modeStr) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.system,
    };
    final glass = prefs.getBool(_kGlassEnabledKey) ?? true;
    return ThemeSettings(preset: preset, themeMode: mode, glassEnabled: glass);
  }

  Future<void> setPreset(AppThemePreset preset) async {
    state = state.copyWith(preset: preset);
    await ref.read(sharedPreferencesProvider).setString(
          _kThemePresetKey,
          preset.id,
        );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await ref.read(sharedPreferencesProvider).setString(_kThemeModeKey, value);
  }

  Future<void> setGlassEnabled(bool enabled) async {
    state = state.copyWith(glassEnabled: enabled);
    await ref
        .read(sharedPreferencesProvider)
        .setBool(_kGlassEnabledKey, enabled);
  }
}

final themeControllerProvider =
    NotifierProvider<ThemeController, ThemeSettings>(ThemeController.new);
