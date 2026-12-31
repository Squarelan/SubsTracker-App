import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/dashboard_dates.dart';
import '../../core/theme/navigation_preferences.dart';
import '../../core/widgets/adaptive_page_scaffold.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/glass_action_menu.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import '../subscriptions/subscription_workspace.dart';
import 'widgets/activity_timeline.dart';
import 'widgets/expense_summary.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _timelineTab = 0; // 0=7 天内到期（含今天）, 1=过去 7 天已付
  String? _lastMismatchRefreshKey;

  void _scheduleMismatchRefresh(String key) {
    if (_lastMismatchRefreshKey == key) return;
    _lastMismatchRefreshKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final view = ref.read(dashboardControllerProvider);
      if (view.isRefreshing) return;
      ref.read(dashboardControllerProvider.notifier).refresh();
    });
  }

  Future<void> _showAmbiguousPicker(List<Subscription> candidates) async {
    final selected = await showModalBottomSheet<Subscription>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                '存在同名订阅，请选择一项',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            for (final sub in candidates)
              ListTile(
                title: Text(sub.name),
                subtitle: Text(
                  sub.expiryDate.isNotEmpty
                      ? 'ID ${sub.id} · ${sub.expiryDate}'
                      : 'ID ${sub.id}',
                ),
                onTap: () => Navigator.of(ctx).pop(sub),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    context.push('/subscriptions/${Uri.encodeComponent(selected.id)}');
  }

  void _openTimelineItem(Map<String, dynamic> item, {required bool isUpcoming}) {
    final String? subscriptionId;
    final String name;
    if (isUpcoming) {
      final entry = DashboardUpcomingEntry.fromJson(item);
      subscriptionId = entry.subscriptionId;
      name = entry.name;
    } else {
      final entry = DashboardPaymentEntry.fromJson(item);
      subscriptionId = entry.subscriptionId;
      name = entry.name;
    }

    final subs = ref.read(bootstrapControllerProvider).data?.subscriptions ?? [];
    if (subscriptionId != null && subscriptionId.isNotEmpty && subs.isEmpty) {
      context.push('/subscriptions/${Uri.encodeComponent(subscriptionId)}');
      return;
    }

    final match = resolveSubscriptionMatch(
      subscriptionId: subscriptionId,
      name: name,
      subscriptions: subs,
    );
    switch (match) {
      case SubscriptionMatched(:final subscription):
        context.push('/subscriptions/${Uri.encodeComponent(subscription.id)}');
      case SubscriptionAmbiguous(:final candidates):
        _showAmbiguousPicker(candidates);
      case SubscriptionNotFound():
        if (name == '已失效订阅' || name.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('该记录对应的订阅已不存在')),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('未找到订阅「$name」（可能已被删除）')),
          );
        }
    }
  }

  void _drilldownDueSoon() {
    HapticFeedback.selectionClick();
    ref
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .enterQuickDrilldown('due7', sourceRoute: '/dashboard');
    context.go('/subscriptions?quick=due7');
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(dashboardControllerProvider);
    final stats = view.stats;
    final subscriptions = ref.watch(
      bootstrapControllerProvider.select(
        (s) => s.data?.subscriptions ?? const <Subscription>[],
      ),
    );
    final mismatchKey = stats == null
        ? 'none'
        : '${stats.asOf ?? ''}|${view.lastSyncedAt?.toIso8601String() ?? ''}';
    final effectiveSnapshotTime = stats?.parsedAsOf ?? view.lastSyncedAt;
    final metrics = ShellLayoutScope.maybeOf(context);
    final isHiddenTab =
        metrics?.hiddenIds.contains(DockId.dashboard) ?? false;
    final hiddenIds = metrics?.hiddenIds ?? const <DockId>{};
    final router = GoRouter.maybeOf(context);
    final hPad = context.contentHorizontalPadding;
    final bottomPad =
        metrics?.contentBottomPadding ?? context.contentBottomPadding;
    final menuActions = <GlassMenuAction>[
      if (router != null)
        GlassMenuAction(
          id: 'nav_settings',
          label: '底栏与液态玻璃',
          icon: Icons.auto_awesome_mosaic_outlined,
          onSelected: () => router.push('/settings/navigation'),
        ),
      if (router != null)
        for (final id in hiddenIds)
          if (id != DockId.dashboard)
            GlassMenuAction(
              id: 'hidden_${id.name}',
              label: defaultLabelForDockId(id),
              icon: id == DockId.logs
                  ? Icons.receipt_long_outlined
                  : Icons.layers_outlined,
              badgeText: '已隐藏',
              onSelected: () => router.go(routeForDockId(id)),
            ),
    ];

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(dashboardControllerProvider.notifier).refresh(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final contentPad = hPad;
            final effectiveW = constraints.maxWidth > 1180
                ? 1180.0
                : constraints.maxWidth;
            final sidePad = constraints.maxWidth > 1180
                ? (constraints.maxWidth - 1180.0) / 2.0 + contentPad
                : contentPad;
            final isWide = effectiveW - contentPad * 2 >= 820;

            final headerSliver = MiuixCollapsingHeaderSliver(
              title: '仪表盘',
              horizontalPadding: sidePad,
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
                  loading: view.isRefreshing,
                  onPressed: view.isRefreshing
                      ? null
                      : () => ref
                          .read(dashboardControllerProvider.notifier)
                          .refresh(),
                ),
                if (menuActions.isNotEmpty)
                  GlassActionMenuButton(
                    tooltip: '更多操作',
                    actions: menuActions,
                  ),
              ],
            );

            if (stats == null && view.isRefreshing) {
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  headerSliver,
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(sidePad, 8, sidePad, bottomPad),
                    sliver: const SliverToBoxAdapter(
                      child: PageSkeletonList(itemCount: 4),
                    ),
                  ),
                ],
              );
            }

            if (stats == null) {
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  headerSliver,
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: PageStateView.error(
                      title: '暂无仪表盘数据',
                      description: view.error ?? '请下拉或点击重试以加载统计信息。',
                      onAction: () => ref
                          .read(dashboardControllerProvider.notifier)
                          .refresh(),
                    ),
                  ),
                ],
              );
            }

            return CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                headerSliver,
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(sidePad, 8, sidePad, bottomPad),
                  sliver: SliverList.list(
                    children: [
                  if (stats.schedulerStatus != null) ...[
                    SchedulerHealthBanner(
                      status: stats.schedulerStatus!,
                      onTap: () => context.go('/logs'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  ExpenseSummarySection(
                    stats: stats,
                    isWide: isWide,
                    onDrilldownDueSoon: _drilldownDueSoon,
                  ),
                  const SizedBox(height: 12),
                  ExchangeRateBadge(meta: stats.exchangeRatesMeta),
                  const SizedBox(height: 18),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: CategoryPieSection(
                            slices: stats.expenseByCategory,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: TypeDistributionSection(
                            slices: stats.expenseByType,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    CategoryPieSection(slices: stats.expenseByCategory),
                    const SizedBox(height: 16),
                    TypeDistributionSection(slices: stats.expenseByType),
                  ],
                  const SizedBox(height: 18),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SectionGroup(
                            title:
                                '7 天内到期（含今天） (${stats.upcomingRenewals.length})',
                            children: [
                              ActivityTimelineList(
                                items: stats.upcomingRenewals,
                                emptyText: '未来 7 天内暂无待续费订阅',
                                timezone: stats.timezone,
                                isUpcoming: true,
                                snapshotSavedAt: effectiveSnapshotTime,
                                subscriptions: subscriptions,
                                onServerDaysMismatch: () =>
                                    _scheduleMismatchRefresh(mismatchKey),
                                onOpenItem: (item) =>
                                    _openTimelineItem(item, isUpcoming: true),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: SectionGroup(
                            title: '过去 7 天已付 (${stats.recentPayments.length})',
                            children: [
                              ActivityTimelineList(
                                items: stats.recentPayments,
                                emptyText: '过去 7 天内暂无支付记录',
                                timezone: stats.timezone,
                                isUpcoming: false,
                                snapshotSavedAt: effectiveSnapshotTime,
                                subscriptions: subscriptions,
                                onOpenItem: (item) =>
                                    _openTimelineItem(item, isUpcoming: false),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    SegmentedButton<int>(
                      segments: [
                        ButtonSegment(
                          value: 0,
                          label: Text(
                            '7 天内到期 (${stats.upcomingRenewals.length})',
                          ),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: Text(
                            '过去 7 天已付 (${stats.recentPayments.length})',
                          ),
                        ),
                      ],
                      selected: {_timelineTab},
                      onSelectionChanged: (s) {
                        HapticFeedback.selectionClick();
                        setState(() => _timelineTab = s.first);
                      },
                    ),
                    const SizedBox(height: 10),
                    SectionGroup(
                      title: _timelineTab == 0
                          ? '7 天内到期（含今天）'
                          : '过去 7 天已付',
                      children: [
                        if (_timelineTab == 0)
                          ActivityTimelineList(
                            items: stats.upcomingRenewals,
                            emptyText: '未来 7 天内暂无待续费订阅',
                            timezone: stats.timezone,
                            isUpcoming: true,
                            snapshotSavedAt: effectiveSnapshotTime,
                            subscriptions: subscriptions,
                            onServerDaysMismatch: () =>
                                _scheduleMismatchRefresh(mismatchKey),
                            onOpenItem: (item) =>
                                _openTimelineItem(item, isUpcoming: true),
                          )
                        else
                          ActivityTimelineList(
                            items: stats.recentPayments,
                            emptyText: '过去 7 天内暂无支付记录',
                            timezone: stats.timezone,
                            isUpcoming: false,
                            snapshotSavedAt: effectiveSnapshotTime,
                            subscriptions: subscriptions,
                            onOpenItem: (item) =>
                                _openTimelineItem(item, isUpcoming: false),
                          ),
                      ],
                    ),
                  ],
                  ],
                ),
              ),
            ],
            );
          },
        ),
      ),
    );
  }
}
