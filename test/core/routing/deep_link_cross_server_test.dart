import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:substracker_app/core/routing/app_router.dart';
import 'package:substracker_app/core/routing/deep_link_controller.dart';
import 'package:substracker_app/core/routing/deep_link_parser.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/features/auth/app_lock_controller.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';

class _ControllableAuth extends AuthController {
  _ControllableAuth(this.initial);
  final AuthState initial;

  @override
  AuthState build() => initial;

  void emit(AuthState next) => state = next;
}

class _UnlockedLock extends AppLockLockedController {
  @override
  bool build() => false;
}

void main() {
  testWidgets('confirmed cross-server switch waits for target auth and consumes once',
      (tester) async {
    final routes = <String>[];
    final router = GoRouter(
      initialLocation: '/subscriptions',
      routes: [
        GoRoute(
          path: '/subscriptions',
          builder: (_, _) => const Scaffold(body: Text('LIST')),
        ),
        GoRoute(
          path: '/subscriptions/:id',
          builder: (_, state) {
            routes.add(state.uri.toString());
            return Scaffold(body: Text('DETAIL_${state.pathParameters['id']}'));
          },
        ),
      ],
    );

    final auth = _ControllableAuth(
      const AuthState(
        status: AuthStatus.unauthenticated,
        activeProfile: ServerProfile(
          id: 'srv-b',
          name: 'B',
          baseUrl: 'https://b.example',
          username: 'u',
        ),
      ),
    );

    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => auth),
        appLockLockedProvider.overrideWith(_UnlockedLock.new),
        appRouterProvider.overrideWithValue(router),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final ctrl = container.read(deepLinkControllerProvider.notifier);
    ctrl.stageConfirmedSwitch(
      const ParsedDeepLink(route: '/subscriptions/shared-1', serverId: 'srv-b'),
      'srv-b',
    );
    // Switching clears transient pending but preserves confirmed target
    ctrl.clearPending(preserveConfirmedSwitch: true);
    expect(ctrl.debugConfirmedSwitchTarget, isNotNull);
    expect(routes, isEmpty);

    // Authenticating to WRONG server discards target without misrouting
    auth.emit(
      const AuthState(
        status: AuthStatus.authenticated,
        activeProfile: ServerProfile(
          id: 'srv-c',
          name: 'C',
          baseUrl: 'https://c.example',
          username: 'u',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(routes, isEmpty);
    expect(ctrl.debugConfirmedSwitchTarget, isNull);

    // Stage again, authenticate to matching srv-b -> consumes STRICTLY ONCE
    auth.emit(const AuthState(status: AuthStatus.unauthenticated));
    await tester.pump();
    ctrl.stageConfirmedSwitch(
      const ParsedDeepLink(route: '/subscriptions/shared-1', serverId: 'srv-b'),
      'srv-b',
    );
    auth.emit(
      const AuthState(
        status: AuthStatus.authenticated,
        activeProfile: ServerProfile(
          id: 'srv-b',
          name: 'B',
          baseUrl: 'https://b.example',
          username: 'u',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(routes, ['/subscriptions/shared-1']);
    expect(ctrl.debugConfirmedSwitchTarget, isNull);
  });
}
