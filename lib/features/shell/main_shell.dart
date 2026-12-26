import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';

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
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final glass = ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final isDark = theme.brightness == Brightness.dark;

    final barBg = glass
        ? semantic.cardSurface.withValues(alpha: isDark ? 0.72 : 0.82)
        : semantic.cardSurface;

    final bar = Container(
      decoration: BoxDecoration(
        color: barBg,
        border: Border(top: BorderSide(color: semantic.border, width: 0.8)),
      ),
      child: NavigationBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        height: 66,
        indicatorColor: theme.colorScheme.primary.withValues(alpha: 0.14),
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: _onTap,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.layers_outlined),
            selectedIcon: Icon(Icons.layers_rounded),
            label: '订阅',
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics_rounded),
            label: '仪表盘',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: '日志',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings_rounded),
            label: '设置',
          ),
        ],
      ),
    );

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: glass
          ? ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: bar,
              ),
            )
          : bar,
    );
  }
}
