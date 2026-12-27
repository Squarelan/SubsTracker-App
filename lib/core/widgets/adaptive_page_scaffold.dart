import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/session_scope.dart';
import '../theme/navigation_preferences.dart';

/// 由 [MainShell] 统一计算并下发的导航形态与遮挡区度量。
/// 页面只消费最终结果，不再各自硬编码 160 / 92 / 78 等底栏补偿。
@immutable
class ShellLayoutMetrics {
  const ShellLayoutMetrics({
    required this.useSideRail,
    required this.showBottomBar,
    required this.bottomBarOccupiedHeight,
    required this.contentBottomPadding,
    this.effectiveSearch = DockSearch.top,
    this.hiddenIds = const {},
  });

  final bool useSideRail;
  final bool showBottomBar;
  final double bottomBarOccupiedHeight;
  final double contentBottomPadding;
  final DockSearch effectiveSearch;
  final Set<DockId> hiddenIds;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShellLayoutMetrics &&
          useSideRail == other.useSideRail &&
          showBottomBar == other.showBottomBar &&
          bottomBarOccupiedHeight == other.bottomBarOccupiedHeight &&
          contentBottomPadding == other.contentBottomPadding &&
          effectiveSearch == other.effectiveSearch &&
          hiddenIds.length == other.hiddenIds.length &&
          hiddenIds.containsAll(other.hiddenIds);

  @override
  int get hashCode => Object.hash(
        useSideRail,
        showBottomBar,
        bottomBarOccupiedHeight,
        contentBottomPadding,
        effectiveSearch,
        Object.hashAll(canonicalDockOrder.where(hiddenIds.contains)),
      );
}

/// 将 [MainShell] 的最终布局度量下发给子树。
class ShellLayoutScope extends InheritedWidget {
  const ShellLayoutScope({
    super.key,
    required this.metrics,
    required super.child,
  });

  final ShellLayoutMetrics metrics;

  static ShellLayoutMetrics? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<ShellLayoutScope>()
        ?.metrics;
  }

  static ShellLayoutMetrics of(BuildContext context) {
    final metrics = maybeOf(context);
    assert(metrics != null, 'ShellLayoutScope not found in widget tree');
    return metrics!;
  }

  @override
  bool updateShouldNotify(covariant ShellLayoutScope oldWidget) =>
      metrics != oldWidget.metrics;
}

/// 跨分支共享的主导航显隐、重复点按回顶与跨标签搜索来源（按 SessionStamp 自动重置）。
@immutable
class ShellChromeState {
  const ShellChromeState({
    this.suppressBottomNav = false,
    this.reselectCounts = const {},
    this.searchSourceBranch,
    this.pendingOpenSearch = false,
  });

  final bool suppressBottomNav;
  final Map<int, int> reselectCounts;

  /// Originating branch index when search was opened from dock detached/inline button.
  final int? searchSourceBranch;
  final bool pendingOpenSearch;

  ShellChromeState copyWith({
    bool? suppressBottomNav,
    Map<int, int>? reselectCounts,
    int? searchSourceBranch,
    bool clearSearchSource = false,
    bool? pendingOpenSearch,
  }) {
    return ShellChromeState(
      suppressBottomNav: suppressBottomNav ?? this.suppressBottomNav,
      reselectCounts: reselectCounts ?? this.reselectCounts,
      searchSourceBranch: clearSearchSource
          ? null
          : (searchSourceBranch ?? this.searchSourceBranch),
      pendingOpenSearch: pendingOpenSearch ?? this.pendingOpenSearch,
    );
  }
}

class ShellChromeController extends Notifier<ShellChromeState> {
  @override
  ShellChromeState build() {
    ref.watch(activeSessionStampProvider);
    return const ShellChromeState();
  }

  void setSuppressBottomNav(bool value) {
    if (state.suppressBottomNav == value) return;
    state = state.copyWith(suppressBottomNav: value);
  }

  void notifyBranchReselected(int branchIndex) {
    final next = Map<int, int>.from(state.reselectCounts);
    next[branchIndex] = (next[branchIndex] ?? 0) + 1;
    state = state.copyWith(reselectCounts: next);
  }

  void requestOpenSearchFromBranch(int? sourceBranch) {
    state = state.copyWith(
      searchSourceBranch: sourceBranch,
      clearSearchSource: sourceBranch == null,
      pendingOpenSearch: true,
    );
  }

  void consumePendingOpenSearch() {
    if (!state.pendingOpenSearch) return;
    state = state.copyWith(pendingOpenSearch: false);
  }

  int? consumeSearchSourceBranch() {
    final src = state.searchSourceBranch;
    if (src != null) {
      state = state.copyWith(clearSearchSource: true);
    }
    return src;
  }
}

final shellChromeProvider =
    NotifierProvider<ShellChromeController, ShellChromeState>(
  ShellChromeController.new,
);

/// 统一自适应页面脚手架：保持一致的背景、键盘避让与可选底栏。
class AdaptivePageScaffold extends StatelessWidget {
  const AdaptivePageScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomNavigationBar,
    this.backgroundColor,
    this.resizeToAvoidBottomInset = true,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Color? backgroundColor;
  final bool resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor:
          backgroundColor ?? Theme.of(context).scaffoldBackgroundColor,
      appBar: appBar,
      body: body,
      bottomNavigationBar: bottomNavigationBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
    );
  }
}
