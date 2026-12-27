import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/collapsing_header.dart';
import '../subscription_list_model.dart';

/// 订阅浏览态折叠头部：
/// - 展开态显示大标题（30sp）、同步摘要、搜索入口框；
/// - 紧凑态收为 20sp 标题 + 数量徽章 + 搜索图标按钮，筛选 / 新建 / 更多菜单始终固定可点；
/// - 新建已移至右上角（保留 `Key('add_subscription_fab')` 与「新建订阅」语义标签），不再悬浮遮挡列表。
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
        IconButton(
          key: const Key('compact_search_button'),
          tooltip: '搜索订阅',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.search_rounded),
          onPressed: onEnterSearch,
        ),
      ],
      actions: [
        IconButton(
          tooltip: '筛选与排序',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Badge(
            isLabelVisible: filter.activeExtraCount > 0,
            label: Text('${filter.activeExtraCount}'),
            child: const Icon(Icons.tune_rounded),
          ),
          onPressed: onOpenFilter,
        ),
        IconButton(
          key: const Key('add_subscription_fab'),
          tooltip: '新建订阅',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const Icon(Icons.add_rounded, size: 26),
          onPressed: onAdd,
        ),
        PopupMenuButton<String>(
          tooltip: '更多操作',
          icon: isRefreshing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.more_vert_rounded),
          onSelected: (value) {
            if (value == 'refresh') onRefresh();
          },
          itemBuilder: (_) => const [
            PopupMenuItem<String>(
              value: 'refresh',
              child: Row(
                children: [
                  Icon(Icons.refresh_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('刷新'),
                ],
              ),
            ),
          ],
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

/// 订阅搜索编辑态顶部栏（主导航自动隐藏，输入实时预览，不发后端搜索请求）。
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
                IconButton(
                  tooltip: '取消搜索',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: onCancel,
                ),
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
                IconButton(
                  tooltip: '筛选与排序',
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Badge(
                    isLabelVisible: filter.activeExtraCount > 0,
                    label: Text('${filter.activeExtraCount}'),
                    child: const Icon(Icons.tune_rounded),
                  ),
                  onPressed: onOpenFilter,
                ),
                TextButton(
                  key: const Key('search_cancel_button'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: onCancel,
                  child: const Text('取消'),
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
