import 'package:material_ui/material_ui.dart';

enum AppLayoutClass { compact, medium, expanded }

/// 响应式断点（覆盖手机 / 平板竖屏 & 折叠屏 / 平板横屏 & iPad Pro）。
extension AppResponsiveX on BuildContext {
  double get screenWidth => MediaQuery.sizeOf(this).width;

  AppLayoutClass get layoutClass {
    final w = screenWidth;
    if (w >= 1080) return AppLayoutClass.expanded;
    if (w >= 720) return AppLayoutClass.medium;
    return AppLayoutClass.compact;
  }

  /// 平板及宽屏切换到左侧悬浮液态玻璃 Side Rail，隐藏底部胶囊栏。
  bool get useSideRail => screenWidth >= 720;

  /// 超宽横屏展开带文字的 Side Rail。
  bool get isExpandedRail => screenWidth >= 1080;

  /// 双栏内容断点。
  bool get isWideTwoColumn => screenWidth >= 880;

  /// 页面底部留白（手机需避开悬浮底栏，平板只需常规边距）。
  double get contentBottomPadding => useSideRail ? 36.0 : 116.0;

  /// 页面水平内边距。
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
