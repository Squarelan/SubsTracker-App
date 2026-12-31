import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/log_entries.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';

class LogsState {
  const LogsState({
    this.notifyLogs = const [],
    this.cursor,
    this.hasMore = false,
    this.truncated = false,
    this.loadingNotify = false,
    this.loadingMore = false,
    this.notifyError,
    this.loadMoreError,
    this.statusFilter,
    this.channelFilter,
    this.subIdFilter,
    this.schedLogs = const [],
    this.loadingSched = false,
    this.schedError,
    this.selectedNotifyKey,
    this.selectedSchedKey,
  });

  final List<NotifyLogEntry> notifyLogs;
  final String? cursor;
  final bool hasMore;
  final bool truncated;
  final bool loadingNotify;
  final bool loadingMore;
  final String? notifyError;
  final String? loadMoreError;
  final String? statusFilter;
  final String? channelFilter;
  final String? subIdFilter;

  final List<SchedulerLogEntry> schedLogs;
  final bool loadingSched;
  final String? schedError;

  final String? selectedNotifyKey;
  final String? selectedSchedKey;

  bool get hasActiveFilters =>
      statusFilter != null || channelFilter != null || subIdFilter != null;

  LogsState copyWith({
    List<NotifyLogEntry>? notifyLogs,
    String? cursor,
    bool clearCursor = false,
    bool? hasMore,
    bool? truncated,
    bool? loadingNotify,
    bool? loadingMore,
    String? notifyError,
    bool clearNotifyError = false,
    String? loadMoreError,
    bool clearLoadMoreError = false,
    String? statusFilter,
    bool clearStatus = false,
    String? channelFilter,
    bool clearChannel = false,
    String? subIdFilter,
    bool clearSubId = false,
    List<SchedulerLogEntry>? schedLogs,
    bool? loadingSched,
    String? schedError,
    bool clearSchedError = false,
    String? selectedNotifyKey,
    bool clearSelectedNotify = false,
    String? selectedSchedKey,
    bool clearSelectedSched = false,
  }) {
    return LogsState(
      notifyLogs: notifyLogs ?? this.notifyLogs,
      cursor: clearCursor ? null : (cursor ?? this.cursor),
      hasMore: hasMore ?? this.hasMore,
      truncated: truncated ?? this.truncated,
      loadingNotify: loadingNotify ?? this.loadingNotify,
      loadingMore: loadingMore ?? this.loadingMore,
      notifyError: clearNotifyError ? null : (notifyError ?? this.notifyError),
      loadMoreError:
          clearLoadMoreError ? null : (loadMoreError ?? this.loadMoreError),
      statusFilter: clearStatus ? null : (statusFilter ?? this.statusFilter),
      channelFilter: clearChannel ? null : (channelFilter ?? this.channelFilter),
      subIdFilter: clearSubId ? null : (subIdFilter ?? this.subIdFilter),
      schedLogs: schedLogs ?? this.schedLogs,
      loadingSched: loadingSched ?? this.loadingSched,
      schedError: clearSchedError ? null : (schedError ?? this.schedError),
      selectedNotifyKey: clearSelectedNotify
          ? null
          : (selectedNotifyKey ?? this.selectedNotifyKey),
      selectedSchedKey: clearSelectedSched
          ? null
          : (selectedSchedKey ?? this.selectedSchedKey),
    );
  }
}

/// 按 `activeSessionStampProvider` 隔离的日志控制器：切服清空全部缓冲、游标与选中项，
/// 任何旧分页回调与旧错误均不会污染新服务器视图。
class LogsController extends Notifier<LogsState> {
  int _notifySeq = 0;
  int _schedSeq = 0;

  @override
  LogsState build() {
    final repo = ref.watch(logsRepositoryProvider);
    ref.watch(activeSessionStampProvider);
    _notifySeq++;
    _schedSeq++;
    if (repo == null) {
      return const LogsState();
    }
    Future.microtask(() {
      if (!ref.mounted) return;
      loadNotifyLogs(reset: true);
      loadSchedulerLogs();
    });
    return const LogsState(loadingNotify: true, loadingSched: true);
  }

  void setStatusFilter(String? status) {
    state = state.copyWith(
      statusFilter: status,
      clearStatus: status == null,
      clearCursor: true,
      clearSelectedNotify: true,
      clearLoadMoreError: true,
    );
    loadNotifyLogs(reset: true);
  }

  void setChannelFilter(String? channel) {
    state = state.copyWith(
      channelFilter: channel,
      clearChannel: channel == null,
      clearCursor: true,
      clearSelectedNotify: true,
      clearLoadMoreError: true,
    );
    loadNotifyLogs(reset: true);
  }

  void setSubIdFilter(String? subId) {
    state = state.copyWith(
      subIdFilter: subId,
      clearSubId: subId == null,
      clearCursor: true,
      clearSelectedNotify: true,
      clearLoadMoreError: true,
    );
    loadNotifyLogs(reset: true);
  }

  void clearFilters() {
    state = state.copyWith(
      clearStatus: true,
      clearChannel: true,
      clearSubId: true,
      clearCursor: true,
      clearSelectedNotify: true,
      clearLoadMoreError: true,
    );
    loadNotifyLogs(reset: true);
  }

  void selectNotify(String? key) {
    state = state.copyWith(
      selectedNotifyKey: key,
      clearSelectedNotify: key == null,
    );
  }

  void selectScheduler(String? key) {
    state = state.copyWith(
      selectedSchedKey: key,
      clearSelectedSched: key == null,
    );
  }

  Future<void> loadNotifyLogs({bool reset = true}) async {
    final repo = ref.read(logsRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;

    final seq = ++_notifySeq;
    final cursorToSend = reset ? null : state.cursor;
    final status = state.statusFilter;
    final channel = state.channelFilter;
    final subId = state.subIdFilter;

    state = state.copyWith(
      loadingNotify: reset,
      loadingMore: !reset,
      clearNotifyError: reset,
      clearLoadMoreError: true,
      clearCursor: reset,
    );

    try {
      final page = await repo.fetchNotifyLogs(
        subId: subId,
        channel: channel,
        status: status,
        limit: 40,
        cursor: cursorToSend,
      );
      if (!ref.mounted ||
          seq != _notifySeq ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      final merged = <NotifyLogEntry>[];
      final seen = <String>{};
      if (!reset) {
        for (final existing in state.notifyLogs) {
          final dedupe = existing.key.isNotEmpty
              ? existing.key
              : '${existing.timestamp}|${existing.channel}|${existing.subId}|${existing.status}';
          if (seen.add(dedupe)) merged.add(existing);
        }
      }
      for (final incoming in page.logs) {
        final dedupe = incoming.key.isNotEmpty
            ? incoming.key
            : '${incoming.timestamp}|${incoming.channel}|${incoming.subId}|${incoming.status}';
        if (seen.add(dedupe)) merged.add(incoming);
      }

      final repeatedCursor =
          !reset && cursorToSend != null && page.cursor == cursorToSend;
      final nextCursor = repeatedCursor ? null : page.cursor;
      final nextHasMore = repeatedCursor ? false : (page.hasMore && nextCursor != null);

      state = state.copyWith(
        notifyLogs: merged,
        cursor: nextCursor,
        clearCursor: nextCursor == null,
        hasMore: nextHasMore,
        truncated: page.truncated,
        loadingNotify: false,
        loadingMore: false,
        clearNotifyError: true,
        clearLoadMoreError: true,
      );
    } catch (e) {
      if (!ref.mounted ||
          seq != _notifySeq ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      if (reset) {
        state = state.copyWith(
          loadingNotify: false,
          notifyError: e.toString(),
        );
      } else {
        state = state.copyWith(
          loadingMore: false,
          loadMoreError: e.toString(),
        );
      }
    }
  }

  Future<void> loadSchedulerLogs() async {
    final repo = ref.read(logsRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;

    final seq = ++_schedSeq;
    state = state.copyWith(loadingSched: true, clearSchedError: true);

    try {
      final logs = await repo.fetchSchedulerLogs(limit: 40);
      if (!ref.mounted ||
          seq != _schedSeq ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      state = state.copyWith(
        schedLogs: logs,
        loadingSched: false,
        clearSchedError: true,
      );
    } catch (e) {
      if (!ref.mounted ||
          seq != _schedSeq ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      state = state.copyWith(
        loadingSched: false,
        schedError: e.toString(),
      );
    }
  }
}

final logsControllerProvider =
    NotifierProvider<LogsController, LogsState>(LogsController.new);
