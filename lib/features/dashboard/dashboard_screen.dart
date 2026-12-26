import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/dashboard_stats.dart';
import '../auth/auth_controller.dart';

const List<Color> _chartPalette = [
  Color(0xFF3B82F6),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFF06B6D4),
  Color(0xFF8B5CF6),
  Color(0xFFEF4444),
  Color(0xFFEC4899),
  Color(0xFF64748B),
];

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  int _touchedCategoryIndex = -1;
  int _timelineTab = 0; // 0=未来 7 天待续, 1=过去 7 天已付

  void _openByName(String? name) {
    if (name == null || name.isEmpty) return;
    final subs = ref.read(bootstrapControllerProvider).data?.subscriptions ?? [];
    for (final s in subs) {
      if (s.name == name) {
        context.push('/subscriptions/${Uri.encodeComponent(s.id)}');
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(dashboardControllerProvider);
    final semantic = context.semantic;
    final theme = Theme.of(context);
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

              final categoryCard = stats != null && stats.expenseByCategory.isNotEmpty
                  ? Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            SizedBox(
                              height: 190,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  PieChart(
                                    PieChartData(
                                      centerSpaceRadius: 56,
                                      sectionsSpace: 2,
                                      pieTouchData: PieTouchData(
                                        touchCallback: (event, response) {
                                          if (!event.isInterestedForInteractions ||
                                              response?.touchedSection == null) {
                                            return;
                                          }
                                          final idx = response!.touchedSection!
                                              .touchedSectionIndex;
                                          if (idx != _touchedCategoryIndex) {
                                            HapticFeedback.selectionClick();
                                            setState(() =>
                                                _touchedCategoryIndex = idx);
                                          }
                                        },
                                      ),
                                      sections: stats.expenseByCategory
                                          .asMap()
                                          .entries
                                          .map((entry) {
                                        final idx = entry.key;
                                        final item = entry.value;
                                        final isTouched =
                                            idx == _touchedCategoryIndex;
                                        return PieChartSectionData(
                                          value: item.amount <= 0
                                              ? 0.01
                                              : item.amount,
                                          title: item.percentage >= 8
                                              ? '${item.percentage}%'
                                              : '',
                                          radius: isTouched ? 42 : 34,
                                          color: _chartPalette[
                                              idx % _chartPalette.length],
                                          titleStyle: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                  _PieCenterSummary(
                                    slice: (_touchedCategoryIndex >= 0 &&
                                            _touchedCategoryIndex <
                                                stats.expenseByCategory.length)
                                        ? stats.expenseByCategory[
                                            _touchedCategoryIndex]
                                        : stats.expenseByCategory.first,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              children: stats.expenseByCategory
                                  .asMap()
                                  .entries
                                  .map((entry) {
                                final idx = entry.key;
                                final item = entry.value;
                                final color =
                                    _chartPalette[idx % _chartPalette.length];
                                return Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: color,
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '${item.label} ${formatAmount(item.amount)} (${item.percentage}%)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: semantic.secondaryText,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    )
                  : null;

              final typeCard = stats != null && stats.expenseByType.isNotEmpty
                  ? Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          children:
                              stats.expenseByType.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final slice = entry.value;
                            final color =
                                _chartPalette[idx % _chartPalette.length];
                            return Padding(
                              padding: EdgeInsets.only(top: idx == 0 ? 0 : 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          slice.label,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${formatAmount(slice.amount)} · ${slice.percentage}%',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: semantic.secondaryText,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      minHeight: 6,
                                      value: (slice.percentage / 100)
                                          .clamp(0.0, 1.0),
                                      backgroundColor: semantic.fill2,
                                      color: color,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    )
                  : null;

              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  4,
                  hPad,
                  context.contentBottomPadding,
                ),
                children: [
                  if (stats == null && view.isRefreshing)
                    const Padding(
                      padding: EdgeInsets.only(top: 120),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (stats == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 120),
                      child: Center(
                        child: Text(
                          view.error ?? '暂无仪表盘数据',
                          style: TextStyle(color: semantic.secondaryText),
                        ),
                      ),
                    )
                  else ...[
                    if (stats.schedulerStatus != null) ...[
                      _SchedulerBanner(
                        status: stats.schedulerStatus!,
                        onTap: () => context.go('/logs'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (isWide)
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _MetricCard(
                                label: '本月实付（现金流）',
                                value: formatAmount(stats.monthlyExpense.amount),
                                hint:
                                    '本年实付 ${formatAmount(stats.yearlyExpense.amount)} · 月均 ${formatAmount(stats.yearlyExpense.monthlyAverage)}',
                                trendText: _formatTrend(stats.monthlyExpense),
                                trendColor:
                                    stats.monthlyExpense.trendDirection == 'up'
                                        ? semantic.danger
                                        : stats.monthlyExpense.trendDirection ==
                                                'down'
                                            ? semantic.online
                                            : semantic.tertiaryText,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _MetricCard(
                                label: '折合月费（活跃）',
                                value:
                                    formatAmount(stats.recurringExpense.monthly),
                                hint:
                                    '年化 ${formatAmount(stats.recurringExpense.yearly)} · ${stats.recurringExpense.pricedCount} 项计价',
                                accent: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Card(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                    horizontal: 8,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceAround,
                                    children: [
                                      _StatPill(
                                        label: '活跃订阅',
                                        value:
                                            '${stats.activeSubscriptions.active}',
                                        color: semantic.online,
                                      ),
                                      _StatPill(
                                        label: '7 天内到期',
                                        value:
                                            '${stats.activeSubscriptions.expiringSoon}',
                                        color: semantic.amber,
                                      ),
                                      _StatPill(
                                        label: '总订阅数',
                                        value:
                                            '${stats.activeSubscriptions.total}',
                                        color: semantic.secondaryText,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(
                            child: _MetricCard(
                              label: '本月实付（现金流）',
                              value: formatAmount(stats.monthlyExpense.amount),
                              hint:
                                  '本年实付 ${formatAmount(stats.yearlyExpense.amount)} · 月均 ${formatAmount(stats.yearlyExpense.monthlyAverage)}',
                              trendText: _formatTrend(stats.monthlyExpense),
                              trendColor:
                                  stats.monthlyExpense.trendDirection == 'up'
                                      ? semantic.danger
                                      : stats.monthlyExpense.trendDirection ==
                                              'down'
                                          ? semantic.online
                                          : semantic.tertiaryText,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _MetricCard(
                              label: '折合月费（活跃）',
                              value:
                                  formatAmount(stats.recurringExpense.monthly),
                              hint:
                                  '年化 ${formatAmount(stats.recurringExpense.yearly)} · ${stats.recurringExpense.pricedCount} 项计价',
                              accent: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _StatPill(
                                label: '活跃订阅',
                                value: '${stats.activeSubscriptions.active}',
                                color: semantic.online,
                              ),
                              _StatPill(
                                label: '7 天内到期',
                                value:
                                    '${stats.activeSubscriptions.expiringSoon}',
                                color: semantic.amber,
                              ),
                              _StatPill(
                                label: '总订阅数',
                                value: '${stats.activeSubscriptions.total}',
                                color: semantic.secondaryText,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    _ExchangeRateBadge(meta: stats.exchangeRatesMeta),
                    const SizedBox(height: 16),
                    if (isWide && categoryCard != null && typeCard != null) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _SectionLabel('年度分类支出占比'),
                                categoryCard,
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _SectionLabel('按类型支出分布'),
                                typeCard,
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ] else ...[
                      if (categoryCard != null) ...[
                        _SectionLabel('年度分类支出占比'),
                        categoryCard,
                        const SizedBox(height: 16),
                      ],
                      if (typeCard != null) ...[
                        _SectionLabel('按类型支出分布'),
                        typeCard,
                        const SizedBox(height: 16),
                      ],
                    ],
                    if (isWide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _SectionLabel(
                                  '未来 7 天待续 (${stats.upcomingRenewals.length})',
                                ),
                                Card(
                                  child: _buildTimelineList(
                                    items: stats.upcomingRenewals,
                                    emptyText: '未来 7 天内暂无待续费订阅',
                                    timezone: stats.timezone,
                                    isUpcoming: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _SectionLabel(
                                  '过去 7 天已付 (${stats.recentPayments.length})',
                                ),
                                Card(
                                  child: _buildTimelineList(
                                    items: stats.recentPayments,
                                    emptyText: '过去 7 天内暂无支付记录',
                                    timezone: stats.timezone,
                                    isUpcoming: false,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    else ...[
                      _SectionLabel('近 7 天动态'),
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
                      Card(
                        child: _timelineTab == 0
                            ? _buildTimelineList(
                                items: stats.upcomingRenewals,
                                emptyText: '未来 7 天内暂无待续费订阅',
                                timezone: stats.timezone,
                                isUpcoming: true,
                              )
                            : _buildTimelineList(
                                items: stats.recentPayments,
                                emptyText: '过去 7 天内暂无支付记录',
                                timezone: stats.timezone,
                                isUpcoming: false,
                              ),
                      ),
                    ],
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTimelineList({
    required List<Map<String, dynamic>> items,
    required String emptyText,
    required String timezone,
    required bool isUpcoming,
  }) {
    final semantic = context.semantic;
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          emptyText,
          textAlign: TextAlign.center,
          style: TextStyle(color: semantic.tertiaryText, fontSize: 13),
        ),
      );
    }

    return Column(
      children: items.asMap().entries.map((entry) {
        final idx = entry.key;
        final item = entry.value;
        final name = item['name'] as String? ?? '-';
        final currency = (item['currency'] as String? ?? 'CNY').toUpperCase();
        final amount = (item['amount'] as num?)?.toDouble() ?? 0;
        final amountCNY = (item['amountCNY'] as num?)?.toDouble();

        final subtitle = isUpcoming
            ? formatExpiryCountdown((item['daysUntilRenewal'] as num?)?.toInt() ?? 0)
            : (() {
                final rawDate = item['paymentDate'] as String?;
                final dt = rawDate != null ? DateTime.tryParse(rawDate)?.toUtc() : null;
                final dateStr = dt != null ? formatDateInTimezone(dt, timezone) : '-';
                final note = item['note'] as String? ?? '';
                return note.isNotEmpty ? '$dateStr · $note' : dateStr;
              })();

        final primaryAmt = formatAmount(amount, currency: currency);
        final cnyHint = (currency != 'CNY' && amountCNY != null && amountCNY > 0)
            ? '≈ ${formatAmount(amountCNY, currency: 'CNY')}'
            : null;

        return Column(
          children: [
            if (idx > 0) Divider(height: 1, color: semantic.border),
            ListTile(
              onTap: () => _openByName(name),
              title: Text(
                name,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                subtitle,
                style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    primaryAmt,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (cnyHint != null)
                    Text(
                      cnyHint,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: semantic.tertiaryText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      }).toList(),
    );
  }

  String? _formatTrend(MonthlyExpense m) {
    if (m.trend <= 0 || m.trendDirection == 'flat') return null;
    final arrow = m.trendDirection == 'up' ? '↑' : '↓';
    return '$arrow ${m.trend.round()}%';
  }
}

class _SchedulerBanner extends StatelessWidget {
  const _SchedulerBanner({required this.status, required this.onTap});

  final Map<String, dynamic> status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final sent = status['sent'] == true;
    final checked = status['checkedSubscriptions'] ?? status['checkedCount'] ?? 0;
    final matched = status['expiringMatched'] ?? status['matchedCount'] ?? 0;
    final rawTime = status['lastRunAt'] as String?;
    final tz = status['timezone'] as String? ?? 'Asia/Shanghai';
    final dt = rawTime != null ? DateTime.tryParse(rawTime)?.toUtc() : null;
    final timeStr = dt != null
        ? (() {
            final l = dateInTimezone(dt, tz);
            return '${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')} '
                '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
          })()
        : '-';

    return LiquidGlassSurface(
      borderRadius: 20,
      showShadow: false,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  sent ? Icons.mark_email_read_outlined : Icons.schedule_rounded,
                  size: 18,
                  color: sent ? semantic.online : semantic.tertiaryText,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '调度器最近运行 $timeStr · 检查 $checked 项 · 命中 $matched 项',
                    style:
                        TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: semantic.tertiaryText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExchangeRateBadge extends StatelessWidget {
  const _ExchangeRateBadge({required this.meta});

  final ExchangeRatesMeta meta;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final (label, color) = switch (meta.source) {
      'live' => ('实时汇率', semantic.online),
      'cache' => ('缓存汇率', semantic.online),
      'stale-cache' => ('过期缓存', semantic.amber),
      _ => ('内置兜底', semantic.amber),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.currency_exchange_rounded, size: 17, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${meta.provider ?? meta.source}'
                '${meta.date != null ? ' · ${meta.date}' : ''}',
                style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PieCenterSummary extends StatelessWidget {
  const _PieCenterSummary({required this.slice});

  final ExpenseSlice slice;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          slice.label,
          style: TextStyle(fontSize: 11.5, color: semantic.tertiaryText),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          formatAmount(slice.amount),
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        Text(
          '${slice.percentage}%',
          style: TextStyle(fontSize: 11, color: semantic.secondaryText),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: context.semantic.tertiaryText,
        ),
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.hint,
    this.accent,
    this.trendText,
    this.trendColor,
  });

  final String label;
  final String value;
  final String hint;
  final Color? accent;
  final String? trendText;
  final Color? trendColor;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 11.5, color: semantic.tertiaryText),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (trendText != null && trendColor != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: trendColor!.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      trendText!,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: trendColor,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hint,
              style: TextStyle(fontSize: 11.5, color: semantic.secondaryText),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
        ),
      ],
    );
  }
}
