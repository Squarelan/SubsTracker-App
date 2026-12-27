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
    final items = buildMainNavigationItems(hasUpdate: hasUpdate);
    final windowSize = MediaQuery.sizeOf(context);
    final showRail = useRailFor(windowSize);
    final matchedLoc =
        navigationShell.shellRouteContext.routerState.matchedLocation;
    final isPhoneDetailRoute = !showRail &&
        matchedLoc.startsWith('/subscriptions/') &&
        matchedLoc != '/subscriptions';

    if (showRail) {
      final railW = railWidthFor(
        window: windowSize,
        preferDetailPane: navigationShell.currentIndex == 0 ||
            navigationShell.currentIndex == 2,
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
                    onSelected: _onTap,
                    expanded: railW >= 196,
                  ),
                ),
              ),
              Expanded(child: navigationShell),
            ],
          ),
        ),
      );
    }

    final isCompactLand = context.isCompactLandscape;
    final bottomPad = isCompactLand ? 6.0 : 10.0;

    return Scaffold(
      extendBody: !isPhoneDetailRoute,
      body: navigationShell,
      bottomNavigationBar: isPhoneDetailRoute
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
                    padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
                    child: FloatingLiquidBottomBar(
                      items: items,
                      selectedIndex: navigationShell.currentIndex,
                      onSelected: _onTap,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
