import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/domain/date_utils.dart';
import 'core/routing/session_bindings.dart';
import 'core/theme/theme_controller.dart';
import 'core/widgets/liquid_glass.dart';
import 'features/auth/session_effects.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ensureTimeZonesInitialized();
  unawaited(LiquidGlassShaderCache.preload());
  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        sessionEffectsHandlerProvider.overrideWith(buildSessionEffectsHandler),
      ],
      child: const SubsTrackerApp(),
    ),
  );
}
