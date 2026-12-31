import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/routing/session_bindings.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/icon_sync_store.dart';

class _FakeApiClient extends Fake implements ApiClient {}

class _TestAuth extends AuthController {
  _TestAuth(this._status);
  final AuthStatus _status;

  @override
  AuthState build() => AuthState(
        status: _status,
        activeProfile: _status == AuthStatus.authenticated
            ? const ServerProfile(
                id: 'srv-a',
                name: 'A',
                baseUrl: 'https://a.example.invalid',
                username: 'admin',
              )
            : null,
      );
}

class _TestBootstrap extends BootstrapController {
  _TestBootstrap({required this.supportsIcons});
  final bool supportsIcons;

  @override
  BootstrapViewState build() => BootstrapViewState(
        data: BootstrapData(
          version: '3.2.0',
          serverTime: '2026-12-31T04:00:00Z',
          timezone: 'Asia/Shanghai',
          config: const SafeConfig({}),
          categories: const ['工具'],
          capabilities: {'subscriptionIcons': supportsIcons},
          subscriptions: const [],
        ),
      );
}

class _RecordingSubRepo extends SubscriptionRepository {
  _RecordingSubRepo() : super(_FakeApiClient());
  final List<(String, String, int, SubscriptionIconPreference)> calls = [];

  @override
  Future<SubscriptionIconState> putIcon(
    String id, {
    required int expectedRevision,
    required String mutationId,
    required SubscriptionIconPreference icon,
  }) async {
    calls.add((id, mutationId, expectedRevision, icon));
    return SubscriptionIconState(revision: expectedRevision + 1, icon: icon);
  }
}

Future<void> _dispatchNetworkRegained() async {
  const codec = StandardMethodCodec();
  final message = codec.encodeMethodCall(const MethodCall('networkRegained'));
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
    kNetworkEventsChannel.name,
    message,
    (_) {},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('networkRegained auto-flushes queued icon mutations and bumps tick',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _RecordingSubRepo();
    final store = IconSyncStore(prefs);
    await store.queuePending(
      'srv-a',
      subId: 'sub-1',
      expectedRevision: 1,
      icon: const SubscriptionIconPreference.symbol('cloud', color: 'blue'),
      mutationId: 'mut-net-1',
    );

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        iconSyncStoreProvider.overrideWithValue(store),
        authControllerProvider.overrideWith(
          () => _TestAuth(AuthStatus.authenticated),
        ),
        bootstrapControllerProvider.overrideWith(
          () => _TestBootstrap(supportsIcons: true),
        ),
        subscriptionRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    final tickBefore = container.read(iconRevisionTickProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: SessionBindings(child: Scaffold(body: SizedBox.shrink())),
        ),
      ),
    );
    await tester.pump();

    expect(store.listPending('srv-a'), hasLength(1));
    await _dispatchNetworkRegained();
    await tester.pumpAndSettle();

    expect(repo.calls, hasLength(1));
    expect(repo.calls.first.$1, 'sub-1');
    expect(repo.calls.first.$2, 'mut-net-1');
    expect(repo.calls.first.$3, 1);
    expect(store.listPending('srv-a'), isEmpty);
    expect(store.getConfirmed('srv-a', 'sub-1')?.revision, 2);
    expect(container.read(iconRevisionTickProvider), tickBefore + 1);
  });

  testWidgets('networkRegained skips flush when unauthenticated or unsupported',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _RecordingSubRepo();
    final store = IconSyncStore(prefs);
    await store.queuePending(
      'srv-a',
      subId: 'sub-2',
      expectedRevision: 0,
      icon: const SubscriptionIconPreference.character('云', color: 'purple'),
      mutationId: 'mut-net-2',
    );

    // Case 1: unauthenticated
    final unauthContainer = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        iconSyncStoreProvider.overrideWithValue(store),
        authControllerProvider.overrideWith(
          () => _TestAuth(AuthStatus.unauthenticated),
        ),
        bootstrapControllerProvider.overrideWith(
          () => _TestBootstrap(supportsIcons: true),
        ),
        subscriptionRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(unauthContainer.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: unauthContainer,
        child: const MaterialApp(
          home: SessionBindings(child: Scaffold(body: SizedBox.shrink())),
        ),
      ),
    );
    await tester.pump();
    await _dispatchNetworkRegained();
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);
    expect(store.listPending('srv-a'), hasLength(1));

    // Case 2: authenticated but server does not support icons
    final unsupContainer = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        iconSyncStoreProvider.overrideWithValue(store),
        authControllerProvider.overrideWith(
          () => _TestAuth(AuthStatus.authenticated),
        ),
        bootstrapControllerProvider.overrideWith(
          () => _TestBootstrap(supportsIcons: false),
        ),
        subscriptionRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(unsupContainer.dispose);
    unsupContainer.read(activeSessionStampProvider.notifier).activate('srv-a');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: unsupContainer,
        child: const MaterialApp(
          home: SessionBindings(child: Scaffold(body: SizedBox.shrink())),
        ),
      ),
    );
    await tester.pump();
    await _dispatchNetworkRegained();
    await tester.pumpAndSettle();
    expect(repo.calls, isEmpty);
    expect(store.listPending('srv-a'), hasLength(1));
  });
}
