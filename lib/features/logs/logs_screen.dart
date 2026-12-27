import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/date_utils.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/navigation_preferences.dart';
import '../../core/widgets/adaptive_page_scaffold.dart';
import '../../core/widgets/adaptive_sheet.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/log_entries.dart';
import '../auth/auth_controller.dart';
import '../settings/channel_descriptors.dart';
import 'log_redactor.dart';
import 'logs_controller.dart';

/// P08 日志中心（通知历史 + 调度日志，按会话隔离、分页去重、白名单递归脱敏、宽屏并列详情）。
class LogsScreen extends ConsumerStatefulWidget {
  const LogsScreen({super.key});

  @override
  ConsumerState<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends ConsumerState<LogsScreen> {
  int _tab = 0; // 0 = 通知历史, 1 = 调度日志

  String _formatTs(String iso, String timezone) {
    final dt = DateTime.tryParse(iso)?.toUtc();
    if (dt == null) return iso;
    final l = dateInTimezone(dt, timezone);
    return '${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}:${l.second.toString().padLeft(2, '0')}';
  }

  String _channelLabel(String id) {
    for (final ch in notificationChannelDescriptors) {
      if (ch.id == id) return ch.label;
    }
    return id;
  }

  String _resolveSubName(String subId) {
    if (subId.isEmpty) return '-';
    final subs = ref.read(bootstrapControllerProvider).data?.subscriptions ?? [];
    for (final s in subs) {
      if (s.id == subId) return s.name;
    }
    return subId;
  }

  void _openNotifyDetail(
    NotifyLogEntry entry,
    String timezone,
    bool useSidePane,
  ) {
    if (useSidePane) {
      ref.read(logsControllerProvider.notifier).selectNotify(entry.key);
      return;
    }
    final title = entry.title?.isNotEmpty == true
        ? redactSensitiveString(entry.title!)
        : '${_channelLabel(entry.channel)} 通知记录';
    final rows = buildSafeNotifySummary(
      entry: entry,
      formattedTime: _formatTs(entry.timestamp, timezone),
      channelLabel: _channelLabel(entry.channel),
      subscriptionName: _resolveSubName(entry.subId),
    );
    _showDetailSheet(title: title, rows: rows);
  }

  void _openSchedulerDetail(SchedulerLogEntry entry, bool useSidePane) {
    if (useSidePane) {
      ref.read(logsControllerProvider.notifier).selectScheduler(entry.key);
      return;
    }
    final rows = buildSafeSchedulerSummary(
      entry: entry,
      formattedStart: _formatTs(entry.startedAt, entry.timezone),
      formattedFinish: _formatTs(entry.finishedAt, entry.timezone),
    );
    _showDetailSheet(title: '调度执行详情', rows: rows);
  }

  void _showDetailSheet({
    required String title,
    required List<(String, String)> rows,
  }) {
    final safeText = formatSafeSummaryText(title, rows);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AdaptiveSheet(
        title: title,
        maxWidth: 560,
        trailing: GlassCapsuleButton(
          icon: Icons.copy_rounded,
          label: '复制',
          tone: GlassActionTone.neutral,
          size: GlassCapsuleSize.toolbar,
          onPressed: () {
            Clipboard.setData(ClipboardData(text: safeText));
            ScaffoldMessenger.of(ctx).showSnackBar(
              const SnackBar(content: Text('已复制脱敏摘要')),
            );
          },
        ),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...rows.map(
              (pair) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pair.$1,
                      style: TextStyle(
                        fontSize: 12,
                        color: ctx.semantic.tertiaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      pair.$2,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        footer: GlassCapsuleButton(
          label: '关闭',
          tone: GlassActionTone.neutral,
          size: GlassCapsuleSize.primary,
          expand: true,
          onPressed: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  Future<void> _pickChannelFilter(String? current) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AdaptiveSheet(
        title: '按渠道筛选',
        maxWidth: 480,
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('全部渠道'),
              trailing:
                  current == null ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.of(ctx).pop(''),
            ),
            ...notificationChannelDescriptors.map(
              (ch) => ListTile(
                title: Text(ch.label),
                trailing:
                    current == ch.id ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.of(ctx).pop(ch.id),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    ref
        .read(logsControllerProvider.notifier)
        .setChannelFilter(chosen.isEmpty ? null : chosen);
  }

  Future<void> _pickSubFilter(String? current) async {
    final subs = ref.read(bootstrapControllerProvider).data?.subscriptions ?? [];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AdaptiveSheet(
        title: '按订阅筛选',
        maxWidth: 480,
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('全部订阅'),
              trailing:
                  current == null ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.of(ctx).pop(''),
            ),
            ...subs.map(
              (s) => ListTile(
                title: Text(s.name),
                trailing:
                    current == s.id ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.of(ctx).pop(s.id),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    ref
        .read(logsControllerProvider.notifier)
        .setSubIdFilter(chosen.isEmpty ? null : chosen);
  }

  @override
  Widget build(BuildContext context) {
    final timezone =
        ref.watch(bootstrapControllerProvider).data?.timezone ?? 'Asia/Shanghai';
    final state = ref.watch(logsControllerProvider);
    final ctrl = ref.read(logsControllerProvider.notifier);
    final semantic = context.semantic;
    final hPad = context.contentHorizontalPadding;

    final isHiddenTab =
        ShellLayoutScope.maybeOf(context)?.hiddenIds.contains(DockId.logs) ??
            false;
    final router = GoRouter.maybeOf(context);

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (_, _) => [
          MiuixCollapsingHeaderSliver(
            title: '日志',
            horizontalPadding: hPad,
            forceCompact: context.isCompactLandscape,
            leading: isHiddenTab && router != null
                ? GlassIconButton(
                    tooltip: '返回订阅',
                    icon: Icons.arrow_back_rounded,
                    onPressed: () => router.go('/subscriptions'),
                  )
                : null,
            actions: [
              GlassIconButton(
                tooltip: '刷新',
                icon: Icons.refresh_rounded,
                onPressed: () {
                  if (_tab == 0) {
                    ctrl.loadNotifyLogs(reset: true);
                  } else {
                    ctrl.loadSchedulerLogs();
                  }
                },
              ),
            ],
          ),
        ],
        body: AdaptiveContentFrame(
        maxWidth: 1200,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 10),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('通知历史')),
                    ButtonSegment(value: 1, label: Text('调度日志')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) {
                    HapticFeedback.selectionClick();
                    setState(() => _tab = s.first);
                  },
                ),
              ),
            ),
            if (_tab == 0)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  children: [
                    ChoiceChip(
                      label: const Text('全部'),
                      selected: state.statusFilter == null,
                      showCheckmark: false,
                      onSelected: (_) => ctrl.setStatusFilter(null),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('成功'),
                      selected: state.statusFilter == 'success',
                      showCheckmark: false,
                      selectedColor: semantic.onlineSoft,
                      onSelected: (_) => ctrl.setStatusFilter('success'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('失败'),
                      selected: state.statusFilter == 'failed',
                      showCheckmark: false,
                      selectedColor: semantic.dangerSoft,
                      onSelected: (_) => ctrl.setStatusFilter('failed'),
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.filter_list_rounded, size: 16),
                      label: Text(
                        state.channelFilter != null
                            ? _channelLabel(state.channelFilter!)
                            : '渠道',
                      ),
                      onPressed: () => _pickChannelFilter(state.channelFilter),
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.layers_outlined, size: 16),
                      label: Text(
                        state.subIdFilter != null
                            ? _resolveSubName(state.subIdFilter!)
                            : '订阅',
                      ),
                      onPressed: () => _pickSubFilter(state.subIdFilter),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Expanded(
              child: _tab == 0
                  ? _buildNotifyView(state, timezone)
                  : _buildSchedulerView(state),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildNotifyView(LogsState state, String timezone) {
    final ctrl = ref.read(logsControllerProvider.notifier);
    final semantic = context.semantic;
    if (state.loadingNotify) {
      return const PageSkeletonList(itemCount: 5, itemHeight: 84);
    }
    if (state.notifyError != null && state.notifyLogs.isEmpty) {
      return PageStateView.error(
        title: '加载通知日志失败',
        description: state.notifyError!,
        onAction: () => ctrl.loadNotifyLogs(reset: true),
      );
    }
    if (state.notifyLogs.isEmpty) {
      return state.hasActiveFilters
          ? PageStateView.empty(
              icon: Icons.filter_alt_off_outlined,
              title: '没有符合条件的通知日志',
              actionLabel: '清除筛选',
              onAction: ctrl.clearFilters,
            )
          : PageStateView.empty(
              icon: Icons.notifications_none_rounded,
              title: '暂无通知记录',
              description: '发送提醒后记录会出现在这里',
            );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = context.contentHorizontalPadding;
        final bottomPad = context.contentBottomPadding;
        final useSidePane = useDetailPaneFor(constraints.maxWidth);

        Widget buildFooter() {
          if (state.loadMoreError != null) {
            return PageStatusBanner.warning(
              context,
              message: '加载更多失败：${state.loadMoreError}',
              actionLabel: '重试',
              onAction: () => ctrl.loadNotifyLogs(reset: false),
              margin: const EdgeInsets.symmetric(vertical: 8),
            );
          }
          if (state.hasMore) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: OutlinedButton(
                onPressed: state.loadingMore
                    ? null
                    : () => ctrl.loadNotifyLogs(reset: false),
                child: state.loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('加载更多'),
              ),
            );
          }
          if (state.truncated) {
            return Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                '索引未完整回填，部分历史可能未展示',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
              ),
            );
          }
          return const SizedBox.shrink();
        }

        Widget buildCard(NotifyLogEntry entry) {
          final color = entry.isSuccess ? semantic.online : semantic.danger;
          final bg = entry.isSuccess ? semantic.onlineSoft : semantic.dangerSoft;
          final selected = useSidePane && state.selectedNotifyKey == entry.key;

          return Container(
            decoration: BoxDecoration(
              color: selected
                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1)
                  : semantic.cardSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.45)
                    : semantic.border,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _openNotifyDetail(entry, timezone, useSidePane),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: semantic.fill2,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _channelLabel(entry.channel),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              entry.isSuccess ? '成功' : '失败',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: color,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _formatTs(entry.timestamp, timezone),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: semantic.tertiaryText,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        entry.title?.isNotEmpty == true
                            ? redactSensitiveString(entry.title!)
                            : _resolveSubName(entry.subId),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (!entry.isSuccess &&
                          entry.error != null &&
                          entry.error!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          redactSensitiveString(entry.error!),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: semantic.danger,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ] else if (entry.subId.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          '订阅：${_resolveSubName(entry.subId)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: semantic.tertiaryText,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final list = RefreshIndicator(
          onRefresh: () => ctrl.loadNotifyLogs(reset: true),
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              hPad,
              4,
              useSidePane ? 8 : hPad,
              bottomPad,
            ),
            itemCount: state.notifyLogs.length +
                ((state.hasMore || state.truncated || state.loadMoreError != null)
                    ? 1
                    : 0),
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, idx) => idx >= state.notifyLogs.length
                ? buildFooter()
                : buildCard(state.notifyLogs[idx]),
          ),
        );

        if (!useSidePane) return list;

        NotifyLogEntry? selected;
        for (final e in state.notifyLogs) {
          if (e.key == state.selectedNotifyKey) {
            selected = e;
            break;
          }
        }
        selected ??= state.notifyLogs.first;

        final detailRows = buildSafeNotifySummary(
          entry: selected,
          formattedTime: _formatTs(selected.timestamp, timezone),
          channelLabel: _channelLabel(selected.channel),
          subscriptionName: _resolveSubName(selected.subId),
        );
        final detailTitle = selected.title?.isNotEmpty == true
            ? redactSensitiveString(selected.title!)
            : '${_channelLabel(selected.channel)} 通知记录';

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 400, child: list),
            const SizedBox(width: 16),
            Expanded(
              child: _InlineDetailPane(
                title: detailTitle,
                rows: detailRows,
                padding: EdgeInsets.fromLTRB(0, 4, hPad, bottomPad),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSchedulerView(LogsState state) {
    final ctrl = ref.read(logsControllerProvider.notifier);
    final semantic = context.semantic;
    if (state.loadingSched) {
      return const PageSkeletonList(itemCount: 5, itemHeight: 84);
    }
    if (state.schedError != null && state.schedLogs.isEmpty) {
      return PageStateView.error(
        title: '加载调度日志失败',
        description: state.schedError!,
        onAction: ctrl.loadSchedulerLogs,
      );
    }
    if (state.schedLogs.isEmpty) {
      return PageStateView.empty(
        icon: Icons.schedule_rounded,
        title: '暂无调度日志',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = context.contentHorizontalPadding;
        final bottomPad = context.contentBottomPadding;
        final useSidePane = useDetailPaneFor(constraints.maxWidth);

        Widget buildCard(SchedulerLogEntry entry) {
          final (label, color, bg) = switch (entry.status) {
            'ok' => ('正常', semantic.online, semantic.onlineSoft),
            'partial' => ('部分失败', semantic.amber, semantic.amberSoft),
            'skipped' => ('跳过', semantic.tertiaryText, semantic.fill2),
            _ => ('异常', semantic.danger, semantic.dangerSoft),
          };
          final selected = useSidePane && state.selectedSchedKey == entry.key;

          return Container(
            decoration: BoxDecoration(
              color: selected
                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1)
                  : semantic.cardSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.45)
                    : semantic.border,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _openSchedulerDetail(entry, useSidePane),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: color,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '时段 ${entry.currentHour}',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: semantic.secondaryText,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _formatTs(entry.startedAt, entry.timezone),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: semantic.tertiaryText,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '检查 ${entry.checkedCount} · 命中 ${entry.matchedCount} · 去重 ${entry.dedupedCount} · 发送 ${entry.sentCount}',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (entry.reason != null && entry.reason!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          redactSensitiveString(entry.reason!),
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.tertiaryText,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final list = RefreshIndicator(
          onRefresh: ctrl.loadSchedulerLogs,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              hPad,
              4,
              useSidePane ? 8 : hPad,
              bottomPad,
            ),
            itemCount: state.schedLogs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, idx) => buildCard(state.schedLogs[idx]),
          ),
        );

        if (!useSidePane) return list;

        SchedulerLogEntry? selected;
        for (final e in state.schedLogs) {
          if (e.key == state.selectedSchedKey) {
            selected = e;
            break;
          }
        }
        selected ??= state.schedLogs.first;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 400, child: list),
            const SizedBox(width: 16),
            Expanded(
              child: _InlineDetailPane(
                title: '调度执行详情',
                rows: buildSafeSchedulerSummary(
                  entry: selected,
                  formattedStart:
                      _formatTs(selected.startedAt, selected.timezone),
                  formattedFinish:
                      _formatTs(selected.finishedAt, selected.timezone),
                ),
                padding: EdgeInsets.fromLTRB(0, 4, hPad, bottomPad),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _InlineDetailPane extends StatelessWidget {
  const _InlineDetailPane({
    required this.title,
    required this.rows,
    required this.padding,
  });

  final String title;
  final List<(String, String)> rows;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final safeText = formatSafeSummaryText(title, rows);
    return ListView(
      padding: padding,
      children: [
        SectionGroup(
          title: title,
          trailing: TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: safeText));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制脱敏摘要')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('复制脱敏摘要'),
          ),
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        color: context.semantic.tertiaryText,
                      ),
                    ),
                    const SizedBox(height: 3),
                    SelectableText(
                      value,
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
