import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/subscription.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/auth/login_screen.dart';
import '../../features/auth/startup_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/logs/logs_screen.dart';
import '../../features/settings/account_security_screen.dart';
import '../../features/settings/backup_restore_screen.dart';
import '../../features/settings/channel_detail_screen.dart';
import '../../features/settings/channels_list_screen.dart';
import '../../features/settings/local_notify_settings_screen.dart';
import '../../features/settings/mcp_api_settings_screen.dart';
import '../../features/settings/navigation_settings_screen.dart';
import '../../features/settings/schedule_settings_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/shell/main_shell.dart';
import '../../features/subscriptions/subscription_edit_loader.dart';
import '../../features/subscriptions/subscription_form_screen.dart';
import '../../features/subscriptions/subscription_history_screen.dart';
import '../../features/subscriptions/subscription_workspace.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final rootNavigatorKey = GlobalKey<NavigatorState>();

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = _RouterRefreshNotifier();
  ref.listen<AuthStatus>(
    authControllerProvider.select((s) => s.status),
    (_, _) => notifier.refresh(),
  );
  ref.onDispose(notifier.dispose);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/subscriptions',
    refreshListenable: notifier,
    redirect: (context, state) {
      final status = ref.read(authControllerProvider).status;
      final loc = state.matchedLocation;

      if (status == AuthStatus.loading) {
        return loc == '/splash' ? null : '/splash';
      }
      if (status == AuthStatus.unauthenticated) {
        return loc == '/login' ? null : '/login';
      }
      if (loc == '/login' || loc == '/splash' || loc == '/') {
        return '/subscriptions';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (_, _) => const StartupScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (_, _) => const LoginScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            MainShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/subscriptions',
                builder: (_, state) => SubscriptionWorkspace(
                  initialQuick: state.uri.queryParameters['quick'],
                  routeSelectedId: null,
                  isDetailRoute: false,
                ),
                routes: [
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'new',
                    builder: (_, state) => SubscriptionFormScreen(
                      cloneFrom: state.extra is Subscription
                          ? state.extra as Subscription
                          : null,
                    ),
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'history/archived',
                    builder: (_, _) => const SubscriptionHistoryScreen(
                      initialState: 'archived',
                    ),
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'history/trashed',
                    builder: (_, _) => const SubscriptionHistoryScreen(
                      initialState: 'trashed',
                    ),
                  ),
                  GoRoute(
                    path: ':id',
                    builder: (_, state) => SubscriptionWorkspace(
                      routeSelectedId: state.pathParameters['id']!,
                      isDetailRoute: true,
                    ),
                    routes: [
                      GoRoute(
                        parentNavigatorKey: rootNavigatorKey,
                        path: 'edit',
                        builder: (_, state) {
                          final sub = state.extra is Subscription
                              ? state.extra as Subscription
                              : null;
                          return SubscriptionEditLoader(
                            subscriptionId: state.pathParameters['id']!,
                            initialSubscription: sub,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (_, _) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/logs',
                builder: (_, _) => const LogsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (_, _) => const SettingsScreen(),
                routes: [
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'account',
                    builder: (_, _) => const AccountSecurityScreen(),
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'schedule',
                    builder: (_, _) => const ScheduleSettingsScreen(),
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'channels',
                    builder: (_, _) => const ChannelsListScreen(),
                    routes: [
                      GoRoute(
                        parentNavigatorKey: rootNavigatorKey,
                        path: ':id',
                        builder: (_, state) => ChannelDetailScreen(
                          channelId: state.pathParameters['id']!,
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'mcp',
                    builder: (_, _) => const McpApiSettingsScreen(),
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'backup',
                    builder: (_, _) => const BackupRestoreScreen(),
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'local-notify',
                    builder: (_, _) => const LocalNotifySettingsScreen(),
                  ),
                  GoRoute(
                    parentNavigatorKey: rootNavigatorKey,
                    path: 'navigation',
                    builder: (_, _) => const NavigationSettingsScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
});
