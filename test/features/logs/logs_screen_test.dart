import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/network/api_client.dart';
import 'package:substracker_app/core/storage/server_storage.dart';
import 'package:substracker_app/core/theme/app_theme.dart';
import 'package:substracker_app/core/theme/theme_controller.dart';
import 'package:substracker_app/data/models/log_entries.dart';
import 'package:substracker_app/data/models/server_profile.dart';
import 'package:substracker_app/data/repositories/logs_repository.dart';
import 'package:substracker_app/features/auth/auth_controller.dart';
import 'package:substracker_app/features/logs/logs_screen.dart';

class _NoopTokenStore implements TokenStore {
  @override
  Future<void> clearSession(String serverId) async {}
  @override
  Future<AuthSession?> readSession(String serverId) async => null;
  @override
  Future<void> saveSession(String serverId, AuthSession session) async {}
}

class _NoopAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString('{}', 200);
}

class _FakeLogsRepo extends LogsRepository {
  _FakeLogsRepo()
      : super(
          ApiClient(
            serverId: 'test',
            baseUrl: 'https://example.test',
            tokenStore: _NoopTokenStore(),
            httpClientAdapter: _NoopAdapter(),
          ),
        );

  final List<String?> capturedStatusFilters = [];

  @override
  Future<NotifyLogsPage> fetchNotifyLogs({
    String? subId,
    String? channel,
    String? status,
    int limit = 50,
    String? cursor,
  }) async {
    capturedStatusFilters.add(status);
    final all = [
      const NotifyLogEntry(
        key: 'k1',
        timestamp: '2026-12-26T10:00:00.000Z',
        subId: 's1',
        channel: 'bark',
        status: 'success',
        title: 'iCloud+ 到期提醒',
      ),
      const NotifyLogEntry(
        key: 'k2',
        timestamp: '2026-12-26T09:00:00.000Z',
        subId: 's2',
        channel: 'telegram',
        status: 'failed',
        title: 'Netflix 到期提醒',
        error: 'chat not found',
      ),
    ];
    final filtered =
        status == null ? all : all.where((e) => e.status == status).toList();
    return NotifyLogsPage(logs: filtered);
  }

  @override
  Future<List<SchedulerLogEntry>> fetchSchedulerLogs({int limit = 30}) async {
    return const [
      SchedulerLogEntry(
        key: 'sched_1',
        startedAt: '2026-12-26T10:00:00.000Z',
        finishedAt: '2026-12-26T10:00:01.000Z',
        timezone: 'Asia/Shanghai',
        currentHour: '18:00',
        inWindow: true,
        checkedCount: 12,
        matchedCount: 2,
        dedupedCount: 1,
        sentCount: 1,
        status: 'ok',
      ),
    ];
  }
}

void main() {
  setUpAll(ensureTimeZonesInitialized);

  testWidgets('LogsScreen displays notify logs, filters, detail sheet, and scheduler logs',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fakeRepo = _FakeLogsRepo();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          logsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: MaterialApp(
          theme: AppTheme.build(
            preset: AppThemePreset.vercelBlack,
            brightness: Brightness.dark,
          ),
          home: const LogsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('iCloud+ 到期提醒'), findsOneWidget);
    expect(find.text('chat not found'), findsOneWidget);

    await tester.tap(find.text('失败').first);
    await tester.pumpAndSettle();
    expect(fakeRepo.capturedStatusFilters.last, 'failed');
    expect(find.text('iCloud+ 到期提醒'), findsNothing);
    expect(find.text('Netflix 到期提醒'), findsOneWidget);

    // 打开详情 BottomSheet
    await tester.tap(find.text('Netflix 到期提醒'));
    await tester.pumpAndSettle();
    expect(find.text('错误'), findsOneWidget);
    Navigator.of(tester.element(find.text('错误'))).pop();
    await tester.pumpAndSettle();

    // 切换调度日志
    await tester.tap(find.text('调度日志'));
    await tester.pumpAndSettle();
    expect(find.textContaining('检查 12'), findsOneWidget);
  });
}
