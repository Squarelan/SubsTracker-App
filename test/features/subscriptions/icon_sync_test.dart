import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/schedule_preview.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/domain/widget_snapshot.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/data/models/bootstrap_data.dart';
import 'package:substracker_app/data/models/safe_config.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/models/subscription.dart';
import 'package:substracker_app/data/repositories/config_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/settings/backup_preflight.dart';
import 'package:substracker_app/features/subscriptions/icon_sync_store.dart';
import 'package:substracker_app/features/widgets/widget_privacy.dart';

class _MemTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}

  @override
  Future<AuthSession?> readSession(String serverId) async => AuthSession(
        token: 'tok-test',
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

void main() {
  test('Subscription.toJson strips iconState and BootstrapData parses capability', () {
    final bootstrap = BootstrapData.fromJson({
      'version': '3.0.0',
      'serverTime': '2026-12-31T00:00:00Z',
      'timezone': 'Asia/Shanghai',
      'config': {},
      'categories': ['影音'],
      'capabilities': {'subscriptionIcons': true},
      'subscriptions': [
        {
          'id': 's1',
          'name': 'Netflix',
          'expiryDate': '2027-01-10T00:00:00Z',
          'iconState': {
            'revision': 2,
            'icon': {
              'v': 1,
              'mode': 'character',
              'value': '云',
              'color': 'purple',
            },
          },
        },
      ],
    });

    expect(bootstrap.supportsSubscriptionIcons, isTrue);
    final sub = bootstrap.subscriptions.single;
    expect(sub.iconState?.revision, 2);
    expect(sub.iconState?.icon.value, '云');
    expect(sub.toJson().containsKey('iconState'), isFalse);
  });

  test('putIcon throws IconConflictException carrying serverState on 409', () async {
    final client = ApiClient(
      serverId: 'srv-1',
      baseUrl: 'https://example.test',
      tokenStore: _MemTokenStore(),
      httpClientAdapter: _StubAdapter((opts) async {
        expect(opts.method, 'PUT');
        expect(opts.path, '/api/subscriptions/s1/icon');
        return ResponseBody.fromString(
          jsonEncode({
            'success': false,
            'code': 'revision_conflict',
            'message': '图标已被其他设备更新',
            'iconState': {
              'revision': 4,
              'icon': {
                'v': 1,
                'mode': 'symbol',
                'value': 'music',
                'color': 'green',
              },
            },
          }),
          409,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }),
    );

    final repo = SubscriptionRepository(client);
    await expectLater(
      repo.putIcon(
        's1',
        expectedRevision: 2,
        mutationId: 'mut-1',
        icon: const SubscriptionIconPreference.symbol('book', color: 'orange'),
      ),
      throwsA(
        isA<IconConflictException>()
            .having((e) => e.serverState?.revision, 'revision', 4)
            .having((e) => e.serverState?.icon.value, 'value', 'music'),
      ),
    );
  });

  test('IconSyncStore isolates servers and persists offline pending queue', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = IconSyncStore(prefs);

    await store.queuePending(
      'srv-a',
      subId: 's1',
      expectedRevision: 1,
      icon: const SubscriptionIconPreference.character('云', color: 'blue'),
      mutationId: 'mut-abc',
    );
    await store.saveLocalOnly(
      'srv-b',
      's1',
      const SubscriptionIconPreference.symbol('star', color: 'red'),
    );

    // Reload from SharedPreferences
    final reloaded = IconSyncStore(prefs);
    expect(reloaded.getPending('srv-a', 's1')?.mutationId, 'mut-abc');
    expect(reloaded.getPending('srv-b', 's1'), isNull);
    expect(reloaded.getLocalOnly('srv-b', 's1')?.color, 'red');

    await reloaded.clearForServer('srv-a');
    expect(reloaded.getPending('srv-a', 's1'), isNull);
    expect(reloaded.getLocalOnly('srv-b', 's1')?.color, 'red');
  });

  test('WidgetSnapshot masks custom character icons when privacy lock is enabled', () {
    final now = DateTime.utc(2026, 12, 31);
    final bootstrap = BootstrapData(
      version: '3.0.0',
      serverTime: now.toIso8601String(),
      timezone: 'UTC',
      config: const SafeConfig({}),
      categories: const [],
      subscriptions: [
        Subscription(
          id: 's1',
          name: 'Secret Service',
          expiryDate: now.add(const Duration(days: 3)).toIso8601String(),
          iconState: const SubscriptionIconState(
            revision: 1,
            icon: SubscriptionIconPreference.character('秘', color: 'red'),
          ),
        ),
      ],
    );

    final locked = WidgetSnapshot.fromAppData(
      bootstrap: bootstrap,
      now: now,
      privacyPolicy: const WidgetPrivacyPolicy(hideSensitiveDetails: true),
    );
    expect(locked.upcomingItems.single.iconMode, 'symbol');
    expect(locked.upcomingItems.single.iconValue, 'lock');
    expect(locked.upcomingItems.single.iconColor, 'gray');

    final unlocked = WidgetSnapshot.fromAppData(
      bootstrap: bootstrap,
      now: now,
      privacyPolicy: const WidgetPrivacyPolicy(hideSensitiveDetails: false),
    );
    expect(unlocked.upcomingItems.single.iconMode, 'character');
    expect(unlocked.upcomingItems.single.iconValue, '秘');
    expect(unlocked.upcomingItems.single.iconColor, 'red');
  });

  test('flushPending replays original mutationId/expectedRevision and keeps 409 conflicts', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = IconSyncStore(prefs);
    await store.queuePending(
      'srv-1',
      subId: 'ok-sub',
      expectedRevision: 1,
      icon: const SubscriptionIconPreference.symbol('cloud', color: 'blue'),
      mutationId: 'mut-ok',
    );
    await store.queuePending(
      'srv-1',
      subId: 'conflict-sub',
      expectedRevision: 2,
      icon: const SubscriptionIconPreference.character('云', color: 'purple'),
      mutationId: 'mut-409',
    );

    final seenBodies = <String, Map<String, dynamic>>{};
    final client = ApiClient(
      serverId: 'srv-1',
      baseUrl: 'https://example.test',
      tokenStore: _MemTokenStore(),
      httpClientAdapter: _StubAdapter((opts) async {
        final body = opts.data is String
            ? jsonDecode(opts.data as String) as Map<String, dynamic>
            : Map<String, dynamic>.from(opts.data as Map);
        seenBodies[opts.path] = body;
        if (opts.path.contains('ok-sub')) {
          return ResponseBody.fromString(
            jsonEncode({
              'success': true,
              'iconState': {
                'revision': 2,
                'icon': body['icon'],
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'success': false,
            'code': 'revision_conflict',
            'message': '图标已被其他设备更新',
            'iconState': {
              'revision': 5,
              'icon': {'v': 1, 'mode': 'symbol', 'value': 'music', 'color': 'green'},
            },
          }),
          409,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }),
    );

    final summary = await store.flushPending('srv-1', SubscriptionRepository(client));
    expect(summary.applied, 1);
    expect(summary.conflicts, 1);
    expect(summary.failed, 0);
    expect(seenBodies['/api/subscriptions/ok-sub/icon']?['mutationId'], 'mut-ok');
    expect(seenBodies['/api/subscriptions/ok-sub/icon']?['expectedRevision'], 1);
    expect(seenBodies['/api/subscriptions/conflict-sub/icon']?['mutationId'], 'mut-409');
    expect(seenBodies['/api/subscriptions/conflict-sub/icon']?['expectedRevision'], 2);

    expect(store.getPending('srv-1', 'ok-sub'), isNull);
    expect(store.getConfirmed('srv-1', 'ok-sub')?.revision, 2);
    // 409 moves from pending -> persisted conflicts so auto-flush never loops 409
    expect(store.getPending('srv-1', 'conflict-sub'), isNull);
    final conflict = store.getConflict('srv-1', 'conflict-sub');
    expect(conflict?.localMutationId, 'mut-409');
    expect(conflict?.serverState?.revision, 5);

    // Reload from disk verifies conflict persists across restarts
    final reloaded = IconSyncStore(prefs);
    expect(reloaded.getConflict('srv-1', 'conflict-sub')?.serverState?.revision, 5);
    await reloaded.resolveConflictAcceptServer('srv-1', 'conflict-sub');
    expect(reloaded.getConflict('srv-1', 'conflict-sub'), isNull);
    expect(reloaded.getConfirmed('srv-1', 'conflict-sub')?.revision, 5);
  });

  test('flushPending aborts cleanly when SessionStamp changes mid-flight', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = IconSyncStore(prefs);
    await store.queuePending(
      'srv-a',
      subId: 's1',
      expectedRevision: 0,
      icon: const SubscriptionIconPreference.symbol('cloud', color: 'blue'),
      mutationId: 'mut-switch',
    );
    var currentStamp = const SessionStamp(serverId: 'srv-a', epoch: 1);
    final client = ApiClient(
      serverId: 'srv-a',
      baseUrl: 'https://example.test',
      tokenStore: _MemTokenStore(),
      httpClientAdapter: _StubAdapter((opts) async {
        // Simulate server switch while request is in-flight
        currentStamp = const SessionStamp(serverId: 'srv-b', epoch: 2);
        return ResponseBody.fromString(
          jsonEncode({
            'success': true,
            'iconState': {'revision': 1, 'icon': {'v': 1, 'mode': 'symbol', 'value': 'cloud', 'color': 'blue'}},
          }),
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      }),
    );

    final summary = await store.flushPending(
      'srv-a',
      SubscriptionRepository(client),
      expectedStamp: const SessionStamp(serverId: 'srv-a', epoch: 1),
      readCurrentStamp: () => currentStamp,
    );
    expect(summary.skipped, isTrue);
    expect(store.getConfirmed('srv-a', 's1'), isNull);
    expect(store.getPending('srv-a', 's1')?.mutationId, 'mut-switch');
  });

  test('backup preflight enforces 5 MiB limit and parses subscriptionIconsV1 and icon restore stats', () {
    final oversized = Uint8List(maxBackupImportBytes + 1);
    final tooBig = preflightBackupBytes(
      bytes: oversized,
      fileName: 'big.json',
      serverId: 'srv-1',
      serverName: 'Demo',
    );
    expect(tooBig.ok, isFalse);

    final withIcons = Uint8List.fromList(utf8.encode(jsonEncode({
      'subscriptions': [
        {'id': 's1', 'name': 'Cloud', 'expiryDate': '2027-01-01'},
      ],
      'categories': ['云'],
      'subscriptionIconsV1': {
        's1': {'v': 1, 'mode': 'symbol', 'value': 'cloud', 'color': 'blue'},
      },
    })));
    final validIcons = preflightBackupBytes(
      bytes: withIcons,
      fileName: 'icons.json',
      serverId: 'srv-1',
      serverName: 'Demo',
    );
    expect(validIcons.ok, isTrue);
    expect(validIcons.iconCount, 1);

    final legacyBytes = Uint8List.fromList(utf8.encode(jsonEncode({
      'subscriptions': [],
      'categories': [],
    })));
    final legacyOk = preflightBackupBytes(
      bytes: legacyBytes,
      fileName: 'legacy.json',
      serverId: 'srv-1',
      serverName: 'Demo',
    );
    expect(legacyOk.ok, isTrue);
    expect(legacyOk.iconCount, 0);

    final res = RestoreResult.fromJson({
      'message': 'ok',
      'stats': {
        'subscriptions': 1,
        'icons': {'applied': 1, 'skipped': 2, 'conflicts': 3, 'failed': 4},
      },
    });
    expect(res.icons?.applied, 1);
    expect(res.icons?.skipped, 2);
    expect(res.icons?.conflicts, 3);
    expect(res.icons?.failed, 4);
  });
}
