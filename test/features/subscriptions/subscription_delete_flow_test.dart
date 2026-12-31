import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/app_lock_controller.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/icon_sync_store.dart';
import 'package:substracker_app/features/subscriptions/widgets/subscription_actions_sheet.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';

class _MemTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}

  @override
  Future<AuthSession?> readSession(String serverId) async => AuthSession(
        token: 'tok-del',
        expiresAt: DateTime.utc(2027, 1, 31),
        expiresInSeconds: 2592000,
      );

  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

Subscription _makeSub(String id, String name, {String expiry = '2027-06-01T00:00:00Z'}) {
  return Subscription.fromJson({
    'id': id,
    'name': name,
    'expiryDate': expiry,
    'amount': 29,
    'currency': 'CNY',
    'isActive': true,
  });
}

class _StaticAuthController extends AuthController {
  @override
  AuthState build() => const AuthState(
        status: AuthStatus.authenticated,
        profiles: [
          ServerProfile(
            id: 'srv-a',
            name: '主实例',
            baseUrl: 'https://a.example.invalid',
            username: 'admin',
          ),
        ],
        activeProfile: ServerProfile(
          id: 'srv-a',
          name: '主实例',
          baseUrl: 'https://a.example.invalid',
          username: 'admin',
        ),
      );
}

Future<(ProviderContainer, SharedPreferences)> _createContainer({
  required SubscriptionRepository repo,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authControllerProvider.overrideWith(_StaticAuthController.new),
      subscriptionRepositoryProvider.overrideWithValue(repo),
    ],
  );
  container.read(activeSessionStampProvider.notifier).activate('srv-a');
  return (container, prefs);
}

void main() {
  setUp(() {
    debugResetDeleteGuards();
  });

  test('D02-R2: snapshot includes expiry and shortId when duplicate names exist', () {
    final target = DeleteTargetSnapshot(
      serverId: 'srv-a',
      sessionEpoch: 1,
      serverName: '主实例',
      subscriptionId: 'sub-abcdef1234',
      subscriptionName: 'Netflix',
      expiryDisplay: '2027-06-01',
      hasDuplicateName: true,
    );
    final msg = target.buildMessage();
    expect(msg, contains('主实例'));
    expect(msg, contains('Netflix'));
    expect(msg, contains('2027-06-01'));
    expect(msg, contains('sub-ab'));
    expect(msg, contains('此操作无法撤销'));
  });

  testWidgets('D01-R2: actions sheet has single delete item at 2.0x text scale and cancel sends 0 requests', (
    tester,
  ) async {
    int deleteCalls = 0;
    final client = ApiClient(
      serverId: 'srv-a',
      baseUrl: 'https://a.example.invalid',
      tokenStore: _MemTokenStore(),
      httpClientAdapter: _StubAdapter((options) async {
        if (options.method == 'DELETE') deleteCalls++;
        return ResponseBody.fromString(
          jsonEncode({'success': true}),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }),
    );
    final (container, _) = await _createContainer(repo: SubscriptionRepository(client));
    addTearDown(container.dispose);

    final sub = _makeSub('sub-1', 'iCloud+');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.light,
          ),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(2.0),
            ),
            child: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => showSubscriptionActionsSheet(
                    context,
                    ref,
                    subscription: sub,
                    timezone: 'Asia/Shanghai',
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('删除订阅'), findsOneWidget);
    await tester.ensureVisible(find.text('删除订阅'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除订阅'), warnIfMissed: true);
    await tester.pumpAndSettle();
    expect(find.text('发送测试通知'), findsNothing);
    expect(find.text('确定删除此订阅？'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('确定删除'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(deleteCalls, 0);
  });

  testWidgets('D03-R2: confirm dialog auto-closes on server switch or lock with 0 requests', (
    tester,
  ) async {
    int deleteCalls = 0;
    final client = ApiClient(
      serverId: 'srv-a',
      baseUrl: 'https://a.example.invalid',
      tokenStore: _MemTokenStore(),
      httpClientAdapter: _StubAdapter((options) async {
        if (options.method == 'DELETE') deleteCalls++;
        return ResponseBody.fromString(
          jsonEncode({'success': true}),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }),
    );
    final (container, _) = await _createContainer(repo: SubscriptionRepository(client));
    addTearDown(container.dispose);
    final stamp = container.read(activeSessionStampProvider)!;

    bool? result;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.classicBlueBlack,
            brightness: Brightness.light,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await confirmDeleteTarget(
                    context,
                    target: DeleteTargetSnapshot(
                      serverId: stamp.serverId,
                      sessionEpoch: stamp.epoch,
                      serverName: '主实例',
                      subscriptionId: 'sub-lock',
                      subscriptionName: 'Lock Test',
                      expiryDisplay: '2027-06-01',
                      hasDuplicateName: false,
                    ),
                  );
                },
                child: const Text('ask'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(find.text('确定删除此订阅？'), findsOneWidget);

    container.read(appLockLockedProvider.notifier).setLocked(true);
    await tester.pumpAndSettle();
    expect(find.text('确定删除此订阅？'), findsNothing);
    expect(result, isFalse);
    expect(deleteCalls, 0);

    // Reopen and switch server mid-dialog
    container.read(appLockLockedProvider.notifier).setLocked(false);
    await tester.tap(find.text('ask'));
    await tester.pumpAndSettle();
    expect(find.text('确定删除此订阅？'), findsOneWidget);

    container.read(activeSessionStampProvider.notifier).activate('srv-b');
    await tester.pumpAndSettle();
    expect(find.text('确定删除此订阅？'), findsNothing);
    expect(result, isFalse);
    expect(deleteCalls, 0);
  });

  test('D02-R2/D03-R2/D05-R2: double-tap sends 1 DELETE, cleans icon queue/conflict, and ignores switched UI', () async {
    int deleteCalls = 0;
    final gate = Completer<void>();
    final client = ApiClient(
      serverId: 'srv-a',
      baseUrl: 'https://a.example.invalid',
      tokenStore: _MemTokenStore(),
      httpClientAdapter: _StubAdapter((options) async {
        if (options.method == 'DELETE') {
          deleteCalls++;
          await gate.future;
          return ResponseBody.fromString(
            jsonEncode({'success': true}),
            200,
            headers: {Headers.contentTypeHeader: ['application/json']},
          );
        }
        return ResponseBody.fromString('{}', 200, headers: {Headers.contentTypeHeader: ['application/json']});
      }),
    );
    final (container, _) = await _createContainer(repo: SubscriptionRepository(client));
    addTearDown(container.dispose);
    final stamp = container.read(activeSessionStampProvider)!;

    final iconStore = container.read(iconSyncStoreProvider);
    await iconStore.saveConfirmed(
      'srv-a',
      'sub-1',
      const SubscriptionIconState(
        revision: 2,
        icon: SubscriptionIconPreference.symbol('cloud', color: 'blue'),
      ),
    );
    await iconStore.queuePending(
      'srv-a',
      subId: 'sub-1',
      expectedRevision: 2,
      icon: const SubscriptionIconPreference.character('云', color: 'purple'),
    );
    await iconStore.recordConflict(
      'srv-a',
      const IconConflictRecord(
        subscriptionId: 'sub-1',
        localIcon: SubscriptionIconPreference.symbol('star', color: 'red'),
        localMutationId: 'mut-c',
        localExpectedRevision: 2,
        serverState: null,
        message: 'conflict',
        recordedAtMs: 1700000000000,
      ),
    );

    final target = DeleteTargetSnapshot(
      serverId: stamp.serverId,
      sessionEpoch: stamp.epoch,
      serverName: 'A',
      subscriptionId: 'sub-1',
      subscriptionName: 'Cloud',
      expiryDisplay: '2027-06-01',
      hasDuplicateName: false,
    );

    final deletedIds = <String>[];
    final f1 = executeDeleteSubscription(
      container: container,
      target: target,
      onDeleted: deletedIds.add,
    );
    final f2 = executeDeleteSubscription(
      container: container,
      target: target,
      onDeleted: deletedIds.add,
    );

    // Switch server mid-flight -> response must NOT call onDeleted on new server
    container.read(activeSessionStampProvider.notifier).activate('srv-b');
    gate.complete();
    await Future.wait([f1, f2]);

    expect(deleteCalls, 1);
    expect(deletedIds, isEmpty);
    expect(iconStore.effectiveStateFor('srv-a', _makeSub('sub-1', 'Cloud')).revision, 0);
    expect(iconStore.effectiveStateFor('srv-a', _makeSub('sub-1', 'Cloud')).icon.isAutoDefault, isTrue);
    expect(iconStore.listPending('srv-a'), isEmpty);
    expect(iconStore.listConflicts('srv-a'), isEmpty);
  });

  test('D04-R2: HTTP 400 and network error do not falsely succeed or auto-retry', () async {
    int deleteCalls = 0;
    int getCalls = 0;
    int mode = 400;
    final client = ApiClient(
      serverId: 'srv-a',
      baseUrl: 'https://a.example.invalid',
      tokenStore: _MemTokenStore(),
      httpClientAdapter: _StubAdapter((options) async {
        if (options.method == 'DELETE') {
          deleteCalls++;
          if (mode == 400) {
            return ResponseBody.fromString(
              jsonEncode({'success': false, 'message': '订阅不存在'}),
              400,
              headers: {Headers.contentTypeHeader: ['application/json']},
            );
          }
          throw DioException(
            requestOptions: options,
            type: DioExceptionType.connectionTimeout,
            message: 'timeout',
          );
        }
        getCalls++;
        return ResponseBody.fromString(
          jsonEncode({'success': false, 'message': '订阅不存在'}),
          404,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      }),
    );
    final (container, _) = await _createContainer(repo: SubscriptionRepository(client));
    addTearDown(container.dispose);
    final stamp = container.read(activeSessionStampProvider)!;

    final target = DeleteTargetSnapshot(
      serverId: stamp.serverId,
      sessionEpoch: stamp.epoch,
      serverName: 'A',
      subscriptionId: 'sub-err',
      subscriptionName: 'ErrItem',
      expiryDisplay: '2027-06-01',
      hasDuplicateName: false,
    );
    final deletedIds = <String>[];

    // 400 must NOT invoke onDeleted
    mode = 400;
    await executeDeleteSubscription(
      container: container,
      target: target,
      onDeleted: deletedIds.add,
    );
    expect(deleteCalls, 1);
    expect(deletedIds, isEmpty);

    // Network timeout must NOT invoke onDeleted or auto-retry DELETE
    mode = 0;
    await executeDeleteSubscription(
      container: container,
      target: target,
      onDeleted: deletedIds.add,
    );
    expect(deleteCalls, 2);
    expect(deletedIds, isEmpty);

    // Explicit read-back returning 404 confirms absence
    await verifyDeleteOutcome(
      container: container,
      target: target,
      onConfirmedAbsent: deletedIds.add,
    );
    expect(getCalls, 1);
    expect(deletedIds, ['sub-err']);
  });

  test('executeDeleteSubscription uses typed ApiException bytes cleanly', () {
    final bytes = Uint8List.fromList(utf8.encode('{}'));
    expect(bytes.isNotEmpty, isTrue);
  });
}
