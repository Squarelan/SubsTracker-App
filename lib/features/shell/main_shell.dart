import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/responsive_layout.dart';
import '../update/update_service.dart';
import 'floating_liquid_bottom_bar.dart';
import 'floating_liquid_side_rail.dart';

class MainShell extends ConsumerWidget {
  const MainShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onTap(int index) {
    HapticFeedback.selectionClick();
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasUpdate = ref.watch(
      updateControllerProvider.select((s) => s.hasUnignoredUpdate),
    );

    final items = [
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
      ),
    ];

    if (context.useSideRail) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
                child: FloatingLiquidSideRail(
                  items: items,
                  selectedIndex: navigationShell.currentIndex,
                  onSelected: _onTap,
                  expanded: context.isExpandedRail,
                ),
              ),
              Expanded(child: navigationShell),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: FloatingLiquidBottomBar(
            items: items,
            selectedIndex: navigationShell.currentIndex,
            onSelected: _onTap,
          ),
        ),
      ),
    );
  }
}
