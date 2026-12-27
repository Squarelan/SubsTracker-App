import 'package:material_ui/material_ui.dart';

import '../../core/theme/navigation_preferences.dart';

/// 主导航条目定义（四个固定业务 ID：subscriptions / dashboard / logs / settings）。
class FloatingDockItem {
  const FloatingDockItem({
    this.id = DockId.subscriptions,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.semanticPurpose,
    this.showBadge = false,
    this.badgeSemanticHint,
    this.isSearchAction = false,
  });

  final DockId id;
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Original functional purpose read aloud when user renamed the label.
  final String? semanticPurpose;
  final bool showBadge;
  final String? badgeSemanticHint;
  final bool isSearchAction;
}

FloatingDockItem buildDockItemForId(
  DockId id, {
  String? customLabel,
  required bool hasUpdate,
}) {
  final defaultLabel = defaultLabelForDockId(id);
  final displayLabel =
      (customLabel != null && customLabel.trim().isNotEmpty)
          ? customLabel.trim()
          : defaultLabel;
  final purpose = displayLabel != defaultLabel ? defaultLabel : null;

  return switch (id) {
    DockId.subscriptions => FloatingDockItem(
        id: DockId.subscriptions,
        icon: Icons.layers_outlined,
        selectedIcon: Icons.layers_rounded,
        label: displayLabel,
        semanticPurpose: purpose,
      ),
    DockId.dashboard => FloatingDockItem(
        id: DockId.dashboard,
        icon: Icons.analytics_outlined,
        selectedIcon: Icons.analytics_rounded,
        label: displayLabel,
        semanticPurpose: purpose,
      ),
    DockId.logs => FloatingDockItem(
        id: DockId.logs,
        icon: Icons.receipt_long_outlined,
        selectedIcon: Icons.receipt_long_rounded,
        label: displayLabel,
        semanticPurpose: purpose,
      ),
    DockId.settings => FloatingDockItem(
        id: DockId.settings,
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings_rounded,
        label: displayLabel,
        semanticPurpose: purpose,
        showBadge: hasUpdate,
        badgeSemanticHint: hasUpdate ? '有可用更新' : null,
      ),
  };
}

List<FloatingDockItem> buildMainNavigationItems({required bool hasUpdate}) {
  return canonicalDockOrder
      .map((id) => buildDockItemForId(id, hasUpdate: hasUpdate))
      .toList(growable: false);
}

/// Visible bottom-bar items strictly in user-configured order, carrying fixed [DockId].
List<FloatingDockItem> buildConfiguredNavigationItems({
  required NavigationPreferences prefs,
  required bool hasUpdate,
}) {
  return prefs.visibleOrder
      .map(
        (id) => buildDockItemForId(
          id,
          customLabel: prefs.labelsById[id],
          hasUpdate: hasUpdate,
        ),
      )
      .toList(growable: false);
}

/// All 4 branches ordered per user preferences (used by tablet Side Rail).
List<FloatingDockItem> buildAllOrderedNavigationItems({
  required NavigationPreferences prefs,
  required bool hasUpdate,
}) {
  return prefs.order
      .map(
        (id) => buildDockItemForId(
          id,
          customLabel: prefs.labelsById[id],
          hasUpdate: hasUpdate,
        ),
      )
      .toList(growable: false);
}

/// Hidden branches exposed in top overflow `⋯` menus so every route remains reachable.
List<FloatingDockItem> buildHiddenNavigationItems({
  required NavigationPreferences prefs,
  required bool hasUpdate,
}) {
  return prefs.order
      .where(prefs.hidden.contains)
      .map(
        (id) => buildDockItemForId(
          id,
          customLabel: prefs.labelsById[id],
          hasUpdate: hasUpdate,
        ),
      )
      .toList(growable: false);
}
