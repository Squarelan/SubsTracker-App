import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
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
    this.scrollOffset = 0,
    this.isQuickDrilldown = false,
    this.savedFilterBeforeQuick,
    this.savedQueryBeforeQuick,
    this.lastSelectedId,
  });

  final SubscriptionFilterState filter;
  final String searchQuery;
  final double scrollOffset;
  final bool isQuickDrilldown;
  final SubscriptionFilterState? savedFilterBeforeQuick;
  final String? savedQueryBeforeQuick;
  final String? lastSelectedId;

  SubscriptionWorkspaceState copyWith({
    SubscriptionFilterState? filter,
    String? searchQuery,
    double? scrollOffset,
    bool? isQuickDrilldown,
    SubscriptionFilterState? savedFilterBeforeQuick,
    bool clearSavedFilter = false,
    String? savedQueryBeforeQuick,
    bool clearSavedQuery = false,
    String? lastSelectedId,
    bool clearLastSelectedId = false,
  }) {
    return SubscriptionWorkspaceState(
      filter: filter ?? this.filter,
      searchQuery: searchQuery ?? this.searchQuery,
      scrollOffset: scrollOffset ?? this.scrollOffset,
      isQuickDrilldown: isQuickDrilldown ?? this.isQuickDrilldown,
      savedFilterBeforeQuick: clearSavedFilter
          ? null
          : (savedFilterBeforeQuick ?? this.savedFilterBeforeQuick),
      savedQueryBeforeQuick: clearSavedQuery
          ? null
          : (savedQueryBeforeQuick ?? this.savedQueryBeforeQuick),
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

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void setScrollOffset(double offset) {
    final safe = offset < 0 ? 0.0 : offset;
    if ((state.scrollOffset - safe).abs() < 0.5) return;
    state = state.copyWith(scrollOffset: safe);
  }

  void setLastSelectedId(String? id) {
    state = state.copyWith(
      lastSelectedId: id,
      clearLastSelectedId: id == null,
    );
  }

  void clearFilterAndQuery() {
    state = state.copyWith(
      filter: const SubscriptionFilterState(),
      searchQuery: '',
      isQuickDrilldown: false,
      clearSavedFilter: true,
      clearSavedQuery: true,
    );
  }

  void enterQuickDrilldown(String quick) {
    if (quick != 'due7') return;
    final savedFilter = state.isQuickDrilldown
        ? state.savedFilterBeforeQuick
        : state.filter;
    final savedQuery = state.isQuickDrilldown
        ? state.savedQueryBeforeQuick
        : state.searchQuery;
    state = state.copyWith(
      filter: state.filter.copyWith(tab: SubscriptionQuickTab.dueSoon),
      isQuickDrilldown: true,
      savedFilterBeforeQuick: savedFilter,
      savedQueryBeforeQuick: savedQuery,
    );
  }

  void exitQuickDrilldown() {
    if (!state.isQuickDrilldown) return;
    state = state.copyWith(
      filter: state.savedFilterBeforeQuick ?? const SubscriptionFilterState(),
      searchQuery: state.savedQueryBeforeQuick ?? '',
      isQuickDrilldown: false,
      clearSavedFilter: true,
      clearSavedQuery: true,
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

  @override
  Widget build(BuildContext context) {
    final stamp = ref.watch(activeSessionStampProvider);
    final ws = ref.watch(subscriptionWorkspaceControllerProvider);
    final data = ref.watch(bootstrapControllerProvider).data;
    final subs = data?.subscriptions ?? const [];
    final timezone = data?.timezone ?? 'Asia/Shanghai';
    final semantic = context.semantic;

    final snapshot = SubscriptionListSnapshot.build(
      subscriptions: subs,
      serverCategories: data?.categories ?? const [],
      timezone: timezone,
    );
    final filtered = snapshot.filterAndSort(
      filter: ws.filter,
      query: ws.searchQuery,
    );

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
              onDeleted: _navigateToList,
              onNotFoundBack: _navigateToList,
            );
          }
          return SubscriptionsScreen(
            initialQuick: widget.initialQuick,
            selectedId: ws.lastSelectedId,
            embeddedInWorkspace: false,
            onSelect: _navigateToDetail,
            onDeleted: _navigateToList,
          );
        }

        final existsInAll =
            selectedId != null && subs.any((s) => s.id == selectedId);
        final visibleInFiltered = selectedId != null &&
            filtered.any((item) => item.subscription.id == selectedId);
        final outOfFilterHint = existsInAll && !visibleInFiltered;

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
                  child: SubscriptionsScreen(
                    initialQuick: widget.initialQuick,
                    selectedId: selectedId,
                    embeddedInWorkspace: true,
                    onSelect: _navigateToDetail,
                    onDeleted: () {
                      if (selectedId != null) {
                        _navigateToList();
                      }
                    },
                  ),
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
                          onDeleted: _navigateToList,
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
