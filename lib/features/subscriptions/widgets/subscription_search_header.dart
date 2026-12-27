import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/navigation_preferences.dart';
import '../../../core/widgets/adaptive_page_scaffold.dart';
import '../../../core/widgets/collapsing_header.dart';
import '../../../core/widgets/glass_action.dart';
import '../../../core/widgets/glass_action_menu.dart';
import '../subscription_list_model.dart';

/// 订阅浏览态折叠头部（V3 液态玻璃按钮）：
/// - 展开态显示大标题（30sp）、同步摘要、搜索入口框；
/// - 紧凑态收为 20sp 标题 + 数量徽章 + 搜索圆钮（当底栏未提供搜索时）；
/// - 筛选、新建、更多使用统一 [GlassIconButton] / [GlassActionMenuButton]；
/// - 更多菜单内含刷新、底栏与液态玻璃设置以及被隐藏的主导航入口。
class SubscriptionBrowseHeaderSliver extends StatelessWidget {
  const SubscriptionBrowseHeaderSliver({
    super.key,
    required this.subtitle,
    required this.filteredCount,
    required this.filter,
    required this.isRefreshing,
    required this.horizontalPadding,
    required this.forceCompact,
    required this.onEnterSearch,
    required this.onOpenFilter,
    required this.onAdd,
    required this.onRefresh,
  });

  final String? subtitle;
  final int filteredCount;
  final SubscriptionFilterState filter;
  final bool isRefreshing;
  final double horizontalPadding;
  final bool forceCompact;
  final VoidCallback onEnterSearch;
  final VoidCallback onOpenFilter;
  final VoidCallback onAdd;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final metrics = ShellLayoutScope.maybeOf(context);
    final dockHandlesSearch =
        metrics != null && metrics.effectiveSearch != DockSearch.top;
    final hiddenIds = metrics?.hiddenIds ?? const <DockId>{};
    final router = GoRouter.maybeOf(context);

    final menuActions = <GlassMenuAction>[
      GlassMenuAction(
        id: 'refresh',
        label: '刷新',
        icon: Icons.refresh_rounded,
        onSelected: onRefresh,
      ),
      if (router != null)
        GlassMenuAction(
          id: 'nav_settings',
          label: '底栏与液态玻璃',
          icon: Icons.auto_awesome_mosaic_outlined,
          onSelected: () => router.push('/settings/navigation'),
        ),
      if (router != null)
        for (final id in hiddenIds)
          GlassMenuAction(
            id: 'hidden_${id.name}',
            label: defaultLabelForDockId(id),
            icon: id == DockId.dashboard
                ? Icons.analytics_outlined
                : Icons.receipt_long_outlined,
            badgeText: '已隐藏',
            onSelected: () => router.go(routeForDockId(id)),
          ),
    ];

    return MiuixCollapsingHeaderSliver(
      title: '订阅',
      subtitle: subtitle,
      forceCompact: forceCompact,
      horizontalPadding: horizontalPadding,
      expandedBottomHeight: 54.0,
      compactBadge: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: semantic.fill2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$filteredCount 项',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: semantic.secondaryText,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      compactOnlyActions: [
        if (!dockHandlesSearch)
          GlassIconButton(
            key: const Key('compact_search_button'),
            tooltip: '搜索订阅',
            icon: Icons.search_rounded,
            onPressed: onEnterSearch,
          ),
      ],
      actions: [
        GlassIconButton(
          tooltip: '筛选与排序',
          icon: Icons.tune_rounded,
          badgeCount: filter.activeExtraCount,
          onPressed: onOpenFilter,
        ),
        GlassIconButton(
          key: const Key('add_subscription_fab'),
          tooltip: '新建订阅',
          icon: Icons.add_rounded,
          iconSize: 23,
          tone: GlassActionTone.accent,
          onPressed: onAdd,
        ),
        GlassActionMenuButton(
          tooltip: '更多操作',
          loading: isRefreshing,
          actions: menuActions,
        ),
      ],
      expandedBottom: Semantics(
        button: true,
        label: '搜索名称、分类或备注',
        child: Material(
          color: semantic.fill1,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: const Key('subscriptions_search_field'),
            borderRadius: BorderRadius.circular(16),
            onTap: onEnterSearch,
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: semantic.border, width: 0.7),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: semantic.tertiaryText,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '搜索名称、分类或备注',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        color: theme.brightness == Brightness.dark
                            ? semantic.secondaryText
                            : semantic.tertiaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 订阅搜索编辑态顶部栏（主导航自动隐藏，仅左侧一个退出入口，独立清空输入）。
class SubscriptionSearchActiveHeader extends StatelessWidget {
  const SubscriptionSearchActiveHeader({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.draftQuery,
    required this.resultCount,
    required this.filter,
    required this.horizontalPadding,
    required this.onDraftChanged,
    required this.onClearInput,
    required this.onSubmit,
    required this.onCancel,
    required this.onOpenFilter,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String draftQuery;
  final int resultCount;
  final SubscriptionFilterState filter;
  final double horizontalPadding;
  final ValueChanged<String> onDraftChanged;
  final VoidCallback onClearInput;
  final VoidCallback onSubmit;
  final VoidCallback onCancel;
  final VoidCallback onOpenFilter;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final topPad = MediaQuery.paddingOf(context).top;

    final metaParts = <String>[
      if (filter.category != null) filter.category!,
      if (filter.mode != null) filter.mode == 'cycle' ? '循环' : '重置',
      if (filter.sortOrder == SubscriptionSortOrder.nameAsc) '按名称',
      if (filter.sortOrder == SubscriptionSortOrder.amountDesc) '按金额',
      '实时结果 · $resultCount 项',
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(color: semantic.border, width: 0.7),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          (horizontalPadding - 10).clamp(4.0, 16.0),
          topPad + 8,
          (horizontalPadding - 8).clamp(4.0, 16.0),
          10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                GlassIconButton(
                  key: const Key('search_cancel_button'),
                  tooltip: '取消搜索',
                  icon: Icons.arrow_back_rounded,
                  onPressed: onCancel,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    key: const Key('subscriptions_search_field'),
                    controller: controller,
                    focusNode: focusNode,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: onDraftChanged,
                    onSubmitted: (_) => onSubmit(),
                    decoration: InputDecoration(
                      hintText: '搜索名称、分类或备注',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      suffixIcon: draftQuery.isNotEmpty
                          ? IconButton(
                              tooltip: '清空搜索',
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: onClearInput,
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                GlassIconButton(
                  tooltip: '筛选与排序',
                  icon: Icons.tune_rounded,
                  badgeCount: filter.activeExtraCount,
                  onPressed: onOpenFilter,
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 12, right: 8, top: 2),
              child: Text(
                metaParts.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: semantic.secondaryText,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
