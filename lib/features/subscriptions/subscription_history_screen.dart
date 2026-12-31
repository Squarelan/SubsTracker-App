import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/subscription_history.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';

/// 已归档 / 回收站历史订阅列表页（仅恢复，客户端不执行自动清理）。
class SubscriptionHistoryScreen extends ConsumerStatefulWidget {
  const SubscriptionHistoryScreen({
    super.key,
    this.initialState = 'archived',
  });

  final String initialState;

  @override
  ConsumerState<SubscriptionHistoryScreen> createState() =>
      _SubscriptionHistoryScreenState();
}

class _SubscriptionHistoryScreenState
    extends ConsumerState<SubscriptionHistoryScreen> {
  late String _state;
  bool _loading = false;
  String? _error;
  List<SubscriptionHistoryItem> _items = const [];
  final Set<String> _restoringIds = <String>{};
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState == 'trashed' ? 'trashed' : 'archived';
    Future.microtask(_load);
  }

  @override
  void didUpdateWidget(covariant SubscriptionHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialState != widget.initialState) {
      _state = widget.initialState == 'trashed' ? 'trashed' : 'archived';
      _load();
    }
  }

  Future<void> _load() async {
    final repo = ref.read(subscriptionRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;
    final seq = ++_loadSeq;
    final targetState = _state;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await repo.listHistory(state: targetState);
      if (!mounted ||
          seq != _loadSeq ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      setState(() {
        _items = page.items;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _restore(SubscriptionHistoryItem item) async {
    if (_restoringIds.contains(item.id)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复订阅'),
        content: const Text('恢复后将保留已过期记录，不会再次自动删除'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const Key('history_confirm_restore_button'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    setState(() => _restoringIds.add(item.id));
    final mutationId = 'restore-${item.id}-${DateTime.now().microsecondsSinceEpoch}';
    try {
      await repo.restore(
        item.id,
        expectedRevision: item.revision,
        mutationId: mutationId,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('已恢复并改为保留记录')),
      );
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        _load(),
      ]);
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = e.statusCode == 410
          ? '已超过 7 天恢复期限，记录已清理'
          : '恢复失败：${e.message}';
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
      if (e.statusCode == 410) {
        await _load();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('恢复失败：$e')),
      );
    } finally {
      if (mounted) {
        setState(() => _restoringIds.remove(item.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final tz = ref.watch(bootstrapControllerProvider).data?.timezone ?? 'Asia/Shanghai';
    final hPad = context.contentHorizontalPadding;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            MiuixCollapsingHeaderSliver(
              title: _state == 'trashed' ? '回收站' : '已归档',
              subtitle: '恢复后改为保留记录 · 历史实付始终保留',
              horizontalPadding: hPad,
              forceCompact: context.isCompactLandscape,
              leading: GlassIconButton(
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/subscriptions');
                  }
                },
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
              sliver: SliverList.list(
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'archived', label: Text('已归档')),
                      ButtonSegment(value: 'trashed', label: Text('回收站')),
                    ],
                    selected: {_state},
                    onSelectionChanged: (s) {
                      final next = s.first;
                      if (next == _state) return;
                      setState(() => _state = next);
                      _load();
                    },
                  ),
                  const SizedBox(height: 16),
                  if (_loading && _items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_error != null)
                    PageStateView.error(
                      title: '加载失败',
                      description: _error!,
                      onAction: _load,
                    )
                  else if (_items.isEmpty)
                    PageStateView.empty(
                      title: _state == 'trashed' ? '回收站为空' : '暂无已归档订阅',
                      description: '一次性订阅过期后按所选策略进入此处',
                    )
                  else
                    SectionGroup(
                      children: [
                        for (final item in _items)
                          _buildHistoryTile(item, tz, semantic),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryTile(
    SubscriptionHistoryItem item,
    String timezone,
    AppSemanticColors semantic,
  ) {
    final parts = <String>[];
    if (item.expiryDay != null && item.expiryDay!.isNotEmpty) {
      parts.add('到期 ${item.expiryDay}');
    } else if (item.expiryDate != null && item.expiryDate!.isNotEmpty) {
      final dt = DateTime.tryParse(item.expiryDate!);
      parts.add('到期 ${dt != null ? formatDateInTimezone(dt, timezone) : item.expiryDate}');
    }
    if (item.amount != null) {
      parts.add(formatAmount(item.amount, currency: item.currency));
    }
    if (_state == 'trashed' && item.purgeAt != null) {
      final purgeDt = DateTime.tryParse(item.purgeAt!)?.toUtc();
      if (purgeDt != null) {
        final leftHours = purgeDt.difference(DateTime.now().toUtc()).inHours;
        parts.add(leftHours > 0 ? '约 $leftHours 小时后清理' : '已过恢复期');
      }
    }
    final busy = _restoringIds.contains(item.id);
    return ListTile(
      title: Text(
        item.name.isNotEmpty ? item.name : '未命名订阅',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        parts.join(' · '),
        style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
      ),
      trailing: FilledButton.tonal(
        key: Key('history_restore_${item.id}'),
        onPressed: (item.canRestore && !busy) ? () => _restore(item) : null,
        child: busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('恢复'),
      ),
    );
  }
}
