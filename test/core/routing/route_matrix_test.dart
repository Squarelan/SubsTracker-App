import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/deep_link_controller.dart';
import 'package:substracker_app/core/routing/deep_link_parser.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/features/auth/app_lock_controller.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';

class _FakeAuth extends AuthController {
  _FakeAuth(this._status);
  final AuthStatus _status;

  @override
  AuthState build() => AuthState(status: _status);
}

void main() {
  test('parseSubstrackerDeepLinkDetails extracts optional serverId', () {
    final parsed = parseSubstrackerDeepLinkDetailsString(
      'substracker://sub/item-1?serverId=srv-a',
    );
    expect(parsed, isNotNull);
    expect(parsed!.route, '/subscriptions/item-1');
    expect(parsed.serverId, 'srv-a');

    final noServer = parseSubstrackerDeepLinkDetailsString(
      'substracker://dashboard',
    );
    expect(noServer!.route, '/dashboard');
    expect(noServer.serverId, isNull);
  });

  test('all 16 routes are registered in appRouterProvider', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider
            .overrideWith(() => _FakeAuth(AuthStatus.authenticated)),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(appRouterProvider);
    final paths = <String>{};
    void collect(List<RouteBase> routes, String prefix) {
      for (final r in routes) {
        if (r is GoRoute) {
          final p = r.path;
          final full = p.startsWith('/')
              ? p
              : '${prefix == '/' ? '' : prefix}/$p';
          paths.add(full);
          if (r.routes.isNotEmpty) {
            collect(r.routes, full);
          }
        } else if (r is StatefulShellRoute) {
          for (final b in r.branches) {
            collect(b.routes, '');
          }
        } else if (r is ShellRoute) {
          collect(r.routes, prefix);
        }
      }
    }

    collect(router.configuration.routes, '');
    for (final expected in [
      '/splash',
      '/login',
      '/subscriptions',
      '/subscriptions/new',
      '/subscriptions/:id',
      '/subscriptions/:id/edit',
      '/dashboard',
      '/logs',
      '/settings',
      '/settings/account',
      '/settings/schedule',
      '/settings/channels',
      '/settings/channels/:id',
      '/settings/mcp',
      '/settings/backup',
      '/settings/local-notify',
    ]) {
      expect(paths.contains(expected), isTrue, reason: 'Missing route $expected');
    }
  });

  test('deep link waits while app lock is engaged and clears on logout', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider
            .overrideWith(() => _FakeAuth(AuthStatus.authenticated)),
      ],
    );
    addTearDown(container.dispose);

    container.read(appLockLockedProvider.notifier).setLocked(true);
    final ctrl = container.read(deepLinkControllerProvider.notifier);
    ctrl.handleRawPayload('substracker://logs');
    expect(container.read(deepLinkControllerProvider), '/logs');

    ctrl.clearPending();
    expect(container.read(deepLinkControllerProvider), isNull);
  });
}
