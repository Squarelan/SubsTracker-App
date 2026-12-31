import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/network/request_ticket.dart';
import 'package:substracker_app/core/storage/snapshot_cache.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/dashboard_stats.dart';
import 'package:substracker_app/data/repositories/dashboard_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';

class _FakeApiClient extends Fake implements ApiClient {
  @override
  String get serverId => 'srv-a';
}

class _DelayedDashboardRepo extends DashboardRepository {
  _DelayedDashboardRepo(SnapshotCache cache)
      : super(client: _FakeApiClient(), cache: cache);

  final List<Completer<DashboardStats>> gates = [];
  int savedCount = 0;
  double? lastSavedMonthly;

  @override
  Future<DashboardStats> fetch({CancelToken? cancelToken}) {
    final c = Completer<DashboardStats>();
    gates.add(c);
    return c.future;
  }

  @override
  Future<void> saveCached(DashboardStats stats) async {
    savedCount++;
    lastSavedMonthly = stats.monthlyExpense.amount;
    await super.saveCached(stats);
  }
}

class _AuthedAuth extends AuthController {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

void main() {
  test('SessionRequestTicketAllocator isolates resources and invalidates stale reads', () {
    final alloc = SessionRequestTicketAllocator();
    const sA = SessionStamp(serverId: 'srv-a', epoch: 1);
    const sB = SessionStamp(serverId: 'srv-b', epoch: 1);

    final t1 = alloc.issue(sA, 'bootstrap');
    final t2 = alloc.issue(sA, 'bootstrap');
    final tOther = alloc.issue(sB, 'bootstrap');

    expect(alloc.isCurrent(sA, 'bootstrap', t1), isFalse);
    expect(alloc.isCurrent(sA, 'bootstrap', t2), isTrue);
    expect(alloc.isCurrent(sB, 'bootstrap', tOther), isTrue);

    alloc.invalidateResource(sA, 'bootstrap');
    expect(alloc.isCurrent(sA, 'bootstrap', t2), isFalse);
    expect(alloc.isCurrent(sB, 'bootstrap', tOther), isTrue);
  });

  test('DashboardController drops out-of-order stale response before cache write', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final cache = SnapshotCache(prefs);
    final repo = _DelayedDashboardRepo(cache);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(_AuthedAuth.new),
        dashboardRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    container.read(activeSessionStampProvider.notifier).activate('srv-a');

    // Trigger initial build refresh (gate 0)
    container.read(dashboardControllerProvider);
    await Future<void>.delayed(Duration.zero);
    expect(repo.gates, hasLength(1));

    // Trigger newer refresh (gate 1)
    final r2 = container.read(dashboardControllerProvider.notifier).refresh();
    expect(repo.gates, hasLength(2));

    // Newer response arrives FIRST with monthly=200
    repo.gates[1].complete(
      DashboardStats.fromJson({
        'monthlyExpense': {'amount': 200},
        'timezone': 'Asia/Shanghai',
      }),
    );
    await r2;
    expect(container.read(dashboardControllerProvider).stats?.monthlyExpense.amount, 200);
    expect(repo.savedCount, 1);

    // Older response arrives LATE with monthly=100 -> MUST NOT overwrite cache or UI
    repo.gates[0].complete(
      DashboardStats.fromJson({
        'monthlyExpense': {'amount': 100},
        'timezone': 'Asia/Shanghai',
      }),
    );
    await Future<void>.delayed(Duration.zero);
    expect(container.read(dashboardControllerProvider).stats?.monthlyExpense.amount, 200);
    expect(repo.savedCount, 1);
    expect(repo.lastSavedMonthly, 200);
  });
}
