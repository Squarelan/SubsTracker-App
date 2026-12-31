import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/adaptive_sheet.dart';
import '../../../core/widgets/glass_action.dart';
import '../subscription_list_model.dart';

/// X03 筛选与排序草稿面板（V2 规范）：
/// - 采用 [AdaptiveSheet] 三分结构：固定标题/重置、可滚动筛选选项、固定取消/应用；
/// - 草稿与已应用条件彻底分离，重置只改草稿，取消/遮罩/返回均丢弃草稿；
/// - 实时显示命中条数；跨币种时禁用金额排序并给出说明。
Future<SubscriptionFilterState?> showSubscriptionFilterSheet(
  BuildContext context, {
  required SubscriptionFilterState current,
  required List<String> categories,
  required bool canSortByAmount,
  String? singleCurrencyCode,
  SubscriptionListSnapshot? snapshot,
  String activeQuery = '',
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<SubscriptionFilterState>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SubscriptionFilterSheet(
      current: current,
      categories: categories,
      canSortByAmount: canSortByAmount,
      singleCurrencyCode: singleCurrencyCode,
      snapshot: snapshot,
      activeQuery: activeQuery,
    ),
  );
}

class _SubscriptionFilterSheet extends StatefulWidget {
  const _SubscriptionFilterSheet({
    required this.current,
    required this.categories,
    required this.canSortByAmount,
    this.singleCurrencyCode,
    this.snapshot,
    this.activeQuery = '',
  });

  final SubscriptionFilterState current;
  final List<String> categories;
  final bool canSortByAmount;
  final String? singleCurrencyCode;
  final SubscriptionListSnapshot? snapshot;
  final String activeQuery;

  @override
  State<_SubscriptionFilterSheet> createState() =>
      _SubscriptionFilterSheetState();
}

class _SubscriptionFilterSheetState extends State<_SubscriptionFilterSheet> {
  late SubscriptionFilterState _draft;

  @override
  void initState() {
    super.initState();
    _draft = widget.current;
  }

  int? get _liveMatchCount {
    final snap = widget.snapshot;
    if (snap == null) return null;
    return snap.filterAndSort(filter: _draft, query: widget.activeQuery).length;
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final matchCount = _liveMatchCount;
    final queryHint = widget.activeQuery.trim();
    final subtitle = matchCount != null
        ? (queryHint.isNotEmpty
            ? '关键字「$queryHint」· 实时命中 $matchCount 项'
            : '实时命中 $matchCount 项')
        : null;

    return AdaptiveSheet(
      title: '筛选与排序',
      subtitle: subtitle,
      trailing: TextButton(
        key: const Key('filter_reset_button'),
        onPressed: () {
          HapticFeedback.selectionClick();
          setState(() {
            _draft = SubscriptionFilterState(tab: widget.current.tab);
          });
        },
        child: const Text('重置'),
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '排序方式',
            style: TextStyle(fontSize: 13, color: semantic.secondaryText),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('到期日最近'),
                selected: _draft.sortOrder == SubscriptionSortOrder.expiryAsc,
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(
                    sortOrder: SubscriptionSortOrder.expiryAsc,
                  ),
                ),
              ),
              ChoiceChip(
                label: const Text('名称 A–Z'),
                selected: _draft.sortOrder == SubscriptionSortOrder.nameAsc,
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(
                    sortOrder: SubscriptionSortOrder.nameAsc,
                  ),
                ),
              ),
              ChoiceChip(
                label: Text(
                  widget.singleCurrencyCode != null
                      ? '金额高到低（${widget.singleCurrencyCode}）'
                      : '金额高到低',
                ),
                selected: _draft.sortOrder == SubscriptionSortOrder.amountDesc,
                onSelected: widget.canSortByAmount
                    ? (_) => setState(
                          () => _draft = _draft.copyWith(
                            sortOrder: SubscriptionSortOrder.amountDesc,
                          ),
                        )
                    : null,
              ),
            ],
          ),
          if (!widget.canSortByAmount) ...[
            const SizedBox(height: 6),
            Text(
              '当前包含多种币种且无统一本地换算汇率，已禁用金额排序以免误导。',
              style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            '周期模式',
            style: TextStyle(fontSize: 13, color: semantic.secondaryText),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('全部模式'),
                selected: _draft.mode == null,
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(clearMode: true),
                ),
              ),
              ChoiceChip(
                label: const Text('循环订阅'),
                selected: _draft.mode == 'cycle',
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(mode: 'cycle'),
                ),
              ),
              ChoiceChip(
                label: const Text('到期重置'),
                selected: _draft.mode == 'reset',
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(mode: 'reset'),
                ),
              ),
              ChoiceChip(
                label: const Text('一次性'),
                selected: _draft.mode == 'once',
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(mode: 'once'),
                ),
              ),
              ChoiceChip(
                label: const Text('永久买断'),
                selected: _draft.mode == 'lifetime',
                onSelected: (_) => setState(
                  () => _draft = _draft.copyWith(mode: 'lifetime'),
                ),
              ),
            ],
          ),
          if (widget.categories.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              '分类',
              style: TextStyle(fontSize: 13, color: semantic.secondaryText),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('全部分类'),
                  selected: _draft.category == null,
                  onSelected: (_) => setState(
                    () => _draft = _draft.copyWith(clearCategory: true),
                  ),
                ),
                ...widget.categories.map(
                  (cat) => ChoiceChip(
                    label: Text(cat),
                    selected: _draft.category == cat,
                    onSelected: (_) => setState(
                      () => _draft = _draft.copyWith(category: cat),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      footer: Row(
        children: [
          Expanded(
            child: GlassCapsuleButton(
              label: '取消',
              tone: GlassActionTone.neutral,
              size: GlassCapsuleSize.primary,
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: GlassCapsuleButton(
              key: const Key('filter_apply_button'),
              label: matchCount != null ? '应用筛选（$matchCount）' : '应用筛选',
              tone: GlassActionTone.accent,
              size: GlassCapsuleSize.primary,
              expand: true,
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop(_draft);
              },
            ),
          ),
        ],
      ),
    );
  }
}
