import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'subscription_list_model.dart';
import 'subscription_workspace.dart';
import 'widgets/renew_sheet.dart';
import 'widgets/subscription_actions_sheet.dart';
import 'widgets/subscription_filter_sheet.dart';
import 'widgets/subscription_row.dart';

/// P03 订阅首页：
/// - 单次计算剩余天数与计数，支持 `due7` 临期钻取与 `X03` 草稿筛选/排序；
/// - 切服时自动清空查询、筛选与滚动位置，避免旧实例状态残留；
/// - 可被平板主从工作区嵌入（`selectedId` / `onSelect`）。
class SubscriptionsScreen extends ConsumerStatefulWidget {
  const SubscriptionsScreen({
    super.key,
    this.selectedId,
    this.onSelect,
    this.initialQuick,
    this.embeddedInWorkspace = false,
    this.onDeleted,
  });

  final String? selectedId;
  final ValueChanged<String>? onSelect;
  final String? initialQuick;
  final bool embeddedInWorkspace;
  final VoidCallback? onDeleted;

  @override
  ConsumerState<SubscriptionsScreen> createState() =>
      _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends ConsumerState<SubscriptionsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  SessionStamp? _lastStamp;
  bool _scrollRestored = false;

  @override
  void initState() {
    super.initState();
    _lastStamp = ref.read(activeSessionStampProvider);
    final ws = ref.read(subscriptionWorkspaceControllerProvider);
    _searchCtrl.text = ws.searchQuery;
    _scrollCtrl.addListener(_onScrollChanged);

    if (widget.initialQuick == 'due7') {
      Future.microtask(() {
        if (!mounted) return;
        ref
            .read(subscriptionWorkspaceControllerProvider.notifier)
            .enterQuickDrilldown('due7');
      });
    }
    _scheduleScrollRestore();
  }

  void _onScrollChanged() {
    if (!_scrollCtrl.hasClients || !mounted) return;
    ref
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .setScrollOffset(_scrollCtrl.offset);
  }

  void _scheduleScrollRestore() {
    if (_scrollRestored) return;
    _scrollRestored = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final target =
          ref.read(subscriptionWorkspaceControllerProvider).scrollOffset;
      if (target > 0) {
        final maxExtent = _scrollCtrl.position.maxScrollExtent;
        _scrollCtrl.jumpTo(target.clamp(0.0, maxExtent));
      }
    });
  }

  @override
  void didUpdateWidget(covariant SubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuick != oldWidget.initialQuick &&
        widget.initialQuick == 'due7') {
      Future.microtask(() {
        if (!mounted) return;
        ref
            .read(subscriptionWorkspaceControllerProvider.notifier)
            .enterQuickDrilldown('due7');
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScrollChanged);
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _resetForSessionSwitch() {
    _searchCtrl.clear();
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
  }

  String _formatSyncStatus(DateTime? dt, {String prefix = '同步于 '}) {
    if (dt == null) return '未同步';
    final l = dt.toLocal();
    final hm =
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    return '$prefix$hm';
  }

  Future<void> _openFilterSheet(
    SubscriptionFilterState currentFilter,
    SubscriptionListSnapshot snap,
  ) async {
    final next = await showSubscriptionFilterSheet(
      context,
      current: currentFilter,
      categories: snap.categories,
      canSortByAmount: snap.canSortByAmount,
      singleCurrencyCode: snap.singleCurrencyCode,
    );
    if (next != null && mounted) {
      ref
          .read(subscriptionWorkspaceControllerProvider.notifier)
          .setFilter(next);
    }
  }

  void _openItem(Subscription sub) {
    ref
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .setLastSelectedId(sub.id);
    if (widget.onSelect != null) {
      widget.onSelect!(sub.id);
    } else {
      context.push('/subscriptions/${Uri.encodeComponent(sub.id)}');
    }
  }

  void _exitQuickDrilldown() {
    final ctrl = ref.read(subscriptionWorkspaceControllerProvider.notifier);
    ctrl.exitQuickDrilldown();
    final restoredQuery =
        ref.read(subscriptionWorkspaceControllerProvider).searchQuery;
    if (_searchCtrl.text != restoredQuery) {
      _searchCtrl.text = restoredQuery;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      final selected = widget.selectedId;
      if (widget.embeddedInWorkspace && selected != null) {
        router.go('/subscriptions/${Uri.encodeComponent(selected)}');
      } else {
        router.go('/subscriptions');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final stamp = ref.watch(activeSessionStampProvider);
    if (stamp != _lastStamp) {
      _lastStamp = stamp;
      _resetForSessionSwitch();
    }

    final ws = ref.watch(subscriptionWorkspaceControllerProvider);
    final filter = ws.filter;
    if (_searchCtrl.text != ws.searchQuery) {
      _searchCtrl.value = TextEditingValue(
        text: ws.searchQuery,
        selection: TextSelection.collapsed(offset: ws.searchQuery.length),
      );
    }

    final view = ref.watch(bootstrapControllerProvider);
    final activeProfile = ref.watch(
      authControllerProvider.select((s) => s.activeProfile),
    );
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final data = view.data;
    final timezone = data?.timezone ?? 'Asia/Shanghai';
    final showLunarGlobal = data?.config.showLunar ?? false;
    final subs = data?.subscriptions ?? const <Subscription>[];

    final snapshot = SubscriptionListSnapshot.build(
      subscriptions: subs,
      serverCategories: data?.categories ?? const [],
      timezone: timezone,
    );
    final filtered = snapshot.filterAndSort(
      filter: filter,
      query: ws.searchQuery,
    );

    final hPad = widget.embeddedInWorkspace ? 14.0 : context.contentHorizontalPadding;
    final bottomPad = context.useSideRail ? 92.0 : 160.0;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embeddedInWorkspace,
        titleSpacing: hPad,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('订阅'),
            if (activeProfile != null)
              Text(
                '${activeProfile.name} · ${_formatSyncStatus(view.lastSyncedAt)}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: semantic.tertiaryText,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '筛选与排序',
            icon: Badge(
              isLabelVisible: filter.activeExtraCount > 0,
              label: Text('${filter.activeExtraCount}'),
              child: const Icon(Icons.tune_rounded),
            ),
            onPressed: () => _openFilterSheet(filter, snapshot),
          ),
          if (view.isRefreshing)
            const Padding(
              padding: EdgeInsets.only(right: 16, left: 6),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: '刷新',
              onPressed: () =>
                  ref.read(bootstrapControllerProvider.notifier).refresh(),
            ),
        ],
      ),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: context.useSideRail ? 12 : 78),
        child: Tooltip(
          message: '新建订阅',
          child: LiquidGlassSurface(
            borderRadius: null,
            interactive: true,
            tintColor: theme.colorScheme.primary,
            tintAlpha: theme.brightness == Brightness.dark ? 0.56 : 0.85,
            child: Material(
              key: const Key('add_subscription_fab'),
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  HapticFeedback.lightImpact();
                  context.push('/subscriptions/new');
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_rounded,
                        color: theme.colorScheme.onPrimary,
                        size: 22,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '新建',
                        style: TextStyle(
                          color: theme.colorScheme.onPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(bootstrapControllerProvider.notifier).refresh(),
        child: CustomScrollView(
          controller: _scrollCtrl,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (view.offlineError != null && data != null)
              SliverToBoxAdapter(
                child: PageStatusBanner.offline(
                  context,
                  message:
                      '离线 · ${_formatSyncStatus(view.lastSyncedAt, prefix: '上次同步 ')}',
                  actionLabel: '重试',
                  onAction: () =>
                      ref.read(bootstrapControllerProvider.notifier).refresh(),
                  margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 8),
                ),
              ),
            if (ws.isQuickDrilldown)
              SliverToBoxAdapter(
                child: PageStatusBanner.warning(
                  context,
                  message: '临期钻取（7 天内到期）',
                  actionLabel: '恢复原筛选',
                  onAction: _exitQuickDrilldown,
                  margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 8),
                child: TextField(
                  key: const Key('subscriptions_search_field'),
                  controller: _searchCtrl,
                  onChanged: (v) => ref
                      .read(subscriptionWorkspaceControllerProvider.notifier)
                      .setSearchQuery(v),
                  decoration: InputDecoration(
                    hintText: '搜索名称 / 分类 / 类型 / 备注',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: ws.searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: '清空搜索',
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              ref
                                  .read(
                                    subscriptionWorkspaceControllerProvider
                                        .notifier,
                                  )
                                  .setSearchQuery('');
                            },
                          )
                        : null,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  children: [
                    _FilterChipItem(
                      label: '活跃',
                      count: snapshot.activeCount,
                      selected: filter.tab == SubscriptionQuickTab.allActive,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.allActive),
                          ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '7 天内',
                      count: snapshot.dueSoonCount,
                      accentColor: semantic.amber,
                      selected: filter.tab == SubscriptionQuickTab.dueSoon,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.dueSoon),
                          ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '已逾期',
                      count: snapshot.overdueCount,
                      accentColor: semantic.danger,
                      selected: filter.tab == SubscriptionQuickTab.overdue,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.overdue),
                          ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '已停用',
                      count: snapshot.inactiveCount,
                      selected: filter.tab == SubscriptionQuickTab.inactive,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.inactive),
                          ),
                    ),
                  ],
                ),
              ),
            ),
            if (filter.activeExtraCount > 0)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            if (filter.category != null) '分类：${filter.category}',
                            if (filter.mode != null)
                              '模式：${filter.mode == 'cycle' ? '循环' : '重置'}',
                            if (filter.sortOrder == SubscriptionSortOrder.nameAsc)
                              '按名称',
                            if (filter.sortOrder ==
                                SubscriptionSortOrder.amountDesc)
                              '按金额',
                            '共 ${filtered.length} 项',
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 12,
                            color: semantic.secondaryText,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => ref
                            .read(
                              subscriptionWorkspaceControllerProvider.notifier,
                            )
                            .setFilter(SubscriptionFilterState(tab: filter.tab)),
                        child: const Text('清除'),
                      ),
                    ],
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            if (data == null && view.isRefreshing)
              const SliverToBoxAdapter(child: PageSkeletonList(itemCount: 5))
            else if (data == null && view.offlineError != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: PageStateView.error(
                  title: '加载订阅列表失败',
                  description: view.offlineError!,
                  onAction: () =>
                      ref.read(bootstrapControllerProvider.notifier).refresh(),
                ),
              )
            else if (subs.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: PageStateView.empty(
                  title: '还没有订阅',
                  description: '添加你的第一项订阅，开启精准到期提醒',
                  actionLabel: '添加第一项订阅',
                  onAction: () => context.push('/subscriptions/new'),
                ),
              )
            else if (filtered.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: PageStateView.empty(
                  icon: Icons.filter_alt_off_outlined,
                  title: '没有符合条件的订阅',
                  description: '尝试清空搜索词或筛选条件',
                  actionLabel: '清空筛选',
                  onAction: () {
                    _searchCtrl.clear();
                    ref
                        .read(subscriptionWorkspaceControllerProvider.notifier)
                        .clearFilterAndQuery();
                  },
                ),
              )
            else
              SliverLayoutBuilder(
                builder: (context, sliverConstraints) {
                  final availW = sliverConstraints.crossAxisExtent;
                  final innerW = availW - hPad * 2;

                  if (!widget.embeddedInWorkspace && innerW >= 680) {
                    final cols = innerW >= 1040 ? 3 : 2;
                    return SliverPadding(
                      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisExtent: 86,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final item = filtered[index];
                            final sub = item.subscription;
                            return SubscriptionRow(
                              item: item,
                              timezone: timezone,
                              showLunar: sub.useLunar || showLunarGlobal,
                              selected: widget.selectedId == sub.id,
                              onTap: () => _openItem(sub),
                              onMoreActions: () => showSubscriptionActionsSheet(
                                context,
                                ref,
                                subscription: sub,
                                timezone: timezone,
                                onDeleted: widget.onDeleted,
                              ),
                            );
                          },
                          childCount: filtered.length,
                        ),
                      ),
                    );
                  }

                  return SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                    sliver: SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final sub = item.subscription;
                        return Dismissible(
                          key: ValueKey('sub-${sub.id}'),
                          background: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: BoxDecoration(
                              color: semantic.onlineSoft,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.autorenew_rounded,
                                    color: semantic.online),
                                const SizedBox(width: 8),
                                Text(
                                  '续订',
                                  style: TextStyle(
                                    color: semantic.online,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          secondaryBackground: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: BoxDecoration(
                              color: semantic.amberSoft,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  '更多操作',
                                  style: TextStyle(
                                    color: semantic.amber,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(Icons.more_horiz_rounded,
                                    color: semantic.amber),
                              ],
                            ),
                          ),
                          confirmDismiss: (direction) async {
                            HapticFeedback.lightImpact();
                            if (direction == DismissDirection.startToEnd) {
                              await showRenewSheet(context, ref, sub, timezone);
                            } else {
                              await showSubscriptionActionsSheet(
                                context,
                                ref,
                                subscription: sub,
                                timezone: timezone,
                                onDeleted: widget.onDeleted,
                              );
                            }
                            return false;
                          },
                          child: SubscriptionRow(
                            item: item,
                            timezone: timezone,
                            showLunar: sub.useLunar || showLunarGlobal,
                            selected: widget.selectedId == sub.id,
                            onTap: () => _openItem(sub),
                            onMoreActions: () => showSubscriptionActionsSheet(
                              context,
                              ref,
                              subscription: sub,
                              timezone: timezone,
                              onDeleted: widget.onDeleted,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.accentColor,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final activeColor = accentColor ?? theme.colorScheme.primary;
    return ChoiceChip(
      label: Text('$label $count'),
      selected: selected,
      onSelected: (_) {
        HapticFeedback.selectionClick();
        onTap();
      },
      selectedColor: activeColor.withValues(alpha: 0.16),
      side: BorderSide(color: selected ? activeColor : semantic.border),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? activeColor : semantic.secondaryText,
      ),
      showCheckmark: false,
    );
  }
}
