import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/subscription_icon.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/navigation_preferences.dart';
import '../../core/widgets/adaptive_page_scaffold.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'icon_sync_store.dart';
import 'subscription_list_model.dart';
import 'subscription_workspace.dart';
import 'widgets/renew_sheet.dart';
import 'widgets/subscription_actions_sheet.dart';
import 'widgets/subscription_filter_sheet.dart';
import 'widgets/subscription_icon_badge.dart';
import 'widgets/subscription_row.dart';
import 'widgets/subscription_search_header.dart';

/// P03 订阅首页（Miuix V2）：
/// - 单一折叠头部在「浏览顶部 / 紧凑态 / 搜索编辑态」之间连续切换；
/// - 共享一份已提交查询与独立搜索草稿、筛选草稿、进入前锚点快照；
/// - 底部留白严格消费 [ShellLayoutScope]，不再各自硬编码 160 / 92 / 78；
/// - 切服时自动清空查询、筛选、锚点与滚动位置。
class SubscriptionsScreen extends ConsumerStatefulWidget {
  const SubscriptionsScreen({
    super.key,
    this.selectedId,
    this.onSelect,
    this.initialQuick,
    this.embeddedInWorkspace = false,
    this.onDeleted,
  });

  final String? selectedId;
  final ValueChanged<String>? onSelect;
  final String? initialQuick;
  final bool embeddedInWorkspace;
  final void Function(String deletedId)? onDeleted;

  @override
  ConsumerState<SubscriptionsScreen> createState() =>
      _SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends ConsumerState<SubscriptionsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  final Map<String, GlobalKey> _rowKeys = {};
  SessionStamp? _lastStamp;
  bool _scrollRestored = false;
  bool _pendingAnchorRestore = false;
  bool _suppressSyncScheduled = false;
  bool? _lastSuppressedValue;
  ShellChromeController? _shellChromeNotifier;

  @override
  void initState() {
    super.initState();
    _lastStamp = ref.read(activeSessionStampProvider);
    _shellChromeNotifier = ref.read(shellChromeProvider.notifier);
    final ws = ref.read(subscriptionWorkspaceControllerProvider);
    _searchCtrl.text = ws.isSearching ? ws.searchDraft : ws.searchQuery;
    _scrollCtrl.addListener(_onScrollChanged);

    if (widget.initialQuick == 'due7') {
      Future.microtask(() {
        if (!mounted) return;
        ref
            .read(subscriptionWorkspaceControllerProvider.notifier)
            .enterQuickDrilldown('due7');
      });
    }
    _scheduleScrollRestore();
  }

  GlobalKey _keyForRow(String id) =>
      _rowKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'sub_row_$id'));

  void _onScrollChanged() {
    if (!_scrollCtrl.hasClients || !mounted) return;
    final ws = ref.read(subscriptionWorkspaceControllerProvider);
    // 搜索编辑态下的临时滚动不覆盖进入搜索前的原浏览位置。
    if (ws.isSearching) return;
    ref
        .read(subscriptionWorkspaceControllerProvider.notifier)
        .setScrollOffset(_scrollCtrl.offset);
  }

  (String?, double) _captureTopVisibleAnchor(
    List<SubscriptionListItem> items,
  ) {
    if (!_scrollCtrl.hasClients) return (null, 0.0);
    final scrollBox = context.findRenderObject() as RenderBox?;
    if (scrollBox == null || !scrollBox.hasSize) return (null, 0.0);
    final topEdge = scrollBox.localToGlobal(Offset.zero).dy +
        MediaQuery.paddingOf(context).top +
        56.0;

    String? bestId;
    double bestOffset = 0.0;
    double bestDelta = double.infinity;

    for (final item in items) {
      final id = item.subscription.id;
      final key = _rowKeys[id];
      final ctx = key?.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final dy = box.localToGlobal(Offset.zero).dy;
      final bottom = dy + box.size.height;
      if (bottom <= topEdge) continue;
      final delta = (dy - topEdge).abs();
      if (delta < bestDelta) {
        bestDelta = delta;
        bestId = id;
        bestOffset = dy - topEdge;
      }
    }
    return (bestId, bestOffset);
  }

  void _scheduleScrollRestore() {
    if (_scrollRestored) return;
    _scrollRestored = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final ws = ref.read(subscriptionWorkspaceControllerProvider);
      if (ws.scrollOffset > 0) {
        final maxExtent = _scrollCtrl.position.maxScrollExtent;
        _scrollCtrl.jumpTo(ws.scrollOffset.clamp(0.0, maxExtent));
      }
    });
  }

  void _scheduleAnchorOrOffsetRestore(List<SubscriptionListItem> items) {
    if (_pendingAnchorRestore) return;
    _pendingAnchorRestore = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pendingAnchorRestore = false;
      if (!mounted || !_scrollCtrl.hasClients) return;
      final ws = ref.read(subscriptionWorkspaceControllerProvider);
      final targetOffset = ws.scrollOffset;
      final maxExtent = _scrollCtrl.position.maxScrollExtent;
      _scrollCtrl.jumpTo(targetOffset.clamp(0.0, maxExtent));

      // 若有锚点 ID，再次微调使其相对顶部误差 <= 4 逻辑像素。
      final anchorId = ws.anchorSubscriptionId;
      if (anchorId == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollCtrl.hasClients) return;
        final key = _rowKeys[anchorId];
        final ctx = key?.currentContext;
        final scrollBox = context.findRenderObject() as RenderBox?;
        if (ctx == null || scrollBox == null || !scrollBox.hasSize) return;
        final box = ctx.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        final topEdge = scrollBox.localToGlobal(Offset.zero).dy +
            MediaQuery.paddingOf(context).top +
            56.0;
        final actualRel = box.localToGlobal(Offset.zero).dy - topEdge;
        final diff = actualRel - ws.anchorRelativeOffset;
        if (diff.abs() > 1.0) {
          final next = (_scrollCtrl.offset + diff)
              .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
          _scrollCtrl.jumpTo(next);
        }
      });
    });
  }

  void _syncBottomNavSuppression(bool shouldSuppress) {
    if (widget.embeddedInWorkspace) return;
    if (_lastSuppressedValue == shouldSuppress || _suppressSyncScheduled) {
      return;
    }
    _lastSuppressedValue = shouldSuppress;
    _suppressSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _suppressSyncScheduled = false;
      if (!mounted || widget.embeddedInWorkspace) return;
      ref
          .read(shellChromeProvider.notifier)
          .setSuppressBottomNav(shouldSuppress);
    });
  }

  @override
  void didUpdateWidget(covariant SubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuick != oldWidget.initialQuick &&
        widget.initialQuick == 'due7') {
      Future.microtask(() {
        if (!mounted) return;
        ref
            .read(subscriptionWorkspaceControllerProvider.notifier)
            .enterQuickDrilldown('due7');
      });
    }
  }

  @override
  void dispose() {
    final chrome = _shellChromeNotifier;
    if (!widget.embeddedInWorkspace && _lastSuppressedValue == true && chrome != null) {
      // 离开订阅分支时恢复底栏可见（仅使用 initState 捕获的 notifier 引用，不在 dispose 中调用 ref）。
      Future.microtask(() {
        try {
          chrome.setSuppressBottomNav(false);
        } catch (_) {}
      });
    }
    _scrollCtrl.removeListener(_onScrollChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _resetForSessionSwitch() {
    _searchCtrl.clear();
    _rowKeys.clear();
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
  }

  String _formatSyncStatus(DateTime? dt, {String prefix = '同步于 '}) {
    if (dt == null) return '未同步';
    final l = dt.toLocal();
    final hm =
        '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    return '$prefix$hm';
  }

  void _enterSearchMode(List<SubscriptionListItem> currentItems) {
    final (anchorId, anchorOffset) = _captureTopVisibleAnchor(currentItems);
    final currentScroll = _scrollCtrl.hasClients ? _scrollCtrl.offset : 0.0;
    ref.read(subscriptionWorkspaceControllerProvider.notifier).enterSearch(
          anchorId: anchorId,
          anchorOffset: anchorOffset,
          currentScroll: currentScroll,
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocus.requestFocus();
    });
  }

  void _cancelSearchMode(List<SubscriptionListItem> allItems) {
    FocusManager.instance.primaryFocus?.unfocus();
    final ctrl = ref.read(subscriptionWorkspaceControllerProvider.notifier);
    ctrl.cancelSearch();
    final restored = ref.read(subscriptionWorkspaceControllerProvider);
    _searchCtrl.value = TextEditingValue(
      text: restored.searchQuery,
      selection: TextSelection.collapsed(offset: restored.searchQuery.length),
    );
    _scheduleAnchorOrOffsetRestore(allItems);

    final srcBranch =
        ref.read(shellChromeProvider.notifier).consumeSearchSourceBranch();
    if (srcBranch != null && srcBranch != 0) {
      final router = GoRouter.maybeOf(context);
      router?.go(routeForDockId(dockIdForBranch(srcBranch)));
    }
  }

  void _submitSearchMode() {
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(subscriptionWorkspaceControllerProvider.notifier).submitSearch();
  }

  Future<void> _openFilterSheet(
    SubscriptionFilterState currentFilter,
    SubscriptionListSnapshot snap,
    String activeQuery,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final next = await showSubscriptionFilterSheet(
      context,
      current: currentFilter,
      categories: snap.categories,
      canSortByAmount: snap.canSortByAmount,
      singleCurrencyCode: snap.singleCurrencyCode,
      snapshot: snap,
      activeQuery: activeQuery,
    );
    if (next != null && mounted) {
      ref
          .read(subscriptionWorkspaceControllerProvider.notifier)
          .setFilter(next);
    }
  }

  void _openItem(Subscription sub, List<SubscriptionListItem> currentItems) {
    final wsCtrl = ref.read(subscriptionWorkspaceControllerProvider.notifier);
    final ws = ref.read(subscriptionWorkspaceControllerProvider);
    if (ws.isSearching) {
      wsCtrl.submitSearch();
      FocusManager.instance.primaryFocus?.unfocus();
    } else {
      final (anchorId, anchorOffset) = _captureTopVisibleAnchor(currentItems);
      if (anchorId != null) {
        wsCtrl.setAnchor(anchorId, anchorOffset);
      }
    }
    wsCtrl.setLastSelectedId(sub.id);
    if (widget.onSelect != null) {
      widget.onSelect!(sub.id);
    } else {
      context.push('/subscriptions/${Uri.encodeComponent(sub.id)}');
    }
  }

  void _exitQuickDrilldown({bool navigateToSource = false}) {
    final ws = ref.read(subscriptionWorkspaceControllerProvider);
    final sourceRoute = ws.drilldownSourceRoute;
    final ctrl = ref.read(subscriptionWorkspaceControllerProvider.notifier);
    ctrl.exitQuickDrilldown();
    final restoredQuery =
        ref.read(subscriptionWorkspaceControllerProvider).searchQuery;
    if (_searchCtrl.text != restoredQuery) {
      _searchCtrl.text = restoredQuery;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      final selected = widget.selectedId;
      if (navigateToSource && sourceRoute != null && sourceRoute.isNotEmpty) {
        router.go(sourceRoute);
      } else if (widget.embeddedInWorkspace && selected != null) {
        router.go('/subscriptions/${Uri.encodeComponent(selected)}');
      } else {
        router.go('/subscriptions');
      }
    }
  }

  void _scrollToTopAndExpand() {
    if (!_scrollCtrl.hasClients) return;
    if (_scrollCtrl.offset <= 0.5) return;
    _scrollCtrl.animateTo(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _manualFlushIcons(String serverId) async {
    final repo = ref.read(subscriptionRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null || stamp.serverId != serverId) return;
    final store = ref.read(iconSyncStoreProvider);
    final summary = await store.flushPending(
      serverId,
      repo,
      expectedStamp: stamp,
      readCurrentStamp: () => ref.read(activeSessionStampProvider),
    );
    if (!mounted) return;
    ref.read(iconRevisionTickProvider.notifier).bump();
    if (summary.skipped) return;
    final msg = summary.conflicts > 0
        ? '同步完成：${summary.applied} 成功，${summary.conflicts} 冲突待处理'
        : (summary.failed > 0
            ? '同步部分失败：${summary.applied} 成功，${summary.failed} 待重试'
            : '已同步 ${summary.applied} 个订阅图标');
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _resolveIconConflictDialog(
    String serverId,
    IconConflictRecord conflict,
    Subscription? sub,
  ) async {
    final fields = sub != null
        ? [sub.name, sub.customType, sub.category]
        : const <String>[];
    final localResolved =
        resolveSubscriptionIcon(fields: fields, choice: conflict.localIcon);
    final serverResolved = conflict.serverState != null
        ? resolveSubscriptionIcon(
            fields: fields,
            choice: conflict.serverState!.icon,
          )
        : null;
    final overwrite = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('图标同步冲突'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(sub?.name ?? conflict.subscriptionId),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (serverResolved != null)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SubscriptionIconBadge(resolved: serverResolved, size: 48),
                      const SizedBox(height: 6),
                      Text('服务器 v${conflict.serverState!.revision}'),
                    ],
                  ),
                const Icon(Icons.compare_arrows_rounded),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SubscriptionIconBadge(resolved: localResolved, size: 48),
                    const SizedBox(height: 6),
                    const Text('本机待同步'),
                  ],
                ),
              ],
            ),
          ],
        ),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('采用服务器版本'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('保留本机覆盖'),
          ),
        ],
      ),
    );
    if (!mounted || overwrite == null) return;
    final store = ref.read(iconSyncStoreProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (stamp == null || stamp.serverId != serverId) return;
    try {
      if (overwrite) {
        final repo = ref.read(subscriptionRepositoryProvider);
        if (repo == null) return;
        await store.resolveConflictOverwrite(serverId, conflict.subscriptionId, repo);
      } else {
        await store.resolveConflictAcceptServer(serverId, conflict.subscriptionId);
      }
      if (!mounted) return;
      ref.read(iconRevisionTickProvider.notifier).bump();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(overwrite ? '已用本机图标覆盖服务器' : '已采用服务器图标版本')),
      );
    } catch (e) {
      if (!mounted) return;
      ref.read(iconRevisionTickProvider.notifier).bump();
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('处理冲突失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      shellChromeProvider.select((s) => s.pendingOpenSearch),
      (prev, next) {
        if (next && !widget.embeddedInWorkspace) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref.read(shellChromeProvider.notifier).consumePendingOpenSearch();
            final wsNow = ref.read(subscriptionWorkspaceControllerProvider);
            if (!wsNow.isSearching) {
              _enterSearchMode(const []);
            }
          });
        }
      },
    );

    ref.listen<int>(
      shellChromeProvider.select((s) => s.reselectCounts[0] ?? 0),
      (prev, next) {
        if (next > (prev ?? 0)) {
          final ws = ref.read(subscriptionWorkspaceControllerProvider);
          if (ws.isSearching) {
            _cancelSearchMode(const []);
          } else {
            _scrollToTopAndExpand();
          }
        }
      },
    );

    final stamp = ref.watch(activeSessionStampProvider);
    if (stamp != _lastStamp) {
      _lastStamp = stamp;
      _resetForSessionSwitch();
    }

    final ws = ref.watch(subscriptionWorkspaceControllerProvider.select(
      (state) => (
        filter: state.filter,
        isSearching: state.isSearching,
        searchDraft: state.searchDraft,
        searchQuery: state.searchQuery,
        isQuickDrilldown: state.isQuickDrilldown,
        drilldownSourceRoute: state.drilldownSourceRoute,
        returnFeedbackMessage: state.returnFeedbackMessage,
      ),
    ));
    final filter = ws.filter;
    final activeText = ws.isSearching ? ws.searchDraft : ws.searchQuery;
    if (_searchCtrl.text != activeText) {
      _searchCtrl.value = TextEditingValue(
        text: activeText,
        selection: TextSelection.collapsed(offset: activeText.length),
      );
    }

    _syncBottomNavSuppression(ws.isSearching);

    final view = ref.watch(bootstrapControllerProvider);
    final activeProfile = ref.watch(
      authControllerProvider.select((s) => s.activeProfile),
    );
    final semantic = context.semantic;
    final data = view.data;
    final timezone = data?.timezone ?? 'Asia/Shanghai';
    final showLunarGlobal = data?.config.showLunar ?? false;
    final subs = data?.subscriptions ?? const <Subscription>[];

    final snapshot = SubscriptionListSnapshot.build(
      subscriptions: subs,
      serverCategories: data?.categories ?? const [],
      timezone: timezone,
    );
    final filtered = snapshot.filterAndSort(
      filter: filter,
      query: activeText,
    );

    final hPad =
        widget.embeddedInWorkspace ? 14.0 : context.contentHorizontalPadding;
    final bottomPad = ShellLayoutScope.maybeOf(context)?.contentBottomPadding ??
        context.contentBottomPadding;

    // 同步/离线/失败文案互斥，绝不拼接出「同步于 未同步」等冲突表达。
    final String? headerSubtitle;
    if (activeProfile == null) {
      headerSubtitle = null;
    } else if (view.offlineError != null && data != null) {
      headerSubtitle = '${activeProfile.name} · 离线';
    } else {
      headerSubtitle =
          '${activeProfile.name} · ${_formatSyncStatus(view.lastSyncedAt)}';
    }

    final scrollBody = RefreshIndicator(
      onRefresh: () =>
          ref.read(bootstrapControllerProvider.notifier).refresh(),
      child: CustomScrollView(
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (!ws.isSearching)
            SubscriptionBrowseHeaderSliver(
              subtitle: headerSubtitle,
              filteredCount: filtered.length,
              filter: filter,
              isRefreshing: view.isRefreshing,
              horizontalPadding: hPad,
              forceCompact: context.isCompactLandscape,
              onEnterSearch: () => _enterSearchMode(filtered),
              onOpenFilter: () => _openFilterSheet(filter, snapshot, activeText),
              onAdd: () {
                HapticFeedback.lightImpact();
                context.push('/subscriptions/new');
              },
              onRefresh: () =>
                  ref.read(bootstrapControllerProvider.notifier).refresh(),
            ),
          if (view.offlineError != null && data != null)
            SliverToBoxAdapter(
              child: PageStatusBanner.offline(
                context,
                message: view.lastSyncedAt != null
                    ? '离线 · ${_formatSyncStatus(view.lastSyncedAt, prefix: '上次同步 ')}'
                    : '离线 · 暂未同步',
                actionLabel: '重试',
                onAction: () =>
                    ref.read(bootstrapControllerProvider.notifier).refresh(),
                margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 8),
              ),
            ),
          if (ws.returnFeedbackMessage != null)
            SliverToBoxAdapter(
              child: PageStatusBanner(
                icon: Icons.check_circle_outline_rounded,
                message: ws.returnFeedbackMessage!,
                color: semantic.online,
                backgroundColor: semantic.onlineSoft,
                actionLabel: '知道了',
                onAction: () => ref
                    .read(subscriptionWorkspaceControllerProvider.notifier)
                    .consumeReturnFeedback(),
                margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
              ),
            ),
          if (ws.isQuickDrilldown)
            SliverToBoxAdapter(
              child: PageStatusBanner.warning(
                context,
                message: ws.drilldownSourceRoute == '/dashboard'
                    ? '来自仪表盘 · 临期钻取（7 天内到期）'
                    : '临期钻取（7 天内到期）',
                actionLabel: '恢复原筛选',
                onAction: () => _exitQuickDrilldown(),
                margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
              ),
            ),
          SliverToBoxAdapter(
            child: Consumer(
              builder: (ctx, cRef, _) {
                cRef.watch(iconRevisionTickProvider);
                final activeServerId = cRef.watch(
                  authControllerProvider.select((s) => s.activeProfile?.id),
                );
                if (activeServerId == null || activeServerId.isEmpty) {
                  return const SizedBox.shrink();
                }
                final store = cRef.read(iconSyncStoreProvider);
                final conflicts = store.listConflicts(activeServerId);
                final pending = store.listPending(activeServerId);
                if (conflicts.isNotEmpty) {
                  final first = conflicts.first;
                  Subscription? target;
                  for (final s in subs) {
                    if (s.id == first.subscriptionId) {
                      target = s;
                      break;
                    }
                  }
                  return PageStatusBanner.warning(
                    ctx,
                    message: '有 ${conflicts.length} 个订阅图标存在版本冲突，请确认保留版本',
                    actionLabel: '处理冲突',
                    onAction: () => _resolveIconConflictDialog(
                      activeServerId,
                      first,
                      target,
                    ),
                    margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
                  );
                }
                if (pending.isNotEmpty) {
                  return PageStatusBanner(
                    icon: Icons.cloud_upload_outlined,
                    message: '有 ${pending.length} 个订阅图标等待同步',
                    color: Theme.of(ctx).colorScheme.primary,
                    backgroundColor: Theme.of(ctx)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.1),
                    actionLabel: '立即同步',
                    onAction: () => _manualFlushIcons(activeServerId),
                    margin: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ),
          if (!ws.isSearching)
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  children: [
                    _FilterChipItem(
                      label: '活跃',
                      count: snapshot.activeCount,
                      selected: filter.tab == SubscriptionQuickTab.allActive,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.allActive),
                          ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '7 天内',
                      count: snapshot.dueSoonCount,
                      accentColor: semantic.amber,
                      selected: filter.tab == SubscriptionQuickTab.dueSoon,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.dueSoon),
                          ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '已逾期',
                      count: snapshot.overdueCount,
                      accentColor: semantic.danger,
                      selected: filter.tab == SubscriptionQuickTab.overdue,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.overdue),
                          ),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipItem(
                      label: '已停用',
                      count: snapshot.inactiveCount,
                      selected: filter.tab == SubscriptionQuickTab.inactive,
                      onTap: () => ref
                          .read(
                            subscriptionWorkspaceControllerProvider.notifier,
                          )
                          .setFilter(
                            filter.copyWith(tab: SubscriptionQuickTab.inactive),
                          ),
                    ),
                  ],
                ),
              ),
            ),
          if (!ws.isSearching &&
              (ws.searchQuery.isNotEmpty || filter.activeExtraCount > 0))
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 2),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (ws.searchQuery.isNotEmpty)
                      InputChip(
                        key: const Key('submitted_query_chip'),
                        label: Text('搜索：${ws.searchQuery}'),
                        deleteButtonTooltipMessage: '清空搜索',
                        onDeleted: () {
                          _searchCtrl.clear();
                          ref
                              .read(
                                subscriptionWorkspaceControllerProvider.notifier,
                              )
                              .setSearchQuery('');
                        },
                        onPressed: () => _enterSearchMode(filtered),
                      ),
                    if (filter.activeExtraCount > 0)
                      Text(
                        [
                          if (filter.category != null) '分类：${filter.category}',
                          if (filter.mode != null)
                            '模式：${filter.mode == 'cycle' ? '循环' : '重置'}',
                          if (filter.sortOrder == SubscriptionSortOrder.nameAsc)
                            '按名称',
                          if (filter.sortOrder ==
                              SubscriptionSortOrder.amountDesc)
                            '按金额',
                          '共 ${filtered.length} 项',
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12,
                          color: semantic.secondaryText,
                        ),
                      ),
                    if (filter.activeExtraCount > 0)
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => ref
                            .read(
                              subscriptionWorkspaceControllerProvider.notifier,
                            )
                            .setFilter(SubscriptionFilterState(tab: filter.tab)),
                        child: const Text('清除'),
                      ),
                  ],
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          if (data == null && view.isRefreshing)
            const SliverToBoxAdapter(child: PageSkeletonList(itemCount: 5))
          else if (data == null && view.offlineError != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: PageStateView.error(
                title: '加载订阅列表失败',
                description: view.offlineError!,
                onAction: () =>
                    ref.read(bootstrapControllerProvider.notifier).refresh(),
              ),
            )
          else if (subs.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: PageStateView.empty(
                title: '还没有订阅',
                description: '添加你的第一项订阅，开启精准到期提醒',
                actionLabel: '新建订阅',
                onAction: () => context.push('/subscriptions/new'),
              ),
            )
          else if (filtered.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: PageStateView.empty(
                icon: Icons.filter_alt_off_outlined,
                title: '没有符合条件的订阅',
                description: '尝试清空搜索词或筛选条件',
                actionLabel: '清除筛选',
                onAction: () {
                  _searchCtrl.clear();
                  ref
                      .read(subscriptionWorkspaceControllerProvider.notifier)
                      .clearFilterAndQuery();
                },
              ),
            )
          else
            SliverLayoutBuilder(
              builder: (context, sliverConstraints) {
                final availW = sliverConstraints.crossAxisExtent;
                final innerW = availW - hPad * 2;

                if (!widget.embeddedInWorkspace && innerW >= 680) {
                  final cols = innerW >= 1040 ? 3 : 2;
                  return SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, bottomPad),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisExtent: 86,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final item = filtered[index];
                          final sub = item.subscription;
                          return KeyedSubtree(
                            key: _keyForRow(sub.id),
                            child: SubscriptionRow(
                              item: item,
                              timezone: timezone,
                              showLunar: sub.useLunar || showLunarGlobal,
                              selected: widget.selectedId == sub.id,
                              onTap: () => _openItem(sub, filtered),
                              onMoreActions: () => showSubscriptionActionsSheet(
                                context,
                                ref,
                                subscription: sub,
                                timezone: timezone,
                                onDeleted: widget.onDeleted,
                              ),
                            ),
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
                      final item = filtered[index];
                      final sub = item.subscription;
                      return KeyedSubtree(
                        key: _keyForRow(sub.id),
                        child: Dismissible(
                          key: ValueKey('sub-${sub.id}'),
                          background: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            decoration: BoxDecoration(
                              color: semantic.onlineSoft,
                              borderRadius: BorderRadius.circular(20),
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
                              borderRadius: BorderRadius.circular(20),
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
                              await showSubscriptionActionsSheet(
                                context,
                                ref,
                                subscription: sub,
                                timezone: timezone,
                                onDeleted: widget.onDeleted,
                              );
                            }
                            return false;
                          },
                          child: SubscriptionRow(
                            item: item,
                            timezone: timezone,
                            showLunar: sub.useLunar || showLunarGlobal,
                            selected: widget.selectedId == sub.id,
                            onTap: () => _openItem(sub, filtered),
                            onMoreActions: () => showSubscriptionActionsSheet(
                              context,
                              ref,
                              subscription: sub,
                              timezone: timezone,
                              onDeleted: widget.onDeleted,
                            ),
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
    );

    final canPopDirect = widget.embeddedInWorkspace ||
        (!ws.isSearching && !ws.isQuickDrilldown);

    return PopScope(
      canPop: canPopDirect,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (ws.isSearching) {
          _cancelSearchMode(filtered);
        } else if (ws.isQuickDrilldown) {
          _exitQuickDrilldown(navigateToSource: true);
        }
      },
      child: Scaffold(
        body: ws.isSearching
            ? Column(
                children: [
                  SubscriptionSearchActiveHeader(
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    draftQuery: ws.searchDraft,
                    resultCount: filtered.length,
                    filter: filter,
                    horizontalPadding: hPad,
                    onDraftChanged: (v) => ref
                        .read(subscriptionWorkspaceControllerProvider.notifier)
                        .updateSearchDraft(v),
                    onClearInput: () {
                      _searchCtrl.clear();
                      ref
                          .read(subscriptionWorkspaceControllerProvider.notifier)
                          .clearSearchInput();
                    },
                    onSubmit: _submitSearchMode,
                    onCancel: () => _cancelSearchMode(filtered),
                    onOpenFilter: () =>
                        _openFilterSheet(filter, snapshot, ws.searchDraft),
                  ),
                  Expanded(child: scrollBody),
                ],
              )
            : scrollBody,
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
