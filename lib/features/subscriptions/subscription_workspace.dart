import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/adaptive_page_scaffold.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'subscription_detail_body.dart';
import 'subscription_detail_screen.dart';
import 'subscription_list_model.dart';
import 'subscriptions_screen.dart';

/// 跨横竖屏切换、详情返回与分支切换保持的订阅工作区状态（按 SessionStamp 隔离）。
@immutable
class SubscriptionWorkspaceState {
  const SubscriptionWorkspaceState({
    this.filter = const SubscriptionFilterState(),
    this.searchQuery = '',
    this.searchDraft = '',
    this.isSearching = false,
    this.scrollOffset = 0,
    this.anchorSubscriptionId,
    this.anchorRelativeOffset = 0,
    this.savedFilterBeforeSearch,
    this.savedQueryBeforeSearch,
    this.savedScrollBeforeSearch,
    this.savedAnchorIdBeforeSearch,
    this.savedAnchorOffsetBeforeSearch,
    this.isQuickDrilldown = false,
    this.drilldownSourceRoute,
    this.savedFilterBeforeQuick,
    this.savedQueryBeforeQuick,
    this.returnFeedbackMessage,
    this.lastSelectedId,
  });

  final SubscriptionFilterState filter;
  final String searchQuery;
  final String searchDraft;
  final bool isSearching;
  final double scrollOffset;
  final String? anchorSubscriptionId;
  final double anchorRelativeOffset;
  final SubscriptionFilterState? savedFilterBeforeSearch;
  final String? savedQueryBeforeSearch;
  final double? savedScrollBeforeSearch;
  final String? savedAnchorIdBeforeSearch;
  final double? savedAnchorOffsetBeforeSearch;
  final bool isQuickDrilldown;
  final String? drilldownSourceRoute;
  final SubscriptionFilterState? savedFilterBeforeQuick;
  final String? savedQueryBeforeQuick;
  final String? returnFeedbackMessage;
  final String? lastSelectedId;

  SubscriptionWorkspaceState copyWith({
    SubscriptionFilterState? filter,
    String? searchQuery,
    String? searchDraft,
    bool? isSearching,
    double? scrollOffset,
    String? anchorSubscriptionId,
    bool clearAnchor = false,
    double? anchorRelativeOffset,
    SubscriptionFilterState? savedFilterBeforeSearch,
    String? savedQueryBeforeSearch,
    double? savedScrollBeforeSearch,
    String? savedAnchorIdBeforeSearch,
    double? savedAnchorOffsetBeforeSearch,
    bool clearSearchSnapshot = false,
    bool? isQuickDrilldown,
    String? drilldownSourceRoute,
    bool clearDrilldownSource = false,
    SubscriptionFilterState? savedFilterBeforeQuick,
    bool clearSavedFilter = false,
    String? savedQueryBeforeQuick,
    bool clearSavedQuery = false,
    String? returnFeedbackMessage,
    bool clearReturnFeedback = false,
    String? lastSelectedId,
    bool clearLastSelectedId = false,
  }) {
    return SubscriptionWorkspaceState(
      filter: filter ?? this.filter,
      searchQuery: searchQuery ?? this.searchQuery,
      searchDraft: searchDraft ?? this.searchDraft,
      isSearching: isSearching ?? this.isSearching,
      scrollOffset: scrollOffset ?? this.scrollOffset,
      anchorSubscriptionId: clearAnchor
          ? null
          : (anchorSubscriptionId ?? this.anchorSubscriptionId),
      anchorRelativeOffset: anchorRelativeOffset ?? this.anchorRelativeOffset,
      savedFilterBeforeSearch: clearSearchSnapshot
          ? null
          : (savedFilterBeforeSearch ?? this.savedFilterBeforeSearch),
      savedQueryBeforeSearch: clearSearchSnapshot
          ? null
          : (savedQueryBeforeSearch ?? this.savedQueryBeforeSearch),
      savedScrollBeforeSearch: clearSearchSnapshot
          ? null
          : (savedScrollBeforeSearch ?? this.savedScrollBeforeSearch),
      savedAnchorIdBeforeSearch: clearSearchSnapshot
          ? null
          : (savedAnchorIdBeforeSearch ?? this.savedAnchorIdBeforeSearch),
      savedAnchorOffsetBeforeSearch: clearSearchSnapshot
          ? null
          : (savedAnchorOffsetBeforeSearch ??
              this.savedAnchorOffsetBeforeSearch),
      isQuickDrilldown: isQuickDrilldown ?? this.isQuickDrilldown,
      drilldownSourceRoute: clearDrilldownSource
          ? null
          : (drilldownSourceRoute ?? this.drilldownSourceRoute),
      savedFilterBeforeQuick: clearSavedFilter
          ? null
          : (savedFilterBeforeQuick ?? this.savedFilterBeforeQuick),
      savedQueryBeforeQuick: clearSavedQuery
          ? null
          : (savedQueryBeforeQuick ?? this.savedQueryBeforeQuick),
      returnFeedbackMessage: clearReturnFeedback
          ? null
          : (returnFeedbackMessage ?? this.returnFeedbackMessage),
      lastSelectedId: clearLastSelectedId
          ? null
          : (lastSelectedId ?? this.lastSelectedId),
    );
  }
}

class SubscriptionWorkspaceController
    extends Notifier<SubscriptionWorkspaceState> {
  @override
  SubscriptionWorkspaceState build() {
    // 切换服务器或退出时自动重置全部工作区状态，杜绝串服残留。
    ref.watch(activeSessionStampProvider);
    return const SubscriptionWorkspaceState();
  }

  void setFilter(SubscriptionFilterState filter) {
    state = state.copyWith(filter: filter);
  }

  /// 兼容旧直接查询更新：非搜索编辑态下同时更新草稿与已提交查询。
  void setSearchQuery(String query) {
    state = state.copyWith(
      searchQuery: query,
      searchDraft: query,
    );
  }

  void enterSearch({
    String? anchorId,
    double anchorOffset = 0,
    double? currentScroll,
  }) {
    if (state.isSearching) return;
    state = state.copyWith(
      isSearching: true,
      searchDraft: state.searchQuery,
      savedFilterBeforeSearch: state.filter,
      savedQueryBeforeSearch: state.searchQuery,
      savedScrollBeforeSearch: currentScroll ?? state.scrollOffset,
      savedAnchorIdBeforeSearch: anchorId ?? state.anchorSubscriptionId,
      savedAnchorOffsetBeforeSearch:
          anchorId != null ? anchorOffset : state.anchorRelativeOffset,
    );
  }

  void updateSearchDraft(String value) {
    state = state.copyWith(
      searchDraft: value,
      searchQuery: state.isSearching ? state.searchQuery : value,
    );
  }

  void clearSearchInput() {
    state = state.copyWith(
      searchDraft: '',
      searchQuery: state.isSearching ? state.searchQuery : '',
    );
  }

  void submitSearch() {
    final committed = state.searchDraft.trim();
    state = state.copyWith(
      searchQuery: committed,
      searchDraft: committed,
      isSearching: false,
      clearSearchSnapshot: true,
    );
  }

  void cancelSearch() {
    final restoredQuery = state.savedQueryBeforeSearch ?? '';
    final restoredFilter = state.savedFilterBeforeSearch ?? state.filter;
    final restoredScroll = state.savedScrollBeforeSearch ?? state.scrollOffset;
    final restoredAnchorId = state.savedAnchorIdBeforeSearch;
    final restoredAnchorOffset = state.savedAnchorOffsetBeforeSearch ?? 0.0;
    state = state.copyWith(
      isSearching: false,
      filter: restoredFilter,
      searchQuery: restoredQuery,
      searchDraft: restoredQuery,
      scrollOffset: restoredScroll,
      anchorSubscriptionId: restoredAnchorId,
      clearAnchor: restoredAnchorId == null,
      anchorRelativeOffset: restoredAnchorOffset,
      clearSearchSnapshot: true,
    );
  }

  void setScrollOffset(double offset) {
    final safe = offset < 0 ? 0.0 : offset;
    if ((state.scrollOffset - safe).abs() < 0.5) return;
    state = state.copyWith(scrollOffset: safe);
  }

  void setAnchor(String? id, double relativeOffset) {
    state = state.copyWith(
      anchorSubscriptionId: id,
      clearAnchor: id == null,
      anchorRelativeOffset: relativeOffset,
    );
  }

  void setLastSelectedId(String? id) {
    state = state.copyWith(
      lastSelectedId: id,
      clearLastSelectedId: id == null,
    );
  }

  void setReturnFeedback(String? message) {
    state = state.copyWith(
      returnFeedbackMessage: message,
      clearReturnFeedback: message == null,
    );
  }

  void consumeReturnFeedback() {
    if (state.returnFeedbackMessage == null) return;
    state = state.copyWith(clearReturnFeedback: true);
  }

  void clearFilterAndQuery() {
    state = state.copyWith(
      filter: const SubscriptionFilterState(),
      searchQuery: '',
      searchDraft: '',
      isSearching: false,
      isQuickDrilldown: false,
      clearReturnFeedback: true,
      clearSearchSnapshot: true,
      clearDrilldownSource: true,
      clearSavedFilter: true,
      clearSavedQuery: true,
    );
  }

  void enterQuickDrilldown(String quick, {String? sourceRoute}) {
    if (quick != 'due7') return;
    final savedFilter = state.isQuickDrilldown
        ? state.savedFilterBeforeQuick
        : state.filter;
    final savedQuery = state.isQuickDrilldown
        ? state.savedQueryBeforeQuick
        : state.searchQuery;
    state = state.copyWith(
      filter: const SubscriptionFilterState(tab: SubscriptionQuickTab.dueSoon),
      searchQuery: '',
      searchDraft: '',
      isSearching: false,
      isQuickDrilldown: true,
      drilldownSourceRoute: sourceRoute ?? state.drilldownSourceRoute,
      savedFilterBeforeQuick: savedFilter,
      savedQueryBeforeQuick: savedQuery,
      clearSearchSnapshot: true,
    );
  }

  void exitQuickDrilldown() {
    if (!state.isQuickDrilldown) return;
    final restoredQuery = state.savedQueryBeforeQuick ?? '';
    state = state.copyWith(
      filter: state.savedFilterBeforeQuick ?? const SubscriptionFilterState(),
      searchQuery: restoredQuery,
      searchDraft: restoredQuery,
      isSearching: false,
      isQuickDrilldown: false,
      clearReturnFeedback: true,
      clearDrilldownSource: true,
      clearSavedFilter: true,
      clearSavedQuery: true,
      clearSearchSnapshot: true,
    );
  }
}

final subscriptionWorkspaceControllerProvider =
    NotifierProvider<SubscriptionWorkspaceController, SubscriptionWorkspaceState>(
  SubscriptionWorkspaceController.new,
);

/// 自适应订阅主从工作区（与 GoRouter `/subscriptions` 与 `/subscriptions/:id` 同树联动）：
/// - 宽屏（`useDetailPaneFor(availW)`）：左列表右详情并排，选中项驱动 URL，过滤隐藏选中项时准确显示提示；
/// - 窄屏：详情路由展示全屏 `SubscriptionDetailScreen`（带返回），列表路由展示 `SubscriptionsScreen`；
/// - 横竖屏切换、筛选、搜索、滚动与选中 ID 均保存在会话级 `subscriptionWorkspaceControllerProvider` 中。
class SubscriptionWorkspace extends ConsumerStatefulWidget {
  const SubscriptionWorkspace({
    super.key,
    this.initialQuick,
    this.routeSelectedId,
    this.isDetailRoute = false,
  });

  final String? initialQuick;
  final String? routeSelectedId;
  final bool isDetailRoute;

  @override
  ConsumerState<SubscriptionWorkspace> createState() =>
      _SubscriptionWorkspaceState();
}

class _SubscriptionWorkspaceState extends ConsumerState<SubscriptionWorkspace> {
  String? _appliedQuick;

  @override
  void initState() {
    super.initState();
    _syncRouteInputs();
  }

  @override
  void didUpdateWidget(covariant SubscriptionWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuick != oldWidget.initialQuick ||
        widget.routeSelectedId != oldWidget.routeSelectedId) {
      _syncRouteInputs();
    }
  }

  void _syncRouteInputs() {
    final quick = widget.initialQuick;
    final routeId = widget.routeSelectedId;
    if (quick == 'due7' && _appliedQuick != 'due7') {
      _appliedQuick = 'due7';
      Future.microtask(() {
        if (!mounted) return;
        ref
            .read(subscriptionWorkspaceControllerProvider.notifier)
            .enterQuickDrilldown('due7');
      });
    } else if (quick == null && _appliedQuick != null) {
      _appliedQuick = null;
    }

    if (routeId != null && routeId.isNotEmpty) {
      Future.microtask(() {
        if (!mounted) return;
        ref
            .read(subscriptionWorkspaceControllerProvider.notifier)
            .setLastSelectedId(routeId);
      });
    }
  }

  void _navigateToDetail(String id) {
    ref
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .setLastSelectedId(id);
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/subscriptions/${Uri.encodeComponent(id)}');
    }
  }

  void _navigateToList() {
    ref
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .setLastSelectedId(null);
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/subscriptions');
    }
  }

  void _clearFilterAndQuery() {
    ref
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .clearFilterAndQuery();
  }

  @override
  Widget build(BuildContext context) {
    final stamp = ref.watch(activeSessionStampProvider);
    final ws = ref.watch(subscriptionWorkspaceControllerProvider.select(
      (state) => (
        lastSelectedId: state.lastSelectedId,
        filter: state.filter,
        query: state.isSearching ? state.searchDraft : state.searchQuery,
      ),
    ));
    final data = ref.watch(bootstrapControllerProvider).data;
    final subs = data?.subscriptions ?? const [];
    final timezone = data?.timezone ?? 'Asia/Shanghai';
    final semantic = context.semantic;

    final selectedId = widget.routeSelectedId;

    return LayoutBuilder(
      builder: (context, constraints) {
        final showDetailPane = useDetailPaneFor(constraints.maxWidth);
        if (!showDetailPane) {
          if (widget.isDetailRoute &&
              selectedId != null &&
              selectedId.isNotEmpty) {
            return SubscriptionDetailScreen(
              key: ValueKey('phone_detail_${stamp?.serverId}_$selectedId'),
              subscriptionId: selectedId,
              onDeleted: (_) => _navigateToList(),
              onNotFoundBack: _navigateToList,
            );
          }
          return SubscriptionsScreen(
            initialQuick: widget.initialQuick,
            selectedId: ws.lastSelectedId,
            embeddedInWorkspace: false,
            onSelect: _navigateToDetail,
            onDeleted: (_) => _navigateToList(),
          );
        }

        final existsInAll =
            selectedId != null && subs.any((s) => s.id == selectedId);
        final outOfFilterHint = existsInAll &&
            !SubscriptionListSnapshot.build(
              subscriptions: subs,
              serverCategories: data?.categories ?? const [],
              timezone: timezone,
            ).filterAndSort(filter: ws.filter, query: ws.query)
                .any((item) => item.subscription.id == selectedId);

        final existingMetrics = ShellLayoutScope.maybeOf(context);
        final list = SubscriptionsScreen(
          initialQuick: widget.initialQuick,
          selectedId: selectedId,
          embeddedInWorkspace: true,
          onSelect: _navigateToDetail,
          onDeleted: (deletedId) {
            // 平板分栏：仅当删除的是当前打开的详情项时清空右侧选中项。
            if (selectedId != null && selectedId == deletedId) {
              _navigateToList();
            }
          },
        );

        return Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: Row(
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.42).clamp(360.0, 480.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(color: semantic.border, width: 0.8),
                    ),
                  ),
                  child: existingMetrics != null
                      ? ShellLayoutScope(metrics: existingMetrics, child: list)
                      : list,
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  child: selectedId == null
                      ? PageStateView.empty(
                          icon: Icons.touch_app_outlined,
                          title: '选择一条订阅查看详情',
                          description: '在左侧列表中点击任意条目即可在此查看到期时间、提醒规则与续费记录。',
                        )
                      : SubscriptionDetailBody(
                          key: ValueKey(
                            'wide_detail_${stamp?.serverId}_$selectedId',
                          ),
                          subscriptionId: selectedId,
                          embedded: true,
                          outOfFilterHint: outOfFilterHint,
                          onClearFilter: outOfFilterHint
                              ? _clearFilterAndQuery
                              : null,
                          onDeleted: (_) => _navigateToList(),
                          onNotFoundBack: _navigateToList,
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
