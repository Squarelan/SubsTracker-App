import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/data/models/log_entries.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/logs_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/auth/session_scope.dart';
import 'package:substracker_app/features/logs/log_redactor.dart';
import 'package:substracker_app/features/logs/logs_controller.dart';

class _EmptyTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _FakeLogsRepo extends LogsRepository {
  _FakeLogsRepo(this.onNotify)
      : super(
          ApiClient(
            serverId: 's',
            baseUrl: 'https://example.invalid',
            tokenStore: _EmptyTokenStore(),
          ),
        );

  final Future<NotifyLogsPage> Function(String? cursor) onNotify;

  @override
  Future<NotifyLogsPage> fetchNotifyLogs({
    String? subId,
    String? channel,
    String? status,
    int limit = 50,
    String? cursor,
  }) =>
      onNotify(cursor);

  @override
  Future<List<SchedulerLogEntry>> fetchSchedulerLogs({int limit = 30}) async =>
      const [];
}

void main() {
  test('redactSensitiveValue scrubs nested auth, query tokens, and headers', () {
    final nested = {
      'title': 'Push failed',
      'Authorization': 'Bearer super_secret_jwt',
      'meta': {
        'url': 'https://example.invalid/hook?token=abc123&mode=test',
        'headers': {'X-Custom': 'secret-value'},
        'note': 'Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig',
      },
    };
    final safe = redactSensitiveValue(nested) as Map<String, dynamic>;
    expect(safe['Authorization'], '[REDACTED]');
    final meta = safe['meta'] as Map<String, dynamic>;
    expect(meta['headers'], '[REDACTED]');
    expect(meta['url'], 'https://example.invalid/hook?token=[REDACTED]&mode=test');
    expect(meta['note'], 'Bearer [REDACTED]');

    final rows = buildSafeNotifySummary(
      entry: const NotifyLogEntry(
        key: 'k1',
        timestamp: '2026-12-27T00:00:00Z',
        subId: 's1',
        channel: 'webhook',
        status: 'failed',
        error: 'POST https://hook.invalid?apikey=SECRET_KEY failed with Bearer TOKEN_XYZ',
        raw: {'Authorization': 'Bearer SHOULD_NOT_APPEAR'},
      ),
      formattedTime: '12-27 08:00:00',
      channelLabel: 'Webhook',
      subscriptionName: 'Test Sub',
    );
    final copied = formatSafeSummaryText('Test', rows);
    expect(copied, isNot(contains('SECRET_KEY')));
    expect(copied, isNot(contains('TOKEN_XYZ')));
    expect(copied, isNot(contains('SHOULD_NOT_APPEAR')));
    expect(copied, contains('[REDACTED]'));
  });

  test('server switch clears buffers and ignores late page-2 response from A',
      () async {
    final page2A = Completer<NotifyLogsPage>();
    var active = 'A';

    final container = ProviderContainer(
      overrides: [
        logsRepositoryProvider.overrideWithValue(
          _FakeLogsRepo((cursor) async {
            if (active == 'A' && cursor == 'c1') return page2A.future;
            return NotifyLogsPage(
              logs: [
                NotifyLogEntry(
                  key: '$active-1',
                  timestamp: '2026-12-27T00:00:00Z',
                  subId: 's1',
                  channel: 'telegram',
                  status: 'success',
                  title: 'Log $active',
                ),
              ],
              cursor: active == 'A' ? 'c1' : null,
              hasMore: active == 'A',
            );
          }),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(activeSessionStampProvider.notifier).activate('A');
    final sub = container.listen(logsControllerProvider, (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(logsControllerProvider).notifyLogs.single.key, 'A-1');

    final loadMoreFut =
        container.read(logsControllerProvider.notifier).loadNotifyLogs(reset: false);

    active = 'B';
    container.read(activeSessionStampProvider.notifier).activate('B');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(logsControllerProvider).notifyLogs.single.key, 'B-1');

    page2A.complete(
      const NotifyLogsPage(
        logs: [
          NotifyLogEntry(
            key: 'A-2',
            timestamp: '2026-12-27T00:00:00Z',
            subId: 's1',
            channel: 'telegram',
            status: 'success',
            title: 'Stale A-2',
          ),
        ],
      ),
    );
    await loadMoreFut;
    expect(container.read(logsControllerProvider).notifyLogs.single.key, 'B-1');
  });
}
