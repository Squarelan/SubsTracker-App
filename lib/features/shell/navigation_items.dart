import 'package:material_ui/material_ui.dart';

/// 主导航条目定义（四个固定分支：订阅、仪表盘、日志、设置）。
class FloatingDockItem {
  const FloatingDockItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.showBadge = false,
    this.badgeSemanticHint,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool showBadge;
  final String? badgeSemanticHint;
}

List<FloatingDockItem> buildMainNavigationItems({required bool hasUpdate}) {
  return [
    const FloatingDockItem(
      icon: Icons.layers_outlined,
      selectedIcon: Icons.layers_rounded,
      label: '订阅',
    ),
    const FloatingDockItem(
      icon: Icons.analytics_outlined,
      selectedIcon: Icons.analytics_rounded,
      label: '仪表盘',
    ),
    const FloatingDockItem(
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long_rounded,
      label: '日志',
    ),
    FloatingDockItem(
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
      label: '设置',
      showBadge: hasUpdate,
      badgeSemanticHint: hasUpdate ? '有可用更新' : null,
    ),
  ];
}
