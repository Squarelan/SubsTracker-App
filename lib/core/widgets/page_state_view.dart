import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/surface_policy.dart';

/// 全局统一页面状态展示（加载骨架 / 空态 / 错误 / 离线提示 / 部分同步提示）。
class PageStateView extends StatelessWidget {
  const PageStateView({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final String? description;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final Color? iconColor;

  factory PageStateView.empty({
    Key? key,
    IconData icon = Icons.layers_outlined,
    required String title,
    String? description,
    String? actionLabel,
    VoidCallback? onAction,
  }) =>
      PageStateView(
        key: key,
        icon: icon,
        title: title,
        description: description,
        actionLabel: actionLabel,
        onAction: onAction,
      );

  factory PageStateView.error({
    Key? key,
    IconData icon = Icons.cloud_off_rounded,
    required String title,
    String? description,
    String actionLabel = '重试',
    VoidCallback? onAction,
    String? secondaryLabel,
    VoidCallback? onSecondary,
  }) =>
      PageStateView(
        key: key,
        icon: icon,
        title: title,
        description: description,
        actionLabel: actionLabel,
        onAction: onAction,
        secondaryLabel: secondaryLabel,
        onSecondary: onSecondary,
      );

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final resolvedIconColor = iconColor ?? semantic.tertiaryText;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: resolvedIconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 30, color: resolvedIconColor),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (description != null && description!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  description!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: semantic.secondaryText,
                  ),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ],
              if (secondaryLabel != null && onSecondary != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onSecondary,
                  child: Text(secondaryLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 轻量骨架占位列表（初次加载避免闪现假金额 `¥0`）。
class PageSkeletonList extends StatelessWidget {
  const PageSkeletonList({
    super.key,
    this.itemCount = 5,
    this.itemHeight = 76,
    this.padding = const EdgeInsets.all(16),
  });

  final int itemCount;
  final double itemHeight;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      padding: padding,
      itemCount: itemCount,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, _) => Container(
        height: itemHeight,
        decoration: BoxDecoration(
          color: semantic.cardSurface,
          borderRadius: BorderRadius.circular(SurfacePolicy.groupRadius),
          border: Border.all(color: semantic.border, width: 0.6),
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: semantic.fill2,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 140,
                    height: 13,
                    decoration: BoxDecoration(
                      color: semantic.fill2,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 96,
                    height: 11,
                    decoration: BoxDecoration(
                      color: semantic.fill1,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 60,
              height: 14,
              decoration: BoxDecoration(
                color: semantic.fill2,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 统一状态横幅（离线 / 部分同步失败）。
class PageStatusBanner extends StatelessWidget {
  const PageStatusBanner({
    super.key,
    required this.icon,
    required this.message,
    required this.color,
    required this.backgroundColor,
    this.actionLabel,
    this.onAction,
    this.margin,
  });

  final IconData icon;
  final String message;
  final Color color;
  final Color backgroundColor;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry? margin;

  factory PageStatusBanner.offline(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
    EdgeInsetsGeometry? margin,
  }) {
    final semantic = context.semantic;
    return PageStatusBanner(
      icon: Icons.cloud_off_rounded,
      message: message,
      color: semantic.amber,
      backgroundColor: semantic.amberSoft,
      actionLabel: actionLabel,
      onAction: onAction,
      margin: margin,
    );
  }

  factory PageStatusBanner.warning(
    BuildContext context, {
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
    EdgeInsetsGeometry? margin,
  }) {
    final semantic = context.semantic;
    return PageStatusBanner(
      icon: Icons.info_outline_rounded,
      message: message,
      color: semantic.amber,
      backgroundColor: semantic.amberSoft,
      actionLabel: actionLabel,
      onAction: onAction,
      margin: margin,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12.5, height: 1.35, color: color),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: color,
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}
