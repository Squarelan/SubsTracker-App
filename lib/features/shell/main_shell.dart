import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/adaptive_page_scaffold.dart';
import '../../core/widgets/responsive_layout.dart';
import '../update/update_service.dart';
import 'floating_liquid_bottom_bar.dart';
import 'floating_liquid_side_rail.dart';

class MainShell extends ConsumerWidget {
  const MainShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onTap(WidgetRef ref, int index, bool suppressBottomNav) {
    HapticFeedback.selectionClick();
    if (index == navigationShell.currentIndex) {
      ref.read(shellChromeProvider.notifier).notifyBranchReselected(index);
      navigationShell.goBranch(index, initialLocation: true);
      return;
    }
    if (suppressBottomNav) {
      ref.read(shellChromeProvider.notifier).setSuppressBottomNav(false);
    }
    navigationShell.goBranch(index, initialLocation: false);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasUpdate = ref.watch(
      updateControllerProvider.select((s) => s.hasUnignoredUpdate),
    );
    final suppressBottomNav = ref.watch(
      shellChromeProvider.select((s) => s.suppressBottomNav),
    );
    final items = buildMainNavigationItems(hasUpdate: hasUpdate);
    final windowSize = MediaQuery.sizeOf(context);
    final showRail = useRailFor(windowSize);
    final matchedLoc =
        navigationShell.shellRouteContext.routerState.matchedLocation;
    final isRootMainRoute = matchedLoc == '/subscriptions' ||
        matchedLoc == '/dashboard' ||
        matchedLoc == '/logs' ||
        matchedLoc == '/settings';
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    if (showRail) {
      final railW = railWidthFor(
        window: windowSize,
        preferDetailPane: navigationShell.currentIndex == 0 ||
            navigationShell.currentIndex == 2,
      );
      const metrics = ShellLayoutMetrics(
        useSideRail: true,
        showBottomBar: false,
        bottomBarOccupiedHeight: 0,
        contentBottomPadding: 24.0,
      );
      return Scaffold(
        body: SafeArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: FloatingLiquidSideRail(
                    items: items,
                    selectedIndex: navigationShell.currentIndex,
                    onSelected: (i) => _onTap(ref, i, suppressBottomNav),
                    expanded: railW >= 196,
                  ),
                ),
              ),
              Expanded(
                child: ShellLayoutScope(
                  metrics: metrics,
                  child: navigationShell,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isCompactLand = context.isCompactLandscape;
    final bottomMargin = isCompactLand ? 6.0 : 10.0;
    const barHeight = 64.0;
    final showBottomBar =
        isRootMainRoute && !suppressBottomNav && !keyboardOpen;
    final contentBottomPadding = showBottomBar
        ? safeBottom + barHeight + bottomMargin + 12.0
        : (keyboardOpen ? 12.0 : safeBottom + 12.0);
    final metrics = ShellLayoutMetrics(
      useSideRail: false,
      showBottomBar: showBottomBar,
      bottomBarOccupiedHeight: showBottomBar ? (barHeight + bottomMargin) : 0.0,
      contentBottomPadding: contentBottomPadding,
    );

    return Scaffold(
      extendBody: showBottomBar,
      body: ShellLayoutScope(
        metrics: metrics,
        child: navigationShell,
      ),
      bottomNavigationBar: !showBottomBar
          ? null
          : SafeArea(
              top: false,
              left: true,
              right: true,
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: 1.0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, bottomMargin),
                    child: FloatingLiquidBottomBar(
                      items: items,
                      selectedIndex: navigationShell.currentIndex,
                      onSelected: (i) => _onTap(ref, i, suppressBottomNav),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
