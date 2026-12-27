import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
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
  int _timelineTab = 0; // 0=未来 7 天待续, 1=过去 7 天已付

  void _openTimelineItem(Map<String, dynamic> item) {
    final directId = (item['subscriptionId'] ?? item['id']) as String?;
    if (directId != null && directId.isNotEmpty) {
      context.push('/subscriptions/${Uri.encodeComponent(directId)}');
      return;
    }
    final name = item['name'] as String?;
    if (name == null || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该记录对应的订阅已不存在')),
      );
      return;
    }
    final subs = ref.read(bootstrapControllerProvider).data?.subscriptions ?? [];
    for (final s in subs) {
      if (s.name == name) {
        context.push('/subscriptions/${Uri.encodeComponent(s.id)}');
        return;
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('未找到订阅「$name」（可能已被删除）')),
    );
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('仪表盘'),
        actions: [
          if (view.isRefreshing)
            const Padding(
              padding: EdgeInsets.only(right: 16),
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
                  ref.read(dashboardControllerProvider.notifier).refresh(),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(dashboardControllerProvider.notifier).refresh(),
        child: AdaptiveContentFrame(
          maxWidth: 1180,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final hPad = context.contentHorizontalPadding;
              final isWide = constraints.maxWidth - hPad * 2 >= 820;

              if (stats == null && view.isRefreshing) {
                return ListView(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    8,
                    hPad,
                    context.contentBottomPadding,
                  ),
                  children: const [PageSkeletonList(itemCount: 4)],
                );
              }

              if (stats == null) {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const SizedBox(height: 80),
                    PageStateView.error(
                      title: '暂无仪表盘数据',
                      description: view.error ?? '请下拉或点击重试以加载统计信息。',
                      onAction: () => ref
                          .read(dashboardControllerProvider.notifier)
                          .refresh(),
                    ),
                  ],
                );
              }

              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  8,
                  hPad,
                  context.contentBottomPadding,
                ),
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
                                '未来 7 天待续 (${stats.upcomingRenewals.length})',
                            children: [
                              ActivityTimelineList(
                                items: stats.upcomingRenewals,
                                emptyText: '未来 7 天内暂无待续费订阅',
                                timezone: stats.timezone,
                                isUpcoming: true,
                                onOpenItem: _openTimelineItem,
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
                                onOpenItem: _openTimelineItem,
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
                            '未来 7 天待续 (${stats.upcomingRenewals.length})',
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
                      children: [
                        if (_timelineTab == 0)
                          ActivityTimelineList(
                            items: stats.upcomingRenewals,
                            emptyText: '未来 7 天内暂无待续费订阅',
                            timezone: stats.timezone,
                            isUpcoming: true,
                            onOpenItem: _openTimelineItem,
                          )
                        else
                          ActivityTimelineList(
                            items: stats.recentPayments,
                            emptyText: '过去 7 天内暂无支付记录',
                            timezone: stats.timezone,
                            isUpcoming: false,
                            onOpenItem: _openTimelineItem,
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
