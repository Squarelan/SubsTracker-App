import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_icon.dart';
import '../../core/widgets/liquid_glass.dart';
import 'floating_liquid_bottom_bar.dart';

/// 平板 / iPad 左侧悬浮液态玻璃 Side Rail（竖屏折叠 80dp，横屏展开 196dp）。
class FloatingLiquidSideRail extends ConsumerWidget {
  const FloatingLiquidSideRail({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.expanded,
  });

  final List<FloatingDockItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final width = expanded ? 196.0 : 80.0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: width,
      child: LiquidGlassSurface(
        borderRadius: 28,
        interactive: true,
        refractionHeightDp: 16,
        refractionAmountDp: 14,
        blurRadiusDp: 3,
        vibrancy: 1.5,
        highlightAlpha: 0.6,
        tintColor: semantic.cardSurface,
        tintAlpha: isDark ? 0.28 : 0.48,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        child: Column(
          children: [
            // 顶部品牌标识
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: expanded ? 6 : 0,
                vertical: 4,
              ),
              child: expanded
                  ? const Row(
                      children: [
                        BrandIcon(size: 32),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'SubsTracker',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                      ],
                    )
                  : const Center(child: BrandIcon(size: 34)),
            ),
            const SizedBox(height: 18),
            // 胶囊导航项
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _RailItemButton(
                item: items[i],
                selected: i == selectedIndex,
                expanded: expanded,
                accent: accent,
                inactiveColor: semantic.secondaryText,
                isDark: isDark,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onSelected(i);
                },
              ),
            ],
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

class _RailItemButton extends StatelessWidget {
  const _RailItemButton({
    required this.item,
    required this.selected,
    required this.expanded,
    required this.accent,
    required this.inactiveColor,
    required this.isDark,
    required this.onTap,
  });

  final FloatingDockItem item;
  final bool selected;
  final bool expanded;
  final Color accent;
  final Color inactiveColor;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? accent : inactiveColor;
    final pillColor = selected
        ? accent.withValues(alpha: isDark ? 0.22 : 0.14)
        : Colors.transparent;

    final iconWidget = Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(selected ? item.selectedIcon : item.icon, size: 22, color: fg),
        if (item.showBadge)
          Positioned(
            right: -3,
            top: -2,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: context.semantic.danger,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark ? Colors.black : Colors.white,
                  width: 1.2,
                ),
              ),
            ),
          ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          height: expanded ? 46 : 54,
          padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 4),
          decoration: BoxDecoration(
            color: pillColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: expanded
              ? Row(
                  children: [
                    iconWidget,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ),
                  ],
                )
              : Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    iconWidget,
                    const SizedBox(height: 3),
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
