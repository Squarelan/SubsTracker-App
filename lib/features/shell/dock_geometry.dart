import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/navigation_preferences.dart';

/// Resolved layout geometry for the customizable bottom dock (V3 §3–4).
/// Never mutates stored [NavigationPreferences]; degrades only effective display.
@immutable
class DockResolvedLayout {
  const DockResolvedLayout({
    required this.floating,
    required this.barHeight,
    required this.indicatorHeight,
    required this.barWidth,
    required this.detachedSearchWidth,
    required this.detachedGap,
    required this.sidePadding,
    required this.bottomGap,
    required this.effectiveLabels,
    required this.effectiveSearch,
    required this.effectiveScroll,
    required this.slotCount,
    required this.degradedLabels,
    required this.degradedSearchToTop,
    required this.bottomBarOccupiedHeight,
    required this.contentBottomPadding,
  });

  final bool floating;
  final double barHeight;
  final double indicatorHeight;
  final double barWidth;
  final double detachedSearchWidth;
  final double detachedGap;
  final double sidePadding;
  final double bottomGap;
  final DockLabels effectiveLabels;
  final DockSearch effectiveSearch;
  final DockScroll effectiveScroll;
  final int slotCount;
  final bool degradedLabels;
  final bool degradedSearchToTop;

  /// Occupied height above safe-area bottom (uses expanded bar height to avoid scroll feedback loops).
  final double bottomBarOccupiedHeight;

  /// Total scrollable bottom padding including safe-area inset + expanded bar + 12dp clearance.
  final double contentBottomPadding;

  double get totalRowWidth =>
      barWidth + (detachedSearchWidth > 0 ? detachedGap + detachedSearchWidth : 0.0);
}

class DockGeometry {
  const DockGeometry._();

  static const double maxFloatingBarWidth = 520.0;
  static const double minSlotWidth = 48.0;
  static const double detachedButtonGap = 8.0;

  static DockResolvedLayout resolve({
    required NavigationPreferences prefs,
    required double parentWidth,
    required EdgeInsets safePadding,
    required bool isCompactLandscape,
    required double textScale,
    required int visibleNavCount,
    required bool showBottomBar,
  }) {
    final navCount = math.max(1, visibleNavCount);
    final barH = prefs.height.toDouble();
    final indicatorH = math.max(40.0, barH - 8.0);
    final safeW = math.max(
      240.0,
      parentWidth - safePadding.left - safePadding.right,
    );

    if (!prefs.floating) {
      var effLabels = prefs.labels;
      var effSearch = prefs.search;
      var degradedLabels = false;
      var degradedSearch = false;

      if (textScale >= 1.35 && effLabels == DockLabels.both && safeW < 360) {
        effLabels = DockLabels.icons;
        degradedLabels = true;
      }

      double detachedW = 0.0;
      double gap = 0.0;
      int slots = navCount;
      double barW = safeW;

      if (effSearch == DockSearch.detached) {
        detachedW = barH;
        gap = detachedButtonGap;
        final availBar = safeW - detachedW - gap;
        if (availBar < navCount * minSlotWidth + 8.0) {
          effSearch = DockSearch.top;
          detachedW = 0.0;
          gap = 0.0;
          degradedSearch = true;
        } else {
          barW = availBar;
        }
      } else if (effSearch == DockSearch.inline) {
        slots = navCount + 1;
        if (safeW < slots * minSlotWidth + 8.0) {
          effSearch = DockSearch.top;
          slots = navCount;
          degradedSearch = true;
        }
      }

      final effScroll =
          (effLabels == DockLabels.text && prefs.scroll == DockScroll.compact)
              ? DockScroll.fixed
              : prefs.scroll;
      final occupied = showBottomBar ? barH : 0.0;
      final contentPad = showBottomBar
          ? safePadding.bottom + barH + 12.0
          : safePadding.bottom + 12.0;

      return DockResolvedLayout(
        floating: false,
        barHeight: barH,
        indicatorHeight: indicatorH,
        barWidth: barW,
        detachedSearchWidth: detachedW,
        detachedGap: gap,
        sidePadding: 0.0,
        bottomGap: 0.0,
        effectiveLabels: effLabels,
        effectiveSearch: effSearch,
        effectiveScroll: effScroll,
        slotCount: slots,
        degradedLabels: degradedLabels,
        degradedSearchToTop: degradedSearch,
        bottomBarOccupiedHeight: occupied,
        contentBottomPadding: contentPad,
      );
    }

    // Floating capsule mode
    final bottomGap = isCompactLandscape
        ? math.min(prefs.bottomGap.toDouble(), 6.0)
        : prefs.bottomGap.toDouble();

    final maxAvailRow = math.min(
      prefs.widthPercent != null
          ? safeW * (prefs.widthPercent! / 100.0)
          : math.max(180.0, safeW - prefs.sideMargin * 2.0),
      maxFloatingBarWidth,
    );
    final expandedMaxRow = math.min(
      math.max(180.0, safeW - 16.0),
      maxFloatingBarWidth,
    );

    var effLabels = prefs.labels;
    var effSearch = prefs.search;
    var degradedLabels = false;
    var degradedSearch = false;

    double detachedW = effSearch == DockSearch.detached ? barH : 0.0;
    double gap = effSearch == DockSearch.detached ? detachedButtonGap : 0.0;
    int slots = navCount + (effSearch == DockSearch.inline ? 1 : 0);

    double neededFor(int slotCnt, double detW, double detGap) =>
        slotCnt * minSlotWidth + 8.0 + (detW > 0 ? detGap + detW : 0.0);

    // Step 1: grow row width up to available safe cap before degrading.
    var rowW = math.max(
      maxAvailRow,
      math.min(expandedMaxRow, neededFor(slots, detachedW, gap)),
    );

    // Step 2: degrade labels (`both` -> `icons`) when still tight or high text scale on narrow phone.
    final perSlotWithText =
        (rowW - (detachedW > 0 ? gap + detachedW : 0.0) - 8.0) / slots;
    if (effLabels == DockLabels.both &&
        (perSlotWithText < 58.0 && textScale >= 1.25 ||
            perSlotWithText < minSlotWidth)) {
      effLabels = DockLabels.icons;
      degradedLabels = true;
    }

    // Step 3: if still narrower than 48dp per slot, move search back to top header.
    if (rowW < neededFor(slots, detachedW, gap) && effSearch != DockSearch.top) {
      effSearch = DockSearch.top;
      detachedW = 0.0;
      gap = 0.0;
      slots = navCount;
      degradedSearch = true;
      rowW = math.max(
        maxAvailRow,
        math.min(expandedMaxRow, neededFor(slots, 0.0, 0.0)),
      );
    }

    final barW = math.max(
      navCount * minSlotWidth + 8.0,
      rowW - (detachedW > 0 ? gap + detachedW : 0.0),
    ).clamp(120.0, maxFloatingBarWidth);

    final effScroll =
        (effLabels == DockLabels.text && prefs.scroll == DockScroll.compact)
            ? DockScroll.fixed
            : prefs.scroll;

    final sidePad = prefs.widthPercent == null ? prefs.sideMargin.toDouble() : 0.0;
    final occupied = showBottomBar ? (barH + bottomGap) : 0.0;
    final contentPad = showBottomBar
        ? safePadding.bottom + barH + bottomGap + 12.0
        : safePadding.bottom + 12.0;

    return DockResolvedLayout(
      floating: true,
      barHeight: barH,
      indicatorHeight: indicatorH,
      barWidth: barW,
      detachedSearchWidth: detachedW,
      detachedGap: gap,
      sidePadding: sidePad,
      bottomGap: bottomGap,
      effectiveLabels: effLabels,
      effectiveSearch: effSearch,
      effectiveScroll: effScroll,
      slotCount: slots,
      degradedLabels: degradedLabels,
      degradedSearchToTop: degradedSearch,
      bottomBarOccupiedHeight: occupied,
      contentBottomPadding: contentPad,
    );
  }
}
