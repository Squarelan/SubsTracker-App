import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/date_utils.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/log_entries.dart';
import '../auth/auth_controller.dart';
import '../settings/channel_descriptors.dart';

class LogsScreen extends ConsumerStatefulWidget {
  const LogsScreen({super.key});

  @override
  ConsumerState<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends ConsumerState<LogsScreen> {
  int _tab = 0; // 0 = 通知历史, 1 = 调度日志

  // 通知历史状态
  List<NotifyLogEntry> _notifyLogs = const [];
  String? _cursor;
  bool _hasMore = false;
  bool _truncated = false;
  bool _loadingNotify = false;
  bool _loadingMore = false;
  String? _notifyError;
  String? _statusFilter; // null | 'success' | 'failed'
  String? _channelFilter;
  String? _subIdFilter;

  // 调度日志状态
  List<SchedulerLogEntry> _schedLogs = const [];
  bool _loadingSched = false;
  String? _schedError;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadNotifyLogs(reset: true);
      _loadSchedulerLogs();
    });
  }

  Future<void> _loadNotifyLogs({bool reset = true}) async {
    final repo = ref.read(logsRepositoryProvider);
    if (repo == null) return;
    setState(() {
      if (reset) {
        _loadingNotify = true;
        _notifyError = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final page = await repo.fetchNotifyLogs(
        subId: _subIdFilter,
        channel: _channelFilter,
        status: _statusFilter,
        limit: 40,
        cursor: reset ? null : _cursor,
      );
      if (!mounted) return;
      setState(() {
        _notifyLogs = reset ? page.logs : [..._notifyLogs, ...page.logs];
        _cursor = page.cursor;
        _hasMore = page.hasMore;
        _truncated = page.truncated;
        _loadingNotify = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _notifyError = e.toString();
          _loadingNotify = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadSchedulerLogs() async {
    final repo = ref.read(logsRepositoryProvider);
    if (repo == null) return;
    setState(() {
      _loadingSched = true;
      _schedError = null;
    });
    try {
      final logs = await repo.fetchSchedulerLogs(limit: 40);
      if (!mounted) return;
      setState(() {
        _schedLogs = logs;
        _loadingSched = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _schedError = e.toString();
          _loadingSched = false;
        });
      }
    }
  }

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

  void _showNotifyDetail(NotifyLogEntry entry, String timezone) {
    final rawText = entry.raw != null
        ? const JsonEncoder.withIndent('  ').convert(entry.raw)
        : '';
    _showDetailSheet(
      title: entry.title?.isNotEmpty == true
          ? entry.title!
          : '${_channelLabel(entry.channel)} 通知记录',
      rows: [
        ('时间', _formatTs(entry.timestamp, timezone)),
        ('状态', entry.isSuccess ? '成功' : '失败'),
        ('渠道', _channelLabel(entry.channel)),
        ('订阅', _resolveSubName(entry.subId)),
        if (entry.ruleId != null && entry.ruleId!.isNotEmpty)
          ('规则 ID', entry.ruleId!),
        if (entry.content != null && entry.content!.isNotEmpty)
          ('正文', entry.content!),
        if (entry.error != null && entry.error!.isNotEmpty)
          ('错误', entry.error!),
      ],
      rawJson: rawText,
    );
  }

  void _showSchedulerDetail(SchedulerLogEntry entry) {
    final rawText = entry.extra != null
        ? const JsonEncoder.withIndent('  ').convert(entry.extra)
        : '';
    _showDetailSheet(
      title: '调度执行详情',
      rows: [
        ('开始时间', _formatTs(entry.startedAt, entry.timezone)),
        ('结束时间', _formatTs(entry.finishedAt, entry.timezone)),
        ('状态', entry.status),
        ('时区', entry.timezone),
        ('当前时段', entry.currentHour),
        (
          '允许时段',
          entry.configuredHours.isEmpty
              ? '每整点'
              : entry.configuredHours.join(', '),
        ),
        ('窗口命中', entry.inWindow ? '是' : '否'),
        (
          '统计',
          '检查 ${entry.checkedCount} · 命中 ${entry.matchedCount} · 去重 ${entry.dedupedCount} · 发送 ${entry.sentCount} · 自动续订 ${entry.autoRenewedCount}',
        ),
        if (entry.attempted != null)
          (
            '发送回执',
            '尝试 ${entry.attempted} · 成功 ${entry.successCount ?? 0} · 失败 ${entry.failedCount ?? 0}',
          ),
        if (entry.reason != null && entry.reason!.isNotEmpty)
          ('原因', entry.reason!),
      ],
      rawJson: rawText,
    );
  }

  void _showDetailSheet({
    required String title,
    required List<(String, String)> rows,
    required String rawJson,
  }) {
    final semantic = context.semantic;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        minChildSize: 0.35,
        expand: false,
        builder: (_, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: semantic.cardSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: semantic.border)),
          ),
          child: ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: semantic.fill2,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 12),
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
                          color: semantic.tertiaryText,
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
              if (rawJson.isNotEmpty) ...[
                Divider(height: 20, color: semantic.border),
                Row(
                  children: [
                    Text(
                      '原始返回',
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.tertiaryText,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: rawJson));
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('已复制 JSON')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('复制'),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.fill1,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: semantic.border),
                  ),
                  child: SelectableText(
                    rawJson,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickChannelFilter() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('全部渠道'),
              trailing:
                  _channelFilter == null ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.of(ctx).pop(''),
            ),
            ...notificationChannelDescriptors.map(
              (ch) => ListTile(
                title: Text(ch.label),
                trailing: _channelFilter == ch.id
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.of(ctx).pop(ch.id),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    setState(() => _channelFilter = chosen.isEmpty ? null : chosen);
    await _loadNotifyLogs(reset: true);
  }

  Future<void> _pickSubFilter() async {
    final subs = ref.read(bootstrapControllerProvider).data?.subscriptions ?? [];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: const Text('全部订阅'),
              trailing:
                  _subIdFilter == null ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.of(ctx).pop(''),
            ),
            ...subs.map(
              (s) => ListTile(
                title: Text(s.name),
                trailing: _subIdFilter == s.id
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.of(ctx).pop(s.id),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    setState(() => _subIdFilter = chosen.isEmpty ? null : chosen);
    await _loadNotifyLogs(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final timezone =
        ref.watch(bootstrapControllerProvider).data?.timezone ?? 'Asia/Shanghai';
    final semantic = context.semantic;

    return Scaffold(
      appBar: AppBar(
        title: const Text('日志'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '刷新',
            onPressed: () {
              if (_tab == 0) {
                _loadNotifyLogs(reset: true);
              } else {
                _loadSchedulerLogs();
              }
            },
          ),
        ],
      ),
      body: AdaptiveContentFrame(
        maxWidth: 1100,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.contentHorizontalPadding,
                4,
                context.contentHorizontalPadding,
                10,
              ),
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
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  ChoiceChip(
                    label: const Text('全部'),
                    selected: _statusFilter == null,
                    showCheckmark: false,
                    onSelected: (_) {
                      setState(() => _statusFilter = null);
                      _loadNotifyLogs(reset: true);
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('成功'),
                    selected: _statusFilter == 'success',
                    showCheckmark: false,
                    selectedColor: semantic.onlineSoft,
                    onSelected: (_) {
                      setState(() => _statusFilter = 'success');
                      _loadNotifyLogs(reset: true);
                    },
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('失败'),
                    selected: _statusFilter == 'failed',
                    showCheckmark: false,
                    selectedColor: semantic.dangerSoft,
                    onSelected: (_) {
                      setState(() => _statusFilter = 'failed');
                      _loadNotifyLogs(reset: true);
                    },
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.filter_list_rounded, size: 16),
                    label: Text(
                      _channelFilter != null
                          ? _channelLabel(_channelFilter!)
                          : '渠道',
                    ),
                    onPressed: _pickChannelFilter,
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.layers_outlined, size: 16),
                    label: Text(
                      _subIdFilter != null ? _resolveSubName(_subIdFilter!) : '订阅',
                    ),
                    onPressed: _pickSubFilter,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Expanded(
            child: _tab == 0
                ? _buildNotifyList(timezone)
                : _buildSchedulerList(),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildNotifyList(String timezone) {
    final semantic = context.semantic;
    if (_loadingNotify) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_notifyError != null && _notifyLogs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_notifyError!, style: TextStyle(color: semantic.danger)),
        ),
      );
    }
    if (_notifyLogs.isEmpty) {
      return Center(
        child: Text(
          '暂无通知记录',
          style: TextStyle(color: semantic.tertiaryText),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadNotifyLogs(reset: true),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = context.contentHorizontalPadding;
          final bottomPad = context.contentBottomPadding;
          final isWide = constraints.maxWidth - hPad * 2 >= 820;

          Widget buildFooter() {
            if (_hasMore) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: OutlinedButton(
                  onPressed: _loadingMore
                      ? null
                      : () => _loadNotifyLogs(reset: false),
                  child: _loadingMore
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('加载更多'),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                '索引未完整回填，部分历史可能未展示',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
              ),
            );
          }

          Widget buildNotifyCard(NotifyLogEntry entry) {
            final color = entry.isSuccess ? semantic.online : semantic.danger;
            final bg =
                entry.isSuccess ? semantic.onlineSoft : semantic.dangerSoft;

            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _showNotifyDetail(entry, timezone),
                child: Padding(
                  padding: const EdgeInsets.all(13),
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
                            ? entry.title!
                            : _resolveSubName(entry.subId),
                        style: const TextStyle(
                          fontSize: 14,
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
                          entry.error!,
                          style: TextStyle(
                              fontSize: 12.5, color: semantic.danger),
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
            );
          }

          if (isWide) {
            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 8),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisExtent: 126,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 10,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (_, idx) => buildNotifyCard(_notifyLogs[idx]),
                      childCount: _notifyLogs.length,
                    ),
                  ),
                ),
                if (_hasMore || _truncated)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                    sliver: SliverToBoxAdapter(child: buildFooter()),
                  )
                else
                  SliverToBoxAdapter(child: SizedBox(height: bottomPad)),
              ],
            );
          }

          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
            itemCount: _notifyLogs.length + (_hasMore || _truncated ? 1 : 0),
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (ctx, idx) => idx >= _notifyLogs.length
                ? buildFooter()
                : buildNotifyCard(_notifyLogs[idx]),
          );
        },
      ),
    );
  }

  Widget _buildSchedulerList() {
    final semantic = context.semantic;
    if (_loadingSched) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_schedError != null && _schedLogs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_schedError!, style: TextStyle(color: semantic.danger)),
        ),
      );
    }
    if (_schedLogs.isEmpty) {
      return Center(
        child: Text(
          '暂无调度日志',
          style: TextStyle(color: semantic.tertiaryText),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadSchedulerLogs,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = context.contentHorizontalPadding;
          final bottomPad = context.contentBottomPadding;
          final isWide = constraints.maxWidth - hPad * 2 >= 820;

          Widget buildSchedCard(SchedulerLogEntry entry) {
            final (label, color, bg) = switch (entry.status) {
              'ok' => ('正常', semantic.online, semantic.onlineSoft),
              'partial' => ('部分失败', semantic.amber, semantic.amberSoft),
              'skipped' => ('跳过', semantic.tertiaryText, semantic.fill2),
              _ => ('异常', semantic.danger, semantic.dangerSoft),
            };
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _showSchedulerDetail(entry),
                child: Padding(
                  padding: const EdgeInsets.all(13),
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
                          entry.reason!,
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
            );
          }

          if (isWide) {
            return GridView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisExtent: 122,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: _schedLogs.length,
              itemBuilder: (_, idx) => buildSchedCard(_schedLogs[idx]),
            );
          }

          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
            itemCount: _schedLogs.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, idx) => buildSchedCard(_schedLogs[idx]),
          );
        },
      ),
    );
  }
}
