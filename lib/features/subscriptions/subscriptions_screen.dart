import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/domain/lunar.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import 'widgets/renew_sheet.dart';

enum _SubQuickFilter { allActive, expiringSoon, overdue, inactive }

class SubscriptionsScreen extends ConsumerStatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  ConsumerState<SubscriptionsScreen> createState() =>
      _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends ConsumerState<SubscriptionsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  _SubQuickFilter _filter = _SubQuickFilter.allActive;
  String? _selectedCategory;
  String? _selectedMode; // null | 'cycle' | 'reset'

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int _daysUntil(Subscription sub, String timezone) {
    final exp = sub.parsedExpiryDate;
    if (exp == null) return 9999;
    return daysBetweenInTimezone(DateTime.now().toUtc(), exp, timezone);
  }

  Future<void> _showActionsSheet(Subscription sub, String timezone) async {
    final semantic = context.semantic;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: semantic.cardSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: semantic.border)),
          ),
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: semantic.fill2,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    sub.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              ListTile(
                leading: const Icon(Icons.autorenew_rounded),
                title: const Text('续订'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  showRenewSheet(context, ref, sub, timezone);
                },
              ),
              ListTile(
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('发送测试通知'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _testNotify(sub);
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('编辑'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push('/subscriptions/${Uri.encodeComponent(sub.id)}/edit', extra: sub);
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: const Text('克隆订阅'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  context.push('/subscriptions/new', extra: sub);
                },
              ),
              ListTile(
                leading: Icon(
                  sub.isActive
                      ? Icons.pause_circle_outline_rounded
                      : Icons.play_circle_outline_rounded,
                ),
                title: Text(sub.isActive ? '停用' : '启用'),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _toggleStatus(sub);
                },
              ),
              ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: semantic.danger),
                title: Text('删除', style: TextStyle(color: semantic.danger)),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _confirmDelete(sub);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _testNotify(Subscription sub) async {
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      final msg = await repo.testNotify(sub.id);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('测试失败：$e')));
      }
    }
  }

  Future<void> _toggleStatus(Subscription sub) async {
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.toggleStatus(sub.id, !sub.isActive);
      HapticFeedback.lightImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(sub.isActive ? '已停用 ${sub.name}' : '已启用 ${sub.name}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('切换失败：$e')));
      }
    }
  }

  Future<void> _confirmDelete(Subscription sub) async {
    final semantic = context.semantic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除订阅'),
        content: Text('确定删除「${sub.name}」吗？关联的提醒规则也会一并清除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: semantic.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.delete(sub.id);
      HapticFeedback.mediumImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除 ${sub.name}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(bootstrapControllerProvider);
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final data = view.data;
    final timezone = data?.timezone ?? 'Asia/Shanghai';
    final showLunarGlobal = data?.config.showLunar ?? false;
    final subs = data?.subscriptions ?? const <Subscription>[];
    final categories = <String>{
      ...?data?.categories,
      ...subs.map((s) => s.category).where((c) => c.trim().isNotEmpty),
    }.toList()
      ..sort();

    final overdueCount = subs
        .where((s) => s.isActive && _daysUntil(s, timezone) < 0)
        .length;
    final expiringCount = subs.where((s) {
      if (!s.isActive) return false;
      final d = _daysUntil(s, timezone);
      return d >= 0 && d <= 7;
    }).length;
    final activeCount = subs.where((s) => s.isActive).length;
    final inactiveCount = subs.where((s) => !s.isActive).length;

    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = subs.where((s) {
      final passQuick = switch (_filter) {
        _SubQuickFilter.allActive => s.isActive,
        _SubQuickFilter.expiringSoon =>
          s.isActive && _daysUntil(s, timezone) >= 0 && _daysUntil(s, timezone) <= 7,
        _SubQuickFilter.overdue => s.isActive && _daysUntil(s, timezone) < 0,
        _SubQuickFilter.inactive => !s.isActive,
      };
      if (!passQuick) return false;
      if (_selectedCategory != null && s.category != _selectedCategory) {
        return false;
      }
      if (_selectedMode != null && s.subscriptionMode != _selectedMode) {
        return false;
      }
      if (query.isNotEmpty) {
        final haystack =
            '${s.name} ${s.category} ${s.customType} ${s.notes}'.toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) =>
          _daysUntil(a, timezone).compareTo(_daysUntil(b, timezone)));

    return Scaffold(
      appBar: AppBar(
        title: const Text('订阅'),
        actions: [
          if (view.isRefreshing)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: '刷新',
              onPressed: () =>
                  ref.read(bootstrapControllerProvider.notifier).refresh(),
            ),
        ],
      ),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: context.useSideRail ? 12 : 78),
        child: Tooltip(
          message: '新建订阅',
          child: LiquidGlassSurface(
            borderRadius: null,
            interactive: true,
            tintColor: theme.colorScheme.primary,
            tintAlpha: theme.brightness == Brightness.dark ? 0.52 : 0.72,
            child: Material(
              key: const Key('add_subscription_fab'),
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  HapticFeedback.lightImpact();
                  context.push('/subscriptions/new');
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, color: Colors.white, size: 22),
                      SizedBox(width: 6),
                      Text(
                        '新建',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(bootstrapControllerProvider.notifier).refresh(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (view.offlineError != null && data != null)
              SliverToBoxAdapter(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: semantic.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: semantic.amber.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.cloud_off_rounded,
                          size: 16, color: semantic.amber),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '当前展示离线缓存（${view.offlineError}）',
                          style: TextStyle(fontSize: 12.5, color: semantic.amber),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  key: const Key('subscriptions_search_field'),
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '搜索名称 / 分类 / 备注',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                          )
                        : null,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _FilterChipItem(
                      label: '活跃',
                      count: activeCount,
                      selected: _filter == _SubQuickFilter.allActive,
                      onTap: () =>
                          setState(() => _filter = _SubQuickFilter.allActive),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '7 天内',
                      count: expiringCount,
                      accentColor: semantic.amber,
                      selected: _filter == _SubQuickFilter.expiringSoon,
                      onTap: () => setState(
                          () => _filter = _SubQuickFilter.expiringSoon),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '已逾期',
                      count: overdueCount,
                      accentColor: semantic.danger,
                      selected: _filter == _SubQuickFilter.overdue,
                      onTap: () =>
                          setState(() => _filter = _SubQuickFilter.overdue),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '已停用',
                      count: inactiveCount,
                      selected: _filter == _SubQuickFilter.inactive,
                      onTap: () =>
                          setState(() => _filter = _SubQuickFilter.inactive),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    _SmallFilterPill(
                      label: _selectedMode == 'cycle'
                          ? '模式：循环'
                          : _selectedMode == 'reset'
                              ? '模式：重置'
                              : '全部模式',
                      selected: _selectedMode != null,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _selectedMode = switch (_selectedMode) {
                            null => 'cycle',
                            'cycle' => 'reset',
                            _ => null,
                          };
                        });
                      },
                    ),
                    if (categories.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      _SmallFilterPill(
                        label: '全部分类',
                        selected: _selectedCategory == null,
                        onTap: () => setState(() => _selectedCategory = null),
                      ),
                      ...categories.map(
                        (cat) => Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: _SmallFilterPill(
                            label: cat,
                            selected: _selectedCategory == cat,
                            onTap: () => setState(
                              () => _selectedCategory =
                                  _selectedCategory == cat ? null : cat,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            if (data == null && view.isRefreshing)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (data == null && view.offlineError != null)
              SliverFillRemaining(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cloud_off_rounded,
                            size: 40, color: semantic.tertiaryText),
                        const SizedBox(height: 12),
                        Text(
                          view.offlineError!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: semantic.secondaryText),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => ref
                              .read(bootstrapControllerProvider.notifier)
                              .refresh(),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (filtered.isEmpty)
              SliverFillRemaining(
                child: Center(
                  child: Text(
                    '当前筛选下暂无订阅',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: semantic.tertiaryText,
                    ),
                  ),
                ),
              )
            else
              SliverLayoutBuilder(
                builder: (context, sliverConstraints) {
                  final availW = sliverConstraints.crossAxisExtent;
                  final hPad = context.contentHorizontalPadding;
                  final innerW = availW - hPad * 2;
                  final bottomPad = context.useSideRail ? 96.0 : 152.0;

                  if (innerW >= 680) {
                    final cols = innerW >= 1040 ? 3 : 2;
                    return SliverPadding(
                      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          mainAxisExtent: 106,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final sub = filtered[index];
                            return _SubscriptionCard(
                              subscription: sub,
                              timezone: timezone,
                              daysRemaining: _daysUntil(sub, timezone),
                              showLunar: sub.useLunar || showLunarGlobal,
                              onTap: () => context.push(
                                '/subscriptions/${Uri.encodeComponent(sub.id)}',
                              ),
                              onMoreActions: () {
                                HapticFeedback.lightImpact();
                                _showActionsSheet(sub, timezone);
                              },
                            );
                          },
                          childCount: filtered.length,
                        ),
                      ),
                    );
                  }

                  return SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                    sliver: SliverList.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final sub = filtered[index];
                        return Dismissible(
                          key: ValueKey('sub-${sub.id}'),
                          background: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: BoxDecoration(
                              color: semantic.onlineSoft,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.autorenew_rounded,
                                    color: semantic.online),
                                const SizedBox(width: 8),
                                Text(
                                  '续订',
                                  style: TextStyle(
                                    color: semantic.online,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          secondaryBackground: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: BoxDecoration(
                              color: semantic.amberSoft,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text(
                                  '更多操作',
                                  style: TextStyle(
                                    color: semantic.amber,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(Icons.more_horiz_rounded,
                                    color: semantic.amber),
                              ],
                            ),
                          ),
                          confirmDismiss: (direction) async {
                            HapticFeedback.lightImpact();
                            if (direction == DismissDirection.startToEnd) {
                              await showRenewSheet(context, ref, sub, timezone);
                            } else {
                              await _showActionsSheet(sub, timezone);
                            }
                            return false;
                          },
                          child: _SubscriptionCard(
                            subscription: sub,
                            timezone: timezone,
                            daysRemaining: _daysUntil(sub, timezone),
                            showLunar: sub.useLunar || showLunarGlobal,
                            onTap: () => context.push(
                              '/subscriptions/${Uri.encodeComponent(sub.id)}',
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  const _FilterChipItem({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.accentColor,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final activeColor = accentColor ?? theme.colorScheme.primary;
    return ChoiceChip(
      label: Text('$label $count'),
      selected: selected,
      onSelected: (_) {
        HapticFeedback.selectionClick();
        onTap();
      },
      selectedColor: activeColor.withValues(alpha: 0.16),
      side: BorderSide(color: selected ? activeColor : semantic.border),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? activeColor : semantic.secondaryText,
      ),
      showCheckmark: false,
    );
  }
}

class _SmallFilterPill extends StatelessWidget {
  const _SmallFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final primary = Theme.of(context).colorScheme.primary;
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      visualDensity: VisualDensity.compact,
      showCheckmark: false,
      side: BorderSide(color: selected ? primary : semantic.border),
      selectedColor: primary.withValues(alpha: 0.14),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        color: selected ? primary : semantic.secondaryText,
      ),
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    required this.subscription,
    required this.timezone,
    required this.daysRemaining,
    required this.showLunar,
    required this.onTap,
    this.onMoreActions,
  });

  final Subscription subscription;
  final String timezone;
  final int daysRemaining;
  final bool showLunar;
  final VoidCallback onTap;
  final VoidCallback? onMoreActions;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);

    final (badgeColor, badgeBg, statusText) = !subscription.isActive
        ? (semantic.tertiaryText, semantic.fill2, '已停用')
        : daysRemaining < 0
            ? (
                semantic.danger,
                semantic.dangerSoft,
                formatExpiryCountdown(daysRemaining),
              )
            : daysRemaining <= 7
                ? (
                    semantic.amber,
                    semantic.amberSoft,
                    formatExpiryCountdown(daysRemaining),
                  )
                : (
                    semantic.online,
                    semantic.onlineSoft,
                    formatExpiryCountdown(daysRemaining),
                  );

    final exp = subscription.parsedExpiryDate;
    final expText = exp != null ? formatDateInTimezone(exp, timezone) : '-';
    String? lunarText;
    if (showLunar && exp != null) {
      final local = dateInTimezone(exp, timezone);
      final l = LunarCalendar.solar2lunar(local.year, local.month, local.day);
      lunarText = l != null ? '${l.monthStr}${l.dayStr}' : null;
    }

    final amountText = subscription.amount != null
        ? formatAmount(subscription.amount, currency: subscription.currency)
        : '';

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            subscription.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontSize: 15.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (subscription.useLunar) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: semantic.fill2,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '农历',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: semantic.secondaryText,
                              ),
                            ),
                          ),
                        ],
                        if (subscription.subscriptionMode == 'reset') ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: semantic.fill2,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '重置',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: semantic.secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [
                        lunarText != null ? '$expText ($lunarText)' : expText,
                        subscription.periodLabel,
                        if (subscription.category.isNotEmpty)
                          subscription.category,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: semantic.tertiaryText,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (amountText.isNotEmpty)
                    Text(
                      amountText,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
              if (onMoreActions != null) ...[
                const SizedBox(width: 2),
                IconButton(
                  tooltip: '更多操作',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: semantic.tertiaryText,
                  ),
                  onPressed: onMoreActions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
