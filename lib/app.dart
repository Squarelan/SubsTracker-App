import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/routing/app_router.dart';
import 'core/routing/deep_link_controller.dart';
import 'core/routing/session_bindings.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'features/auth/app_lock_gate.dart';
import 'features/notifications/local_notification_service.dart';
import 'features/update/update_service.dart';
import 'features/widgets/widget_sync_service.dart';

class SubsTrackerApp extends ConsumerStatefulWidget {
  const SubsTrackerApp({super.key});

  @override
  ConsumerState<SubsTrackerApp> createState() => _SubsTrackerAppState();
}

class _SubsTrackerAppState extends ConsumerState<SubsTrackerApp> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      final deepLinks = ref.read(deepLinkControllerProvider.notifier);
      unawaited(deepLinks.initialize());
      unawaited(
        ref.read(localNotificationServiceProvider).initialize(
              onTapPayload: deepLinks.handleRawPayload,
            ),
      );
      unawaited(ref.read(widgetSyncServiceProvider).init());
      unawaited(
        ref.read(updateControllerProvider.notifier).checkForUpdates(silent: true),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final themeSettings = ref.watch(themeControllerProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'SubsTracker',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(
        preset: themeSettings.preset,
        brightness: Brightness.light,
      ),
      darkTheme: AppTheme.build(
        preset: themeSettings.preset,
        brightness: Brightness.dark,
      ),
      themeMode: themeSettings.themeMode,
      routerConfig: router,
      builder: (context, child) => SessionBindings(
        child: AppLockGate(
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
