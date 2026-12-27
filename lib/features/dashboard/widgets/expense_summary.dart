import 'package:material_ui/material_ui.dart';

import '../../../core/domain/currency_format.dart';
import '../../../core/domain/date_utils.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../../../core/widgets/section_group.dart';
import '../../../data/models/dashboard_stats.dart';

/// 仪表盘顶部调度健康条。
class SchedulerHealthBanner extends StatelessWidget {
  const SchedulerHealthBanner({
    super.key,
    required this.status,
    required this.onTap,
  });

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
        : '暂无时间';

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
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: semantic.tertiaryText,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 汇率来源与新鲜度标识（live / cache / stale-cache / 内置兜底）。
class ExchangeRateBadge extends StatelessWidget {
  const ExchangeRateBadge({super.key, required this.meta});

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
    return SectionGroup(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.currency_exchange_rounded, size: 17, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${meta.provider ?? (meta.source.isNotEmpty ? meta.source : '暂无来源')}'
                  '${meta.date != null ? ' · ${meta.date}' : ''}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: semantic.secondaryText,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
      ],
    );
  }
}

/// 仪表盘核心费用概览：严格区分「本月实付」与「折合月费」，缺失值展示「暂无数据」。
class ExpenseSummarySection extends StatelessWidget {
  const ExpenseSummarySection({
    super.key,
    required this.stats,
    required this.isWide,
    this.onDrilldownDueSoon,
  });

  final DashboardStats stats;
  final bool isWide;
  final VoidCallback? onDrilldownDueSoon;

  String _formatOrEmpty(double? value) {
    if (value == null || value.isNaN || !value.isFinite) return '暂无数据';
    return formatAmount(value);
  }

  String? _formatTrend(MonthlyExpense m) {
    if (m.trend <= 0 || m.trend.isNaN || m.trendDirection == 'flat') {
      return null;
    }
    final arrow = m.trendDirection == 'up' ? '↑' : '↓';
    return '$arrow ${m.trend.round()}%';
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final primary = Theme.of(context).colorScheme.primary;
    final monthlyCard = _SummaryMetricCard(
      label: '本月实付（现金流）',
      value: _formatOrEmpty(stats.monthlyExpense.amount),
      hint:
          '本年实付 ${_formatOrEmpty(stats.yearlyExpense.amount)} · 月均 ${_formatOrEmpty(stats.yearlyExpense.monthlyAverage)}',
      trendText: _formatTrend(stats.monthlyExpense),
      trendColor: stats.monthlyExpense.trendDirection == 'up'
          ? semantic.danger
          : stats.monthlyExpense.trendDirection == 'down'
              ? semantic.online
              : semantic.tertiaryText,
    );
    final recurringCard = _SummaryMetricCard(
      label: '折合月费（活跃）',
      value: _formatOrEmpty(stats.recurringExpense.monthly),
      hint:
          '年化 ${_formatOrEmpty(stats.recurringExpense.yearly)} · ${stats.recurringExpense.pricedCount} 项计价',
      accent: primary,
    );
    final countsCard = Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _CountPill(
              label: '活跃订阅',
              value: '${stats.activeSubscriptions.active}',
              color: semantic.online,
            ),
            _CountPill(
              key: const Key('dashboard_due_soon_pill'),
              label: '7 天内到期',
              value: '${stats.activeSubscriptions.expiringSoon}',
              color: semantic.amber,
              onTap: onDrilldownDueSoon,
            ),
            _CountPill(
              label: '总订阅数',
              value: '${stats.activeSubscriptions.total}',
              color: semantic.secondaryText,
            ),
          ],
        ),
      ),
    );

    if (isWide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: monthlyCard),
            const SizedBox(width: 12),
            Expanded(child: recurringCard),
            const SizedBox(width: 12),
            Expanded(child: countsCard),
          ],
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: monthlyCard),
            const SizedBox(width: 10),
            Expanded(child: recurringCard),
          ],
        ),
        const SizedBox(height: 10),
        countsCard,
      ],
    );
  }
}

class _SummaryMetricCard extends StatelessWidget {
  const _SummaryMetricCard({
    required this.label,
    required this.value,
    required this.hint,
    this.trendText,
    this.trendColor,
    this.accent,
  });

  final String label;
  final String value;
  final String hint;
  final String? trendText;
  final Color? trendColor;
  final Color? accent;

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
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.tertiaryText,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (trendText != null)
                  Text(
                    trendText!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: trendColor ?? semantic.secondaryText,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hint,
              style: TextStyle(
                fontSize: 11.5,
                color: semantic.tertiaryText,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({
    super.key,
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
  });

  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  color: context.semantic.tertiaryText,
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 13,
                  color: color,
                ),
            ],
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return Semantics(
      button: true,
      label: '$label $value 项，点击筛选',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: body,
      ),
    );
  }
}
