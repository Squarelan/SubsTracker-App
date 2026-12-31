import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/surface_policy.dart';
import 'liquid_glass.dart';

/// Miuix / HyperOS 风格实色分组容器：
/// - 分组标题置于卡片外部，辅助说明置于底部；
/// - 组内采用高对比度实色表面（圆角 20dp）与文字起点对齐分割线；
/// - 不直接依赖任何 API 或业务状态。
class SectionGroup extends StatelessWidget {
  const SectionGroup({
    super.key,
    this.title,
    required this.children,
    this.hint,
    this.margin,
    this.padding = EdgeInsets.zero,
    this.dividerIndent = 16.0,
    this.trailing,
  });

  final String? title;
  final List<Widget> children;
  final String? hint;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry padding;
  final double dividerIndent;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(
          Divider(
            height: 1,
            thickness: 0.6,
            indent: dividerIndent,
            endIndent: 0,
            color: semantic.border,
          ),
        );
      }
      items.add(children[i]);
    }

    final card = Container(
      decoration: BoxDecoration(
        color: semantic.cardSurface,
        borderRadius: BorderRadius.circular(SurfacePolicy.groupRadius),
        border: Border.all(color: semantic.border, width: 0.7),
      ),
      clipBehavior: Clip.antiAlias,
      child: GlassOpaqueBackdropScope(
        opaqueBackdrop: true,
        child: Material(
          color: Colors.transparent,
          child: Padding(
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: items,
            ),
          ),
        ),
      ),
    );

    return Padding(
      padding: margin ?? EdgeInsets.zero,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null || trailing != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Row(
                children: [
                  if (title != null)
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title!,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.1,
                            color: semantic.secondaryText,
                          ),
                        ),
                      ),
                    ),
                  ?trailing,
                ],
              ),
            ),
          card,
          if (hint != null && hint!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 0),
              child: Text(
                hint!,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: semantic.tertiaryText,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 分组行左侧统一圆角图标徽章（12dp 圆角）。
class SectionLeadingBadge extends StatelessWidget {
  const SectionLeadingBadge({
    super.key,
    required this.icon,
    this.color,
    this.backgroundColor,
    this.size = 34,
    this.iconSize = 19,
  });

  final IconData icon;
  final Color? color;
  final Color? backgroundColor;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final fg = color ?? primary;
    final bg = backgroundColor ?? fg.withValues(alpha: 0.12);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(SurfacePolicy.iconBadgeRadius),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: iconSize, color: fg),
    );
  }
}

/// Miuix 标准设置/详情行（最小高度 56dp，支持完整无障碍触控热区）。
class SectionRow extends StatelessWidget {
  const SectionRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.titleColor,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final effectiveTitleColor = !enabled
        ? semantic.tertiaryText
        : (titleColor ?? theme.colorScheme.onSurface);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SurfacePolicy.minRowHeight),
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DefaultTextStyle.merge(
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: effectiveTitleColor,
                      ),
                      child: title,
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      DefaultTextStyle.merge(
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: semantic.secondaryText,
                        ),
                        child: subtitle!,
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 10),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
