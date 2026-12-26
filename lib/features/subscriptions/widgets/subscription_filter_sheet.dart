import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../subscription_list_model.dart';

/// X03 筛选与排序草稿面板：取消还原、应用生效；跨币种时禁用金额排序并给出说明。
Future<SubscriptionFilterState?> showSubscriptionFilterSheet(
  BuildContext context, {
  required SubscriptionFilterState current,
  required List<String> categories,
  required bool canSortByAmount,
  String? singleCurrencyCode,
}) {
  return showModalBottomSheet<SubscriptionFilterState>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _SubscriptionFilterSheet(
      current: current,
      categories: categories,
      canSortByAmount: canSortByAmount,
      singleCurrencyCode: singleCurrencyCode,
    ),
  );
}

class _SubscriptionFilterSheet extends StatefulWidget {
  const _SubscriptionFilterSheet({
    required this.current,
    required this.categories,
    required this.canSortByAmount,
    this.singleCurrencyCode,
  });

  final SubscriptionFilterState current;
  final List<String> categories;
  final bool canSortByAmount;
  final String? singleCurrencyCode;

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

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return SafeArea(
      top: false,
      child: LiquidGlassSheet(
        maxWidth: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '筛选与排序',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _draft = SubscriptionFilterState(tab: widget.current.tab);
                      });
                    },
                    child: const Text('重置'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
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
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        Navigator.of(context).pop(_draft);
                      },
                      child: const Text('应用筛选'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
