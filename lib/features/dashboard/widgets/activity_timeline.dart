import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/currency_format.dart';
import '../../../core/domain/dashboard_dates.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/section_group.dart';
import '../../../data/models/dashboard_stats.dart';
import '../../../data/models/subscription.dart';

const List<Color> kDashboardChartPalette = [
  Color(0xFF3B82F6),
  Color(0xFF10B981),
  Color(0xFFF59E0B),
  Color(0xFF06B6D4),
  Color(0xFF8B5CF6),
  Color(0xFFEF4444),
  Color(0xFFEC4899),
  Color(0xFF64748B),
];

/// 计算安全的百分比字符串，避免零总额产生 NaN。
String safePercentageLabel(double amount, double total, int fallbackPercent) {
  if (total <= 0 || total.isNaN || !total.isFinite) {
    return fallbackPercent > 0 ? '$fallbackPercent%' : '0%';
  }
  final pct = (amount / total * 100).round().clamp(0, 100);
  return '$pct%';
}

/// X11：交互式分类饼图与图例（点图例高亮，再点恢复，零总额无 NaN）。
class CategoryPieSection extends StatefulWidget {
  const CategoryPieSection({super.key, required this.slices});

  final List<ExpenseSlice> slices;

  @override
  State<CategoryPieSection> createState() => _CategoryPieSectionState();
}

class _CategoryPieSectionState extends State<CategoryPieSection> {
  int _selectedIndex = -1;

  void _toggleIndex(int idx) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedIndex = (_selectedIndex == idx) ? -1 : idx;
    });
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final slices = widget.slices;
    final total = slices.fold<double>(0, (s, e) => s + (e.amount > 0 ? e.amount : 0));
    final activeIdx =
        (_selectedIndex >= 0 && _selectedIndex < slices.length) ? _selectedIndex : 0;

    return SectionGroup(
      title: '年度分类支出占比',
      children: [
        if (slices.isEmpty || total <= 0)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '暂无分类消费数据',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: semantic.tertiaryText),
            ),
          )
        else
          Padding(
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
                              final idx =
                                  response!.touchedSection!.touchedSectionIndex;
                              if (idx >= 0 && idx < slices.length) {
                                _toggleIndex(idx);
                              }
                            },
                          ),
                          sections: slices.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final item = entry.value;
                            final isSelected = idx == _selectedIndex;
                            final isDimmed = _selectedIndex >= 0 && !isSelected;
                            final baseColor = kDashboardChartPalette[
                                idx % kDashboardChartPalette.length];
                            final pctLabel = safePercentageLabel(
                              item.amount,
                              total,
                              item.percentage,
                            );
                            return PieChartSectionData(
                              value: item.amount <= 0 ? 0.01 : item.amount,
                              title: item.percentage >= 8 ? pctLabel : '',
                              radius: isSelected ? 42 : 34,
                              color: isDimmed
                                  ? baseColor.withValues(alpha: 0.35)
                                  : baseColor,
                              titleStyle: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            slices[activeIdx].label,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: semantic.tertiaryText,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatAmount(slices[activeIdx].amount),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            safePercentageLabel(
                              slices[activeIdx].amount,
                              total,
                              slices[activeIdx].percentage,
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              color: semantic.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: slices.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    final isSelected = idx == _selectedIndex;
                    final color = kDashboardChartPalette[
                        idx % kDashboardChartPalette.length];
                    final pctLabel = safePercentageLabel(
                      item.amount,
                      total,
                      item.percentage,
                    );
                    return Semantics(
                      button: true,
                      selected: isSelected,
                      label: '${item.label} ${formatAmount(item.amount)} 占比 $pctLabel',
                      child: InkWell(
                        key: Key('pie_legend_$idx'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _toggleIndex(idx),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? color.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            border: isSelected
                                ? Border.all(color: color.withValues(alpha: 0.5))
                                : null,
                          ),
                          child: Row(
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
                                '${item.label} ${formatAmount(item.amount)} ($pctLabel)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: isSelected
                                      ? color
                                      : semantic.secondaryText,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// X11：按类型支出分布柱状条（带文字值，读屏友好）。
class TypeDistributionSection extends StatelessWidget {
  const TypeDistributionSection({super.key, required this.slices});

  final List<ExpenseSlice> slices;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final total = slices.fold<double>(0, (s, e) => s + (e.amount > 0 ? e.amount : 0));

    return SectionGroup(
      title: '按类型支出分布',
      children: [
        if (slices.isEmpty || total <= 0)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '暂无类型支出数据',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: semantic.tertiaryText),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: slices.asMap().entries.map((entry) {
                final idx = entry.key;
                final slice = entry.value;
                final color = kDashboardChartPalette[
                    idx % kDashboardChartPalette.length];
                final ratio = total > 0 ? (slice.amount / total).clamp(0.0, 1.0) : 0.0;
                final pctLabel =
                    safePercentageLabel(slice.amount, total, slice.percentage);
                return Padding(
                  padding: EdgeInsets.only(top: idx == 0 ? 0 : 12),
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
                            '${formatAmount(slice.amount)} · $pctLabel',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: semantic.secondaryText,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 6,
                          value: ratio,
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
      ],
    );
  }
}

/// X11：近 7 天待续 / 已付动态时间线。
class ActivityTimelineList extends StatelessWidget {
  const ActivityTimelineList({
    super.key,
    required this.items,
    required this.emptyText,
    required this.timezone,
    required this.isUpcoming,
    required this.onOpenItem,
    this.now,
    this.snapshotSavedAt,
    this.subscriptions = const [],
    this.onServerDaysMismatch,
  });

  final List<Map<String, dynamic>> items;
  final String emptyText;
  final String timezone;
  final bool isUpcoming;
  final ValueChanged<Map<String, dynamic>> onOpenItem;
  final DateTime? now;
  final DateTime? snapshotSavedAt;
  final List<Subscription> subscriptions;
  final VoidCallback? onServerDaysMismatch;

  @override
  Widget build(BuildContext context) {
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

    final effectiveNow = now ?? DateTime.now().toUtc();
    final snapshotFreshSameDay = snapshotSavedAt == null ||
        isSameCalendarDayInTimezone(snapshotSavedAt!, effectiveNow, timezone);
    var reportedMismatch = false;

    return Column(
      children: items.asMap().entries.map((entry) {
        final idx = entry.key;
        final item = entry.value;

        final String name;
        final String subtitle;
        final String currency;
        final double? amount;
        final double? amountCNY;
        final DashboardPriceState? priceState;
        final String? subscriptionId;
        final bool isPurgedReadOnly;

        if (isUpcoming) {
          final parsed = DashboardUpcomingEntry.fromJson(item);
          final resolved = resolveUpcomingDisplay(
            parsed,
            timezone: timezone,
            now: effectiveNow,
            snapshotFreshSameDay: snapshotFreshSameDay,
          );
          if (resolved.dateDisagreesWithServer && !reportedMismatch) {
            reportedMismatch = true;
            onServerDaysMismatch?.call();
          }
          name = parsed.name;
          subtitle = parsed.isOnce
              ? '${resolved.subtitle} · 一次性'
              : resolved.subtitle;
          currency = parsed.currency;
          amount = parsed.amount;
          amountCNY = parsed.amountCNY;
          priceState = parsed.priceState;
          subscriptionId = parsed.subscriptionId;
          isPurgedReadOnly = false;
        } else {
          final parsed = DashboardPaymentEntry.fromJson(item);
          name = parsed.name;
          final baseSubtitle = formatPaymentSubtitle(parsed, timezone: timezone);
          subtitle = parsed.subscriptionPurged
              ? '$baseSubtitle · 原订阅已清理'
              : baseSubtitle;
          currency = parsed.currency;
          amount = parsed.amount;
          amountCNY = parsed.amountCNY;
          priceState = parsed.priceState;
          subscriptionId = parsed.subscriptionId;
          isPurgedReadOnly = parsed.subscriptionPurged;
        }

        final match = subscriptions.isEmpty
            ? const SubscriptionNotFound()
            : resolveSubscriptionMatch(
                subscriptionId: subscriptionId,
                name: name,
                subscriptions: subscriptions,
              );
        final matchedSub =
            match is SubscriptionMatched ? match.subscription : null;

        final primaryAmt = formatDashboardPrice(
          priceState: priceState,
          amount: amount,
          currency: currency,
          matchedSubscription: matchedSub,
        );
        final cnyHint = (priceState != DashboardPriceState.unpriced &&
                currency != 'CNY' &&
                amountCNY != null &&
                amountCNY > 0)
            ? '≈ ${formatAmount(amountCNY, currency: 'CNY')}'
            : null;

        return ListTile(
          key: Key(
            isUpcoming
                ? 'dashboard_upcoming_row_$idx'
                : 'dashboard_payment_row_$idx',
          ),
          onTap: isPurgedReadOnly ? null : () => onOpenItem(item),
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
        );
      }).toList(),
    );
  }
}
