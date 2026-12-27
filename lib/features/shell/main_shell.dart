import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/navigation_preferences.dart';
import '../../core/widgets/adaptive_page_scaffold.dart';
import '../../core/widgets/responsive_layout.dart';
import '../update/update_service.dart';
import 'floating_liquid_bottom_bar.dart';
import 'floating_liquid_side_rail.dart';

class MainShell extends ConsumerWidget {
  const MainShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _onSelectDockId(WidgetRef ref, DockId id, bool suppressBottomNav) {
    final targetBranch = branchFor[id]!;
    if (targetBranch == navigationShell.currentIndex) {
      ref.read(shellChromeProvider.notifier).notifyBranchReselected(targetBranch);
      ref.read(dockScrollControllerProvider.notifier).reset();
      navigationShell.goBranch(targetBranch, initialLocation: true);
      return;
    }
    if (suppressBottomNav) {
      ref.read(shellChromeProvider.notifier).setSuppressBottomNav(false);
    }
    ref.read(dockScrollControllerProvider.notifier).reset();
    navigationShell.goBranch(targetBranch, initialLocation: false);
  }

  void _onSearchFromDock(WidgetRef ref) {
    final currentBranch = navigationShell.currentIndex;
    ref.read(shellChromeProvider.notifier).requestOpenSearchFromBranch(
          currentBranch == 0 ? null : currentBranch,
        );
    ref.read(dockScrollControllerProvider.notifier).reset();
    if (currentBranch != 0) {
      navigationShell.goBranch(0, initialLocation: false);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = GoRouter.maybeOf(context);
    if (router == null) {
      return _buildShell(
        context,
        ref,
        navigationShell.shellRouteContext.routerState.matchedLocation,
      );
    }
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final loc = router.routerDelegate.currentConfiguration.uri.path;
        return _buildShell(
          context,
          ref,
          loc.isEmpty
              ? navigationShell.shellRouteContext.routerState.matchedLocation
              : loc,
        );
      },
    );
  }

  Widget _buildShell(BuildContext context, WidgetRef ref, String matchedLoc) {
    final hasUpdate = ref.watch(
      updateControllerProvider.select((s) => s.hasUnignoredUpdate),
    );
    final suppressBottomNav = ref.watch(
      shellChromeProvider.select((s) => s.suppressBottomNav),
    );
    final prefs = ref.watch(navigationPreferencesProvider);
    final scrollVisualState = ref.watch(dockScrollControllerProvider);
    final activeDockId = dockIdForBranch(navigationShell.currentIndex);

    final windowSize = MediaQuery.sizeOf(context);
    final showRail = useRailFor(windowSize);
    final isRootMainRoute = matchedLoc == '/subscriptions' ||
        matchedLoc == '/dashboard' ||
        matchedLoc == '/logs' ||
        matchedLoc == '/settings';
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final safePad = MediaQuery.paddingOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14.0) / 14.0;

    if (showRail) {
      final railItems = buildAllOrderedNavigationItems(
        prefs: prefs,
        hasUpdate: hasUpdate,
      );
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
        effectiveSearch: DockSearch.top,
        hiddenIds: {},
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
                    items: railItems,
                    selectedId: activeDockId,
                    onSelectedId: (id) =>
                        _onSelectDockId(ref, id, suppressBottomNav),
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

    final barItems = buildConfiguredNavigationItems(
      prefs: prefs,
      hasUpdate: hasUpdate,
    );
    final isCompactLand = context.isCompactLandscape;
    final showBottomBar =
        isRootMainRoute && !suppressBottomNav && !keyboardOpen;
    final layout = DockGeometry.resolve(
      prefs: prefs,
      parentWidth: windowSize.width,
      safePadding: safePad,
      isCompactLandscape: isCompactLand,
      textScale: textScale,
      visibleNavCount: barItems.length,
      showBottomBar: showBottomBar,
    );

    final metrics = ShellLayoutMetrics(
      useSideRail: false,
      showBottomBar: showBottomBar,
      bottomBarOccupiedHeight: layout.bottomBarOccupiedHeight,
      contentBottomPadding: layout.contentBottomPadding,
      effectiveSearch: showBottomBar ? layout.effectiveSearch : DockSearch.top,
      hiddenIds: prefs.hidden,
    );

    // Highlight nothing when currently inside a hidden branch.
    final selectedBarId = prefs.hidden.contains(activeDockId)
        ? null
        : activeDockId;

    return Scaffold(
      extendBody: showBottomBar,
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (showBottomBar && layout.effectiveScroll != DockScroll.fixed) {
            ref
                .read(dockScrollControllerProvider.notifier)
                .handleScrollNotification(notification, layout.effectiveScroll);
          }
          return false;
        },
        child: ShellLayoutScope(
          metrics: metrics,
          child: navigationShell,
        ),
      ),
      bottomNavigationBar: !showBottomBar
          ? null
          : SafeArea(
              top: false,
              left: layout.floating,
              right: layout.floating,
              bottom: true,
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: 1.0,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    layout.sidePadding,
                    0,
                    layout.sidePadding,
                    layout.bottomGap,
                  ),
                  child: FloatingLiquidBottomBar(
                    items: barItems,
                    selectedId: selectedBarId,
                    onSelectedId: (id) =>
                        _onSelectDockId(ref, id, suppressBottomNav),
                    visualState: scrollVisualState,
                    onSearchTap: () => _onSearchFromDock(ref),
                  ),
                ),
              ),
            ),
    );
  }
}
