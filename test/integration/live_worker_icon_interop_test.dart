import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/auth_repository.dart';
import 'package:substracker_app/data/repositories/subscription_repository.dart';
import 'package:substracker_app/features/subscriptions/icon_sync_store.dart';

class _MemStore implements TokenStore {
  AuthSession? _session;
  @override
  Future<void> clearSession(String serverId) async => _session = null;
  @override
  Future<AuthSession?> readSession(String serverId) async => _session;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async =>
      _session = session;
}

void main() {
  const baseUrl = String.fromEnvironment('LIVE_WORKER_URL', defaultValue: '');

  test(
    'Android client round-trips live isolated Worker icon API when LIVE_WORKER_URL is set',
    () async {
      final tokenStore = _MemStore();
      final session = await AuthRepository().login(
        baseUrl: baseUrl,
        username: 'admin',
        password: 'password',
      );
      await tokenStore.saveSession('live', session);
      final client = ApiClient(
        serverId: 'live',
        baseUrl: baseUrl,
        tokenStore: tokenStore,
      );
      final repo = SubscriptionRepository(client);
      final created = await repo.create({
        'name': 'Flutter Live Interop',
        'expiryDate': '2027-07-01',
        'amount': 15,
        'currency': 'CNY',
      });
      final saved = await repo.putIcon(
        created.id,
        expectedRevision: 0,
        mutationId: IconSyncStore.newMutationId(),
        icon: const SubscriptionIconPreference.character('云', color: 'blue'),
      );
      expect(saved.revision, 1);
      final fetched = await repo.getIcon(created.id);
      expect(fetched.icon.value, '云');
      SharedPreferences.setMockInitialValues({});
      await repo.delete(created.id);
    },
    skip: baseUrl.isEmpty ? 'Set --dart-define=LIVE_WORKER_URL to run live Worker test' : false,
  );
}
