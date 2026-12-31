import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/currency_format.dart';
import '../../../core/domain/date_utils.dart';
import '../../../core/domain/lunar.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/surface_policy.dart';
import '../../../core/widgets/glass_action.dart';
import '../../auth/auth_controller.dart';
import '../icon_sync_store.dart';
import '../subscription_list_model.dart';
import 'subscription_icon_badge.dart';

/// Miuix 实色订阅行（最小高 68dp，无模糊，保留无障碍操作按钮替代滑动手势）。
class SubscriptionRow extends ConsumerWidget {
  const SubscriptionRow({
    super.key,
    required this.item,
    required this.timezone,
    required this.showLunar,
    required this.onTap,
    required this.onMoreActions,
    this.selected = false,
  });

  final SubscriptionListItem item;
  final String timezone;
  final bool showLunar;
  final VoidCallback onTap;
  final VoidCallback onMoreActions;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(iconRevisionTickProvider);
    final serverId = ref.watch(
      authControllerProvider.select((s) => s.activeProfile?.id),
    );
    final resolvedIcon =
        ref.read(iconSyncStoreProvider).resolveFor(serverId, item.subscription);
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final sub = item.subscription;
    final days = item.daysLeft;

    final (badgeColor, badgeBg, statusText) = !sub.isActive
        ? (semantic.tertiaryText, semantic.fill2, '已停用')
        : sub.isLifetime
            ? (semantic.online, semantic.onlineSoft, '永久有效')
            : sub.isUnknownMode
                ? (semantic.tertiaryText, semantic.fill2, '暂不支持')
                : days == null
                    ? (semantic.tertiaryText, semantic.fill2, '日期无效')
                    : days < 0
                        ? (
                            semantic.danger,
                            semantic.dangerSoft,
                            formatExpiryCountdown(days),
                          )
                        : days <= 7
                            ? (
                                semantic.amber,
                                semantic.amberSoft,
                                formatExpiryCountdown(days),
                              )
                            : (
                                semantic.online,
                                semantic.onlineSoft,
                                formatExpiryCountdown(days),
                              );

    final exp = sub.parsedExpiryDate;
    final expText = sub.isLifetime
        ? (sub.startDate != null && sub.startDate!.isNotEmpty
            ? '购于 ${sub.startDate!.split('T').first}'
            : '永久买断')
        : (exp != null ? formatDateInTimezone(exp, timezone) : '无日期');
    String? lunarText;
    if (showLunar && !sub.isLifetime && exp != null) {
      final local = dateInTimezone(exp, timezone);
      final l = LunarCalendar.solar2lunar(local.year, local.month, local.day);
      lunarText = l != null ? '${l.monthStr}${l.dayStr}' : null;
    }

    final amountText = sub.amount != null
        ? formatAmount(sub.amount, currency: sub.currency)
        : '未定价';
    final subMeta = [
      if (sub.category.trim().isNotEmpty) sub.category.trim(),
      sub.periodLabel,
      if (sub.subscriptionMode == 'reset') '重置',
      if (sub.isOnce) '一次性',
    ].join(' · ');

    final bgColor = selected
        ? theme.colorScheme.primary.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.16 : 0.08,
          )
        : semantic.cardSurface;
    final borderColor =
        selected ? theme.colorScheme.primary.withValues(alpha: 0.45) : semantic.border;

    final largeText = MediaQuery.textScalerOf(context).scale(14) >= 21;

    final amountAndStatus = [
      Text(
        amountText,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: sub.amount == null
              ? semantic.tertiaryText
              : theme.colorScheme.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 7,
          vertical: 2,
        ),
        decoration: BoxDecoration(
          color: badgeBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          statusText,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: badgeColor,
          ),
        ),
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(SurfacePolicy.groupRadius),
        border: Border.all(color: borderColor, width: selected ? 1.1 : 0.7),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMoreActions,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: SurfacePolicy.minSubscriptionRowHeight,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compactLayout = largeText || constraints.maxWidth < 300;
                return Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                  child: Row(
                    children: [
                      SubscriptionIconBadge(
                        resolved: resolvedIcon,
                        size: 40,
                        dimmed: !sub.isActive,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sub.name,
                              maxLines: compactLayout ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              [
                                if (subMeta.isNotEmpty) subMeta,
                                expText,
                                ?lunarText,
                              ].join(' · '),
                              maxLines: compactLayout ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: semantic.secondaryText,
                              ),
                            ),
                            if (compactLayout) ...[
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: amountAndStatus,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!compactLayout) ...[
                        const SizedBox(width: 8),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            amountAndStatus[0],
                            const SizedBox(height: 4),
                            amountAndStatus[1],
                          ],
                        ),
                      ],
                      const SizedBox(width: 8),
                      GlassIconButton.subtleRow(
                        tooltip: '${sub.name} 更多操作',
                        onPressed: onMoreActions,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
