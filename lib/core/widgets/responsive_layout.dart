import 'package:material_ui/material_ui.dart';

import 'adaptive_page_scaffold.dart';

enum AppLayoutClass { compact, medium, expanded }

/// 窗口宽高共同决策是否切换到侧栏（宽 >= 720 且 高 >= 600，防止横屏手机误进侧栏）。
bool useRailFor(Size window) => window.width >= 720 && window.height >= 600;

/// 基于扣除侧栏与安全区后的实际内容宽度决定是否开启主从双栏。
bool useDetailPaneFor(double contentWidth) => contentWidth >= 880;

/// 计算侧栏宽度：若 196dp 展开态会把双栏内容挤到 880dp 以下，则自动折叠为 80dp。
double railWidthFor({
  required Size window,
  bool preferDetailPane = false,
  double horizontalInsets = 20,
}) {
  if (!useRailFor(window)) return 0;
  if (window.width < 1080) return 80;
  if (preferDetailPane) {
    final availWithExpanded = window.width - 196 - horizontalInsets;
    final availWithCompact = window.width - 80 - horizontalInsets;
    if (!useDetailPaneFor(availWithExpanded) &&
        useDetailPaneFor(availWithCompact)) {
      return 80;
    }
  }
  return 196;
}

/// 响应式断点（覆盖手机 / 矮横屏手机 / 平板竖屏 & 折叠屏 / 平板横屏 & iPad Pro）。
extension AppResponsiveX on BuildContext {
  Size get windowSize => MediaQuery.sizeOf(this);
  double get screenWidth => windowSize.width;
  double get screenHeight => windowSize.height;

  AppLayoutClass get layoutClass {
    final w = screenWidth;
    if (!useRailFor(windowSize)) return AppLayoutClass.compact;
    if (w >= 1080) return AppLayoutClass.expanded;
    return AppLayoutClass.medium;
  }

  /// 平板及宽屏切换到左侧悬浮 Side Rail，矮横屏手机保持紧凑底栏。
  bool get useSideRail => useRailFor(windowSize);

  /// 矮横屏手机（如 844×390）。
  bool get isCompactLandscape => screenWidth >= 600 && screenHeight < 600;

  /// 超宽横屏展开带文字的 Side Rail。
  bool get isExpandedRail => railWidthFor(window: windowSize) >= 196;

  /// 双栏内容断点。
  bool get isWideTwoColumn => useDetailPaneFor(screenWidth);

  /// 页面底部留白（优先消费 [ShellLayoutScope] 统一计算结果，避免重复补偿）。
  double get contentBottomPadding =>
      ShellLayoutScope.maybeOf(this)?.contentBottomPadding ??
      (useSideRail ? 24.0 : 92.0);

  /// 页面水平内边距（手机 16、中宽 22、宽屏 28）。
  double get contentHorizontalPadding =>
      screenWidth >= 1080 ? 28.0 : (screenWidth >= 720 ? 22.0 : 16.0);
}

/// 居中限宽容器，避免平板大屏上文字与卡片被过度拉长。
class AdaptiveContentFrame extends StatelessWidget {
  const AdaptiveContentFrame({
    super.key,
    required this.child,
    this.maxWidth = 1120,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
