import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/domain/lunar.dart';
import '../../core/network/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/payment_record.dart';
import '../../data/models/reminder_rule.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'reminder_rule_actions.dart';
import 'icon_sync_store.dart';
import 'subscription_list_model.dart';
import 'subscription_workspace.dart';
import 'widgets/payment_editor_sheet.dart';
import 'widgets/reminder_rules_editor.dart';
import 'widgets/renew_sheet.dart';
import 'widgets/subscription_actions_sheet.dart';
import 'widgets/subscription_icon_badge.dart';
import 'widgets/subscription_icon_picker_sheet.dart';

/// P05 可嵌入订阅详情主体：手机独立页与平板主从详情共用同一份逻辑。
///
/// - 严格绑定 `(subscriptionId, SessionStamp, _loadSeq)`，杜绝迟到 A 覆盖当前 B；
/// - 提醒与详情分别加载与重试，失败绝不伪装为空数据。
class SubscriptionDetailBody extends ConsumerStatefulWidget {
  const SubscriptionDetailBody({
    super.key,
    required this.subscriptionId,
    this.embedded = false,
    this.showHeader = false,
    this.onBack,
    this.onDeleted,
    this.onNotFoundBack,
    this.onTitleChanged,
    this.outOfFilterHint = false,
    this.onClearFilter,
  });

  final String subscriptionId;
  final bool embedded;
  final bool showHeader;
  final VoidCallback? onBack;
  final void Function(String deletedId)? onDeleted;
  final VoidCallback? onNotFoundBack;
  final ValueChanged<String>? onTitleChanged;
  final bool outOfFilterHint;
  final VoidCallback? onClearFilter;

  @override
  ConsumerState<SubscriptionDetailBody> createState() =>
      _SubscriptionDetailBodyState();
}

class _SubscriptionDetailBodyState
    extends ConsumerState<SubscriptionDetailBody> {
  final ScrollController _scrollCtrl = ScrollController();
  Subscription? _fetched;
  List<ReminderRule>? _rules;
  bool _loading = false;
  bool _loadingRules = false;
  int _selfRefreshCount = 0;
  bool _ruleSyncFailed = false;
  bool get _selfRefreshing => _selfRefreshCount > 0;
  bool _notFound = false;
  String? _error;
  String? _rulesError;
  int _loadSeq = 0;
  int _rulesSeq = 0;
  SessionStamp? _lastStamp;

  @override
  void initState() {
    super.initState();
    _lastStamp = ref.read(activeSessionStampProvider);
    Future.microtask(_loadAll);
  }

  @override
  void didUpdateWidget(covariant SubscriptionDetailBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subscriptionId != widget.subscriptionId) {
      _resetAndReload();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _resetAndReload() {
    _loadSeq++;
    _rulesSeq++;
    _selfRefreshCount = 0;
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
    setState(() {
      _fetched = null;
      _rules = null;
      _ruleSyncFailed = false;
      _notFound = false;
      _error = null;
      _rulesError = null;
    });
    Future.microtask(_loadAll);
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadDetail(), _loadReminders()]);
  }

  Future<void> _loadDetail() async {
    final repo = ref.read(subscriptionRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    final targetId = widget.subscriptionId;
    if (repo == null) return;

    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
      _notFound = false;
    });

    try {
      final sub = await repo.getById(targetId);
      if (!mounted ||
          seq != _loadSeq ||
          targetId != widget.subscriptionId ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      setState(() {
        _fetched = sub;
        _loading = false;
        _notFound = false;
      });
      widget.onTitleChanged?.call(sub.name);
    } on ApiException catch (e) {
      if (!mounted ||
          seq != _loadSeq ||
          targetId != widget.subscriptionId ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      setState(() {
        _loading = false;
        _notFound = e.statusCode == 404;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted ||
          seq != _loadSeq ||
          targetId != widget.subscriptionId ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _loadReminders() async {
    final repo = ref.read(subscriptionRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    final targetId = widget.subscriptionId;
    if (repo == null) return;

    final seq = ++_rulesSeq;
    setState(() {
      _loadingRules = true;
      _rulesError = null;
    });

    try {
      final rules = await repo.getReminders(targetId);
      if (!mounted ||
          seq != _rulesSeq ||
          targetId != widget.subscriptionId ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      setState(() {
        _rules = rules;
        _loadingRules = false;
      });
    } catch (e) {
      if (!mounted ||
          seq != _rulesSeq ||
          targetId != widget.subscriptionId ||
          ref.read(activeSessionStampProvider) != stamp) {
        return;
      }
      setState(() {
        _loadingRules = false;
        _rulesError = e.toString();
      });
    }
  }

  Subscription? _resolveSub(List<Subscription> all) {
    if (_fetched != null && _fetched!.id == widget.subscriptionId) {
      return _fetched;
    }
    for (final s in all) {
      if (s.id == widget.subscriptionId) return s;
    }
    return null;
  }

  Future<void> _refreshAll() async {
    _selfRefreshCount++;
    try {
      await Future.wait([
        _loadAll(),
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
    } finally {
      if (mounted && _selfRefreshCount > 0) {
        _selfRefreshCount--;
      }
    }
  }

  Future<void> _handleRuleMutationOutcome({
    required RuleMutationOutcome outcome,
    required String targetSubId,
    required SessionStamp stamp,
    required String writeFailPrefix,
    required VoidCallback onSuccessHaptic,
    String? successMessage,
  }) async {
    if (!mounted ||
        widget.subscriptionId != targetSubId ||
        ref.read(activeSessionStampProvider) != stamp) {
      return;
    }
    switch (outcome.status) {
      case RuleMutationStatus.unavailable:
      case RuleMutationStatus.sessionChanged:
        return;
      case RuleMutationStatus.writeFailed:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$writeFailPrefix：${outcome.error}')),
        );
        return;
      case RuleMutationStatus.synced:
      case RuleMutationStatus.syncFailed:
        onSuccessHaptic();
        await _loadReminders();
        if (!mounted ||
            widget.subscriptionId != targetSubId ||
            ref.read(activeSessionStampProvider) != stamp) {
          return;
        }
        final syncFailed =
            outcome.status == RuleMutationStatus.syncFailed || _rulesError != null;
        if (syncFailed) {
          setState(() => _ruleSyncFailed = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('已保存，提醒同步失败'),
              action: SnackBarAction(
                label: '重试同步',
                onPressed: _retryRuleSyncOnly,
              ),
            ),
          );
          return;
        }
        if (_ruleSyncFailed) {
          setState(() => _ruleSyncFailed = false);
        }
        if (successMessage != null) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(successMessage)));
        }
    }
  }

  Future<void> _retryRuleSyncOnly() async {
    if (!mounted || _selfRefreshCount > 0) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final stamp = ref.read(activeSessionStampProvider);
    final targetSubId = widget.subscriptionId;
    if (stamp == null) return;
    final actions = ref.read(reminderRuleActionsProvider);
    _selfRefreshCount++;
    final RuleMutationOutcome outcome;
    try {
      outcome = await actions.syncForSession(stamp);
    } finally {
      if (mounted && widget.subscriptionId == targetSubId && _selfRefreshCount > 0) {
        _selfRefreshCount--;
      }
    }
    await _handleRuleMutationOutcome(
      outcome: outcome,
      targetSubId: targetSubId,
      stamp: stamp,
      writeFailPrefix: '同步失败',
      onSuccessHaptic: () {},
      successMessage: '提醒状态已同步',
    );
  }

  Future<void> _toggleRule(
    Subscription sub,
    ReminderRule rule,
    bool enabled,
  ) async {
    final stamp = ref.read(activeSessionStampProvider);
    final targetSubId = widget.subscriptionId;
    if (stamp == null) return;
    final actions = ref.read(reminderRuleActionsProvider);
    _selfRefreshCount++;
    final RuleMutationOutcome outcome;
    try {
      outcome = await actions.toggleRule(
        subscriptionId: sub.id,
        ruleId: rule.id,
        enabled: enabled,
        expectedStamp: stamp,
      );
    } finally {
      if (mounted && widget.subscriptionId == targetSubId && _selfRefreshCount > 0) {
        _selfRefreshCount--;
      }
    }
    await _handleRuleMutationOutcome(
      outcome: outcome,
      targetSubId: targetSubId,
      stamp: stamp,
      writeFailPrefix: '更新规则失败',
      onSuccessHaptic: HapticFeedback.selectionClick,
    );
  }

  Future<void> _acknowledgeRule(Subscription sub, ReminderRule rule) async {
    final stamp = ref.read(activeSessionStampProvider);
    final targetSubId = widget.subscriptionId;
    if (stamp == null) return;
    final actions = ref.read(reminderRuleActionsProvider);
    _selfRefreshCount++;
    final RuleMutationOutcome outcome;
    try {
      outcome = await actions.acknowledgeRule(
        subscriptionId: sub.id,
        ruleId: rule.id,
        expectedStamp: stamp,
      );
    } finally {
      if (mounted && widget.subscriptionId == targetSubId && _selfRefreshCount > 0) {
        _selfRefreshCount--;
      }
    }
    await _handleRuleMutationOutcome(
      outcome: outcome,
      targetSubId: targetSubId,
      stamp: stamp,
      writeFailPrefix: '确认失败',
      onSuccessHaptic: HapticFeedback.mediumImpact,
      successMessage: '已确认逾期提醒，停止重复催促',
    );
  }

  Future<void> _editPayment(
    Subscription sub,
    PaymentRecord payment,
    String timezone,
  ) async {
    final payload = await showPaymentEditorSheet(
      context,
      payment: payment,
      timezone: timezone,
    );
    if (payload == null || !mounted) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.updatePayment(sub.id, payment.id, payload.toJson());
      HapticFeedback.lightImpact();
      await _refreshAll();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.statusCode == 404
                  ? '该支付记录已不存在，已为你刷新'
                  : (e.isNetworkError ? '未能确认结果，请先刷新核对' : '更新失败：${e.message}'),
            ),
          ),
        );
        if (e.statusCode == 404) await _refreshAll();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('更新失败：$e')));
      }
    }
  }

  Future<void> _deletePayment(Subscription sub, PaymentRecord payment) async {
    final semantic = context.semantic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除支付记录'),
        content: Text(
          '确定删除 ${formatAmount(payment.amount, currency: payment.currency)} 的此条支付记录吗？服务端将自动重新计算或回退订阅到期日。',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: semantic.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除记录'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.deletePayment(sub.id, payment.id);
      HapticFeedback.mediumImpact();
      await _refreshAll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<BootstrapViewState>(bootstrapControllerProvider, (prev, next) {
      if (!_selfRefreshing &&
          next.data != null &&
          !identical(prev?.data, next.data)) {
        Future.microtask(_loadAll);
      }
    });

    final currentStamp = ref.watch(activeSessionStampProvider);
    if (currentStamp != _lastStamp) {
      _lastStamp = currentStamp;
      Future.microtask(_resetAndReload);
    }

    final bootstrap = ref.watch(bootstrapControllerProvider).data;
    final timezone = bootstrap?.timezone ?? 'Asia/Shanghai';
    final sub = _resolveSub(bootstrap?.subscriptions ?? const []);
    final semantic = context.semantic;
    final theme = Theme.of(context);

    final showStandaloneHeader = widget.showHeader && !widget.embedded;

    Widget wrapFallback(Widget child, {String title = '订阅详情'}) {
      if (!showStandaloneHeader) return child;
      return CustomScrollView(
        slivers: [
          MiuixCollapsingHeaderSliver(
            title: title,
            forceCompact: true,
            leading: GlassIconButton(
              tooltip: '返回',
              icon: Icons.arrow_back_rounded,
              onPressed: widget.onBack ?? widget.onNotFoundBack,
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: child,
          ),
        ],
      );
    }

    if (_notFound) {
      return wrapFallback(
        PageStateView.empty(
          icon: Icons.layers_clear_outlined,
          title: '此订阅已移除或不可用',
          description: '可能已在其他设备或服务端删除',
          actionLabel: '返回列表',
          onAction: widget.onNotFoundBack ??
              () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/subscriptions');
                }
              },
        ),
      );
    }

    if (sub == null) {
      if (_loading) {
        return wrapFallback(
          const Padding(
            padding: EdgeInsets.all(16),
            child: PageSkeletonList(itemCount: 3, itemHeight: 110),
          ),
        );
      }
      return wrapFallback(
        PageStateView.error(
          title: '加载订阅详情失败',
          description: _error ?? '未找到该订阅',
          onAction: _loadAll,
          secondaryLabel: '返回列表',
          onSecondary: widget.onNotFoundBack ??
              () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/subscriptions');
                }
              },
        ),
      );
    }

    final exp = sub.parsedExpiryDate;
    final daysRemaining = (!sub.isLifetime && exp != null)
        ? daysBetweenInTimezone(DateTime.now().toUtc(), exp, timezone)
        : null;
    final expText = sub.isLifetime
        ? '永久有效'
        : (exp != null ? formatDateInTimezone(exp, timezone) : '-');
    final lunar = (!sub.isLifetime && exp != null)
        ? (() {
            final l = dateInTimezone(exp, timezone);
            return LunarCalendar.solar2lunar(l.year, l.month, l.day);
          })()
        : null;

    final statusColor = !sub.isActive
        ? semantic.tertiaryText
        : sub.isLifetime
            ? semantic.online
            : daysRemaining == null
                ? semantic.tertiaryText
                : daysRemaining < 0
                    ? semantic.danger
                    : daysRemaining <= 7
                        ? semantic.amber
                        : semantic.online;

    final rules = _rules ?? sub.reminderRules;
    final payments = List<PaymentRecord>.from(sub.paymentHistory)
      ..sort((a, b) => b.date.compareTo(a.date));

    final totalPeriodDays = switch (sub.periodUnit) {
      'day' => sub.periodValue,
      'year' => sub.periodValue * 365,
      _ => sub.periodValue * 30,
    }
        .clamp(1, 36500);
    final ringProgress = (!sub.isActive || daysRemaining == null)
        ? 0.0
        : (daysRemaining / totalPeriodDays).clamp(0.0, 1.0);

    final screenWidth = MediaQuery.sizeOf(context).width;
    final hPad = widget.embedded
        ? 0.0
        : math.max(16.0, (screenWidth - 920.0) / 2.0);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 36.0;
    final modeLabel = switch (sub.subscriptionMode) {
      'reset' => '到期重置',
      'once' => '一次性',
      'lifetime' => '永久买断',
      'cycle' => '循环订阅',
      _ => '暂不支持',
    };
    final headerSubtitle =
        sub.category.isNotEmpty ? '${sub.category} · $modeLabel' : modeLabel;

    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: CustomScrollView(
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (showStandaloneHeader)
            MiuixCollapsingHeaderSliver(
              title: sub.name,
              subtitle: headerSubtitle,
              horizontalPadding: hPad,
              forceCompact: context.isCompactLandscape,
              leading: GlassIconButton(
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
                onPressed: widget.onBack ?? widget.onNotFoundBack,
              ),
              actions: [
                GlassIconButton(
                  tooltip: '编辑',
                  icon: Icons.edit_outlined,
                  onPressed: () async {
                    await context.push(
                      '/subscriptions/${Uri.encodeComponent(sub.id)}/edit',
                      extra: sub,
                    );
                    await _loadAll();
                  },
                ),
                GlassIconButton(
                  tooltip: '更多操作',
                  icon: Icons.more_horiz_rounded,
                  onPressed: () => showSubscriptionActionsSheet(
                    context,
                    ref,
                    subscription: sub,
                    timezone: timezone,
                    onDeleted: widget.onDeleted,
                    onMutated: _loadAll,
                  ),
                ),
              ],
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
            sliver: SliverList.list(
              children: [
            if (widget.outOfFilterHint)
              PageStatusBanner.warning(
                context,
                message: '当前订阅不在筛选结果中',
                actionLabel: widget.onClearFilter != null ? '清除筛选' : null,
                onAction: widget.onClearFilter,
                margin: const EdgeInsets.only(bottom: 12),
              ),
            if (widget.embedded) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      sub.name,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: '编辑',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () async {
                      await context.push(
                        '/subscriptions/${Uri.encodeComponent(sub.id)}/edit',
                        extra: sub,
                      );
                      await _loadAll();
                    },
                  ),
                  IconButton(
                    tooltip: '更多操作',
                    icon: const Icon(Icons.more_horiz_rounded),
                    onPressed: () => showSubscriptionActionsSheet(
                      context,
                      ref,
                      subscription: sub,
                      timezone: timezone,
                      onDeleted: widget.onDeleted,
                      onMutated: _loadAll,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            // 倒计时 Hero 卡
            SectionGroup(
              padding: const EdgeInsets.all(20),
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 86,
                      height: 86,
                      child: CustomPaint(
                        painter: _CountdownRingPainter(
                          progress: ringProgress,
                          color: statusColor,
                          trackColor: semantic.fill2,
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                !sub.isActive
                                    ? '停用'
                                    : sub.isLifetime
                                        ? '永久'
                                        : daysRemaining == null
                                            ? '-'
                                            : daysRemaining < 0
                                                ? '${-daysRemaining}'
                                                : '$daysRemaining',
                                style: TextStyle(
                                  fontSize: (!sub.isActive || sub.isLifetime) ? 16 : 24,
                                  fontWeight: FontWeight.w800,
                                  color: statusColor,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (sub.isActive && !sub.isLifetime && daysRemaining != null)
                                Text(
                                  daysRemaining < 0 ? '逾期天' : '天',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: semantic.tertiaryText,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Consumer(
                                builder: (ctx, cRef, _) {
                                  cRef.watch(iconRevisionTickProvider);
                                  final sid = cRef.watch(
                                    authControllerProvider
                                        .select((s) => s.activeProfile?.id),
                                  );
                                  final iconResolved = cRef
                                      .read(iconSyncStoreProvider)
                                      .resolveFor(sid, sub);
                                  return InkWell(
                                    key: const Key('detail_icon_button'),
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => showSubscriptionIconPickerSheet(
                                      context,
                                      ref,
                                      subscription: sub,
                                    ).then((saved) {
                                      if (saved != null && mounted) {
                                        setState(() {});
                                      }
                                    }),
                                    child: SubscriptionIconBadge(
                                      resolved: iconResolved,
                                      size: 36,
                                      dimmed: !sub.isActive,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  sub.amount != null
                                      ? '${formatAmount(sub.amount, currency: sub.currency)} / ${sub.periodLabel}'
                                      : '未定价 · ${sub.periodLabel}',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '到期日：$expText',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: semantic.secondaryText,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (lunar != null)
                            Text(
                              '农历：${lunar.fullStr}',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: semantic.tertiaryText,
                              ),
                            ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: statusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              !sub.isActive
                                  ? '已停用'
                                  : sub.isLifetime
                                      ? '永久有效'
                                      : daysRemaining == null
                                          ? '日期无效'
                                          : formatExpiryCountdown(daysRemaining),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: statusColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                if (sub.canRenew)
                  GlassCapsuleButton(
                    key: const Key('detail_renew_button'),
                    icon: Icons.autorenew_rounded,
                    label: '续订',
                    tone: GlassActionTone.accent,
                    size: GlassCapsuleSize.primary,
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.maybeOf(context);
                      final updated = await showRenewSheet(
                        context,
                        ref,
                        sub,
                        timezone,
                        showSuccessSnackBar: false,
                      );
                      if (updated != null && mounted) {
                        final newExp = updated.parsedExpiryDate;
                        final expStr = newExp != null
                            ? formatDateInTimezone(newExp, timezone)
                            : updated.expiryDate;
                        final ws =
                            ref.read(subscriptionWorkspaceControllerProvider);
                        bool leftDue7 = false;
                        if (ws.isQuickDrilldown) {
                          final daysLeft = newExp != null
                              ? daysBetweenInTimezone(
                                  DateTime.now().toUtc(),
                                  newExp,
                                  timezone,
                                )
                              : null;
                          leftDue7 = !isDueSoon(
                            active: updated.isActive,
                            daysLeft: daysLeft,
                          );
                        }
                        final feedbackMsg = leftDue7
                            ? '「${updated.name}」已续订至 $expStr，已移出临期列表'
                            : '续订成功，新到期日：$expStr';
                        if (leftDue7) {
                          ref
                              .read(subscriptionWorkspaceControllerProvider
                                  .notifier)
                              .setReturnFeedback(feedbackMsg);
                        }
                        messenger?.hideCurrentSnackBar();
                        messenger?.showSnackBar(
                          SnackBar(content: Text(feedbackMsg)),
                        );
                        setState(() => _fetched = updated);
                        await _loadReminders();
                      }
                    },
                  ),
                GlassCapsuleButton(
                  icon: Icons.edit_outlined,
                  label: '编辑',
                  tone: GlassActionTone.neutral,
                  size: GlassCapsuleSize.primary,
                  onPressed: () async {
                    await context.push(
                      '/subscriptions/${Uri.encodeComponent(sub.id)}/edit',
                      extra: sub,
                    );
                    await _loadAll();
                  },
                ),
                GlassCapsuleButton(
                  icon: Icons.palette_outlined,
                  label: '更换图标',
                  tone: GlassActionTone.neutral,
                  size: GlassCapsuleSize.primary,
                  onPressed: () => showSubscriptionIconPickerSheet(
                    context,
                    ref,
                    subscription: sub,
                  ).then((saved) {
                    if (saved != null && mounted) {
                      setState(() {});
                    }
                  }),
                ),
                GlassCapsuleButton(
                  icon: Icons.more_horiz_rounded,
                  label: '更多操作',
                  tone: GlassActionTone.neutral,
                  size: GlassCapsuleSize.primary,
                  onPressed: () => showSubscriptionActionsSheet(
                    context,
                    ref,
                    subscription: sub,
                    timezone: timezone,
                    onDeleted: widget.onDeleted,
                    onMutated: _loadAll,
                  ),
                ),
              ],
            ),
            if (!sub.isActive) ...[
              const SizedBox(height: 12),
              PageStatusBanner.warning(
                context,
                message: '此订阅已停用，本地与云端均不会触发到期提醒；可在「更多操作」中重新启用。',
              ),
            ],
            const SizedBox(height: 18),
            SectionGroup(
              title: '属性信息',
              children: [
                _MetaRow(
                  '订阅模式',
                  sub.subscriptionMode == 'reset' ? '到期重置' : '循环订阅',
                ),
                _MetaRow('分类', sub.category.isEmpty ? '未分类' : sub.category),
                if (sub.customType.isNotEmpty) _MetaRow('类型', sub.customType),
                _MetaRow('自动续订', sub.autoRenew ? '开启' : '关闭'),
                _MetaRow(
                  '日历类型',
                  sub.useLunar
                      ? '农历周期'
                      : (sub.endOfMonth ? '公历 · 每月最后一天' : '公历'),
                ),
                if (sub.notes.isNotEmpty) _MetaRow('备注', sub.notes),
              ],
            ),
            const SizedBox(height: 18),
            if (!sub.isLifetime) ...[
              SectionGroup(
                title: '提醒规则（${rules.length}）',
                trailing: _rulesError != null
                    ? TextButton(
                        onPressed: _loadReminders,
                        child: const Text('重试'),
                      )
                    : null,
                children: [
                  if (_ruleSyncFailed)
                    PageStatusBanner.warning(
                      context,
                      message: '已保存，提醒同步失败',
                      actionLabel: '重试同步',
                      onAction: _retryRuleSyncOnly,
                      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    ),
                  if (_loadingRules && _rules == null)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    )
                  else if (_rulesError != null && _rules == null)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '提醒规则加载失败：$_rulesError',
                        style: TextStyle(color: semantic.danger, fontSize: 13),
                      ),
                    )
                  else if (rules.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '当前未设置提醒规则',
                        style: TextStyle(color: semantic.tertiaryText),
                      ),
                    )
                  else
                    for (final r in rules)
                      _buildRuleTile(sub, r, daysRemaining, semantic),
                ],
              ),
              const SizedBox(height: 18),
            ],
            SectionGroup(
              title: '支付历史（${payments.length}）',
              children: [
                if (payments.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      '暂无支付记录',
                      style: TextStyle(color: semantic.tertiaryText),
                    ),
                  )
                else
                  for (final p in payments)
                    _buildPaymentTile(sub, p, timezone, semantic),
              ],
            ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRuleTile(
    Subscription sub,
    ReminderRule r,
    int? daysRemaining,
    AppSemanticColors semantic,
  ) {
    final canAck = r.type == 'after_expiry' &&
        r.repeatUntil == 'acknowledged' &&
        r.acknowledgedAt == null &&
        (daysRemaining ?? 0) < 0;

    return ListTile(
      title: Text(
        describeReminderRule(r),
        style: const TextStyle(fontSize: 14),
      ),
      subtitle: r.acknowledgedAt != null
          ? Text(
              '已确认逾期提醒',
              style: TextStyle(fontSize: 12, color: semantic.online),
            )
          : canAck
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => _acknowledgeRule(sub, r),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('确认逾期不再催促'),
                  ),
                )
              : null,
      trailing: Switch(
        value: r.isEnabled,
        onChanged: (val) => _toggleRule(sub, r, val),
      ),
    );
  }

  Widget _buildPaymentTile(
    Subscription sub,
    PaymentRecord p,
    String timezone,
    AppSemanticColors semantic,
  ) {
    final pDate = DateTime.tryParse(p.date)?.toUtc();
    final pDateText =
        pDate != null ? formatDateInTimezone(pDate, timezone) : p.date;
    final typeLabel = switch (p.type) {
      'initial' => '初始',
      'auto' => '自动',
      _ => '手动',
    };
    return ListTile(
      onTap: () => _editPayment(sub, p, timezone),
      title: Text(
        formatAmount(p.amount, currency: p.currency),
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      subtitle: Text(
        [pDateText, typeLabel, if (p.note.isNotEmpty) p.note].join(' · '),
        style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
      ),
      trailing: IconButton(
        tooltip: '删除此条支付记录',
        icon: Icon(
          Icons.delete_outline_rounded,
          size: 20,
          color: semantic.danger,
        ),
        onPressed: () => _deletePayment(sub, p),
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  _CountdownRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 7.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - stroke / 2;
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final arcPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _MetaRow extends StatelessWidget {
  const _MetaRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: context.semantic.secondaryText,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
