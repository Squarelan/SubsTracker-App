import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/storage/snapshot_cache.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/auth_repository.dart';
import 'package:substracker_app/data/repositories/bootstrap_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/subscriptions/icon_sync_store.dart';

const String _workerUrl = String.fromEnvironment('LIVE_WORKER_URL');
const String _phase = String.fromEnvironment('LIVE_WORKER_PHASE', defaultValue: 'main');
const String _username = String.fromEnvironment('LIVE_WORKER_USER', defaultValue: 'admin');
const String _password = String.fromEnvironment('LIVE_WORKER_PASS', defaultValue: 'interop-pass-2026!');

class _MemTokenStore implements TokenStore {
  final Map<String, AuthSession> _sessions = {};

  @override
  Future<void> clearSession(String serverId) async => _sessions.remove(serverId);

  @override
  Future<AuthSession?> readSession(String serverId) async => _sessions[serverId];

  @override
  Future<void> saveSession(String serverId, AuthSession session) async =>
      _sessions[serverId] = session;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'real Flutter client interop against live Wrangler Worker',
    () async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final tokenStore = _MemTokenStore();
      final client = ApiClient(
        serverId: 'srv-interop',
        baseUrl: _workerUrl,
        tokenStore: tokenStore,
      );
      final authRepo = AuthRepository();
      final session = await authRepo.login(
        baseUrl: _workerUrl,
        username: _username,
        password: _password,
      );
      await tokenStore.saveSession('srv-interop', session);
      // ignore: avoid_print
      print('ANDROID_REAL_LOGIN=OK tokenLen=${session.token.length}');

      final bootRepo = BootstrapRepository(
        client: client,
        cache: SnapshotCache(prefs),
      );
      final subRepo = SubscriptionRepository(client);
      final iconStore = IconSyncStore(prefs);
      final stamp = SessionStamp(serverId: 'srv-interop', epoch: 1);

      if (_phase == 'rollback') {
        final history = await subRepo.listHistory(state: 'archived');
        // ignore: avoid_print
        print('ANDROID_ROLLBACK_HISTORY_READ=OK count=${history.items.length}');

        try {
          await subRepo.create({
            'name': 'Should Fail During Rollback',
            'subscriptionMode': 'once',
            'expiryDate': '2027-02-01',
            'expiryAction': 'keep',
            'amount': 10,
            'currency': 'CNY',
          });
          fail('expected 503 MODES_DISABLED during rollback');
        } on ApiException catch (e) {
          // ignore: avoid_print
          print('ANDROID_ROLLBACK_CREATE_BLOCKED=OK status=${e.statusCode} msg=${e.message}');
          expect(e.statusCode, 503);
        }
        return;
      }

      // Main interop phase: verify Web-created subscriptions & icon via real Dart models
      final boot = await bootRepo.fetch();
      expect(boot.supportsSubscriptionIcons, isTrue);
      // ignore: avoid_print
      print('ANDROID_REAL_BOOTSTRAP=OK subs=${boot.subscriptions.length} icons=${boot.supportsSubscriptionIcons}');

      final onceSub = boot.subscriptions.firstWhere((s) => s.name == 'Interop Once');
      final lifeSub = boot.subscriptions.firstWhere((s) => s.name == 'Interop Lifetime');
      final cycleSub = boot.subscriptions.firstWhere((s) => s.name == 'Interop Cycle');

      expect(onceSub.subscriptionMode, 'once');
      expect(onceSub.canRenew, isFalse);
      expect(onceSub.isRecurring, isFalse);
      expect(onceSub.amount, 12.0);
      expect(onceSub.expiryAction, 'delete');
      expect(onceSub.iconState?.revision, 1);
      expect(onceSub.iconState?.icon.mode, 'symbol');
      expect(onceSub.iconState?.icon.value, 'cloud');
      expect(onceSub.iconState?.icon.color, 'blue');

      expect(lifeSub.subscriptionMode, 'lifetime');
      expect(lifeSub.canRenew, isFalse);
      expect(lifeSub.isLifetime, isTrue);
      expect(lifeSub.amount, 299.0);

      expect(cycleSub.subscriptionMode, 'cycle');
      expect(cycleSub.canRenew, isTrue);
      expect(cycleSub.amount, 10.0);

      // Verify single-item GET projection matches bootstrap
      final onceDetail = await subRepo.getById(onceSub.id);
      expect(onceDetail.canRenew, isFalse);
      expect(onceDetail.isRecurring, isFalse);
      // ignore: avoid_print
      print('ANDROID_READ_WEB_DATA=OK once=${onceSub.id} life=${lifeSub.id} cycle=${cycleSub.id}');

      // Mutate once expiryAction delete -> archive via real SubscriptionRepository
      final updatedOnce = await subRepo.update(onceSub.id, {
        'name': 'Interop Once',
        'subscriptionMode': 'once',
        'expiryDate': onceSub.expiryDate,
        'expiryAction': 'archive',
        'expectedRevision': onceSub.revision,
        'amount': 12,
        'currency': 'CNY',
      });
      expect(updatedOnce.expiryAction, 'archive');
      // ignore: avoid_print
      print('ANDROID_UPDATE_ONCE=OK expiryAction=${updatedOnce.expiryAction} rev=${updatedOnce.revision}');

      // Queue offline icon mutation and flush via real IconSyncStore
      await iconStore.queuePending(
        'srv-interop',
        subId: onceSub.id,
        expectedRevision: 1,
        icon: const SubscriptionIconPreference.character('云', color: 'purple'),
        mutationId: 'mut-android-live-2',
      );
      final summary = await iconStore.flushPending(
        'srv-interop',
        subRepo,
        expectedStamp: stamp,
        readCurrentStamp: () => stamp,
      );
      expect(summary.applied, 1);
      expect(summary.conflicts, 0);
      expect(summary.failed, 0);
      expect(iconStore.getConfirmed('srv-interop', onceSub.id)?.revision, 2);
      // ignore: avoid_print
      print('ANDROID_ICON_FLUSH=OK rev=2 char=云 color=purple mut=mut-android-live-2');

      // Idempotent replay with identical mutationId
      final replay = await subRepo.putIcon(
        onceSub.id,
        expectedRevision: 1,
        mutationId: 'mut-android-live-2',
        icon: const SubscriptionIconPreference.character('云', color: 'purple'),
      );
      expect(replay.revision, 2);
      // ignore: avoid_print
      print('ANDROID_ICON_IDEMPOTENT_REPLAY=OK rev=${replay.revision}');

      // Stale revision must produce 409 conflict
      try {
        await subRepo.putIcon(
          onceSub.id,
          expectedRevision: 1,
          mutationId: 'mut-android-stale-conflict',
          icon: const SubscriptionIconPreference.symbol('music', color: 'green'),
        );
        fail('expected IconConflictException on stale revision');
      } on IconConflictException catch (e) {
        expect(e.serverState?.revision, 2);
        // ignore: avoid_print
        print('ANDROID_ICON_CONFLICT_409=OK code=${e.code} serverRev=${e.serverState?.revision}');
      }

      // Trigger real archive history read (expect empty or pre-seeded)
      final archived = await subRepo.listHistory(state: 'archived');
      // ignore: avoid_print
      print('ANDROID_HISTORY_READ=OK archivedCount=${archived.items.length}');
    },
    skip: _workerUrl.isEmpty ? 'Opt-in live Wrangler Worker interop test' : false,
  );
}
