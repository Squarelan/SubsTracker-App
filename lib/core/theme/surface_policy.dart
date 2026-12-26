import 'package:material_ui/material_ui.dart';

/// Miuix / HyperOS 分层材质与动效策略。
///
/// 规则：
/// - 内容列表与分组卡片保持高对比度实色表面，避免滚动时每行创建模糊或 PlatformView；
/// - 仅导航栏与浮层抽屉按需启用玻璃材质；
/// - 关闭玻璃开关或系统开启「减少动态效果」时立即回退可读实色与静态切换。
class SurfacePolicy {
  const SurfacePolicy._();

  static const double groupRadius = 20.0;
  static const double inputRadius = 15.0;
  static const double iconBadgeRadius = 12.0;
  static const double sheetTopRadius = 26.0;
  static const double minRowHeight = 56.0;
  static const double minSubscriptionRowHeight = 68.0;
  static const double minTouchTarget = 48.0;

  static const Duration tapFeedbackDuration = Duration(milliseconds: 120);
  static const Duration transitionDuration = Duration(milliseconds: 220);

  /// 仅当用户开启玻璃且系统未要求减少动态效果时，才创建模糊/折射/原生玻璃层。
  static bool useGlassChrome(
    BuildContext context, {
    required bool glassEnabled,
  }) {
    if (!glassEnabled) return false;
    return !MediaQuery.disableAnimationsOf(context);
  }

  /// 系统要求减少动态效果时跳过弹簧与弹性拉伸动画。
  static bool allowMotion(BuildContext context) {
    return !MediaQuery.disableAnimationsOf(context);
  }
}
