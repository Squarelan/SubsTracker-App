import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// Miuix 风格折叠头部 Sliver：
/// - 同一滚动容器驱动大标题（30sp）与紧凑标题（20sp）连续联动；
/// - 副标题与展开态底部区域（如搜索入口）随上滑淡出并同步退出点击区与读屏顺序；
/// - 紧凑态徽章与紧凑态操作（如搜索图标）随上滑淡入，主操作始终保持 ≥48dp 可点击热区；
/// - `forceCompact` 为 true 时（如矮横屏）直接以紧凑形态呈现。
class MiuixCollapsingHeaderSliver extends StatelessWidget {
  const MiuixCollapsingHeaderSliver({
    super.key,
    required this.title,
    this.subtitle,
    this.compactBadge,
    this.leading,
    this.actions = const [],
    this.compactOnlyActions = const [],
    this.expandedBottom,
    this.expandedBottomHeight = 56.0,
    this.horizontalPadding = 16.0,
    this.forceCompact = false,
    this.actionsReservedWidth,
  });

  final String title;
  final String? subtitle;
  final Widget? compactBadge;
  final Widget? leading;
  final List<Widget> actions;
  final List<Widget> compactOnlyActions;
  final Widget? expandedBottom;
  final double expandedBottomHeight;
  final double horizontalPadding;
  final bool forceCompact;
  final double? actionsReservedWidth;

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final hasSubtitle = subtitle != null && subtitle!.trim().isNotEmpty;
    final hasExpandedBottom = expandedBottom != null;
    final semantic = context.semantic;
    final theme = Theme.of(context);

    return SliverPersistentHeader(
      pinned: true,
      delegate: _MiuixHeaderDelegate(
        title: title,
        subtitle: hasSubtitle ? subtitle!.trim() : null,
        compactBadge: compactBadge,
        leading: leading,
        actions: actions,
        compactOnlyActions: compactOnlyActions,
        expandedBottom: expandedBottom,
        expandedBottomHeight: hasExpandedBottom ? expandedBottomHeight : 0.0,
        horizontalPadding: horizontalPadding,
        topPadding: topPadding,
        forceCompact: forceCompact,
        actionsReservedWidth: actionsReservedWidth,
        backgroundColor: theme.scaffoldBackgroundColor,
        titleColor: theme.colorScheme.onSurface,
        subtitleColor: semantic.tertiaryText,
        dividerColor: semantic.border,
      ),
    );
  }
}

class _MiuixHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _MiuixHeaderDelegate({
    required this.title,
    required this.subtitle,
    required this.compactBadge,
    required this.leading,
    required this.actions,
    required this.compactOnlyActions,
    required this.expandedBottom,
    required this.expandedBottomHeight,
    required this.horizontalPadding,
    required this.topPadding,
    required this.forceCompact,
    required this.actionsReservedWidth,
    required this.backgroundColor,
    required this.titleColor,
    required this.subtitleColor,
    required this.dividerColor,
  });

  static const double _toolbarHeight = 56.0;

  final String title;
  final String? subtitle;
  final Widget? compactBadge;
  final Widget? leading;
  final List<Widget> actions;
  final List<Widget> compactOnlyActions;
  final Widget? expandedBottom;
  final double expandedBottomHeight;
  final double horizontalPadding;
  final double topPadding;
  final bool forceCompact;
  final double? actionsReservedWidth;
  final Color backgroundColor;
  final Color titleColor;
  final Color subtitleColor;
  final Color dividerColor;

  double get _expandedTitleExtra => 40.0 + (subtitle != null ? 22.0 : 0.0);

  @override
  double get minExtent => topPadding + _toolbarHeight;

  @override
  double get maxExtent => forceCompact
      ? minExtent
      : minExtent + _expandedTitleExtra + expandedBottomHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final range = maxExtent - minExtent;
    final t = range > 0 ? (shrinkOffset / range).clamp(0.0, 1.0) : 1.0;

    final subtitleOpacity =
        forceCompact ? 0.0 : (1.0 - (t / 0.45)).clamp(0.0, 1.0);
    final bottomOpacity =
        forceCompact ? 0.0 : (1.0 - (t / 0.7)).clamp(0.0, 1.0);
    final compactOpacity =
        forceCompact ? 1.0 : ((t - 0.55) / 0.45).clamp(0.0, 1.0);
    final titleFontSize = forceCompact ? 20.0 : lerpDouble(30.0, 20.0, t)!;
    final titleTop = forceCompact
        ? topPadding + 14.0
        : lerpDouble(topPadding + 48.0, topPadding + 14.0, t)!;
    final showDivider = forceCompact || t > 0.75 || overlapsContent;
    final dividerOpacity = forceCompact
        ? (overlapsContent ? 1.0 : 0.65)
        : ((t - 0.7) / 0.3).clamp(0.0, 1.0);

    final effectiveBottomHeight = forceCompact
        ? 0.0
        : (expandedBottomHeight * (1.0 - t)).clamp(0.0, expandedBottomHeight);

    final leadingReserve = leading != null ? 48.0 : 0.0;
    final subtitleInteractive = subtitleOpacity >= 0.05;
    final bottomInteractive = bottomOpacity >= 0.05;
    final compactInteractive = compactOpacity >= 0.05;

    return SizedBox(
      height: (maxExtent - shrinkOffset).clamp(minExtent, maxExtent),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: backgroundColor,
          border: showDivider
              ? Border(
                  bottom: BorderSide(
                    color: dividerColor.withValues(alpha: dividerOpacity),
                    width: 0.7,
                  ),
                )
              : null,
        ),
        child: GlassOpaqueBackdropScope(
          opaqueBackdrop: true,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
            // 顶部工具栏（左侧可选返回 + 右侧操作按钮始终固定可点）
            Positioned(
              top: topPadding,
              left: 0,
              right: 0,
              height: _toolbarHeight,
              child: Padding(
                padding: EdgeInsets.only(
                  left: leading != null ? 4 : horizontalPadding,
                  right: (horizontalPadding - 8).clamp(4.0, 16.0),
                ),
                child: Row(
                  children: [
                    ?leading,
                    const Spacer(),
                    if (compactOnlyActions.isNotEmpty)
                      ExcludeSemantics(
                        excluding: !compactInteractive,
                        child: IgnorePointer(
                          ignoring: !compactInteractive,
                          child: Opacity(
                            opacity: compactOpacity,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: compactOnlyActions,
                            ),
                          ),
                        ),
                      ),
                    ...actions,
                  ],
                ),
              ),
            ),

            // 连续缩放的主标题 + 紧凑态徽章
            Positioned(
              top: titleTop,
              left: horizontalPadding + (t * leadingReserve),
              right: horizontalPadding +
                  (actionsReservedWidth ??
                      ((actions.length * 48.0) +
                          (compactInteractive
                              ? compactOnlyActions.length * 48.0
                              : 0.0))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: titleFontSize,
                          fontWeight: t > 0.6 ? FontWeight.w700 : FontWeight.w800,
                          letterSpacing: lerpDouble(-0.6, -0.2, t),
                          height: 1.15,
                          color: titleColor,
                        ),
                      ),
                    ),
                  ),
                  if (compactBadge != null) ...[
                    const SizedBox(width: 8),
                    ExcludeSemantics(
                      excluding: !compactInteractive,
                      child: IgnorePointer(
                        ignoring: !compactInteractive,
                        child: Opacity(
                          opacity: compactOpacity,
                          child: compactBadge!,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // 展开态副标题（上滑淡出并退出点击与读屏树）
            if (subtitle != null)
              Positioned(
                top: titleTop + titleFontSize * 1.18 + 2.0,
                left: horizontalPadding,
                right: horizontalPadding,
                child: ExcludeSemantics(
                  excluding: !subtitleInteractive,
                  child: IgnorePointer(
                    ignoring: !subtitleInteractive,
                    child: Opacity(
                      opacity: subtitleOpacity,
                      child: Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: subtitleColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // 展开态底部区域（如搜索入口，随上滑收缩、淡出并退出交互与读屏）
            if (expandedBottom != null && effectiveBottomHeight > 0.5)
              Positioned(
                left: horizontalPadding,
                right: horizontalPadding,
                bottom: 6.0 * (1.0 - t),
                height: effectiveBottomHeight.clamp(0.0, expandedBottomHeight),
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: 0,
                    maxHeight: expandedBottomHeight,
                    child: ExcludeSemantics(
                      excluding: !bottomInteractive,
                      child: IgnorePointer(
                        ignoring: !bottomInteractive,
                        child: Opacity(
                          opacity: bottomOpacity,
                          child: expandedBottom!,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _MiuixHeaderDelegate oldDelegate) {
    return title != oldDelegate.title ||
        subtitle != oldDelegate.subtitle ||
        compactBadge != oldDelegate.compactBadge ||
        leading != oldDelegate.leading ||
        actions != oldDelegate.actions ||
        compactOnlyActions != oldDelegate.compactOnlyActions ||
        expandedBottom != oldDelegate.expandedBottom ||
        expandedBottomHeight != oldDelegate.expandedBottomHeight ||
        horizontalPadding != oldDelegate.horizontalPadding ||
        topPadding != oldDelegate.topPadding ||
        forceCompact != oldDelegate.forceCompact ||
        actionsReservedWidth != oldDelegate.actionsReservedWidth ||
        backgroundColor != oldDelegate.backgroundColor ||
        titleColor != oldDelegate.titleColor ||
        subtitleColor != oldDelegate.subtitleColor ||
        dividerColor != oldDelegate.dividerColor;
  }
}
