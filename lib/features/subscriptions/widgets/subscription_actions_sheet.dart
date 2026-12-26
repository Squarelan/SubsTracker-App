import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/currency_format.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../../../data/models/subscription.dart';
import '../../auth/auth_controller.dart';
import 'renew_sheet.dart';

/// X04 统一单项操作与危险确认面板（订阅列表与详情共用，确保所有滑动操作均有按钮/读屏替代）。
Future<void> showSubscriptionActionsSheet(
  BuildContext context,
  WidgetRef ref, {
  required Subscription subscription,
  required String timezone,
  VoidCallback? onDeleted,
  VoidCallback? onMutated,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _SubscriptionActionsSheet(
      subscription: subscription,
      timezone: timezone,
      onDeleted: onDeleted,
      onMutated: onMutated,
    ),
  );
}

Future<bool> confirmDeleteSubscription(
  BuildContext context,
  WidgetRef ref, {
  required Subscription subscription,
}) async {
  final semantic = context.semantic;
  final serverName =
      ref.read(authControllerProvider).activeProfile?.name ?? '当前实例';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('删除订阅'),
      content: Text(
        '确定从「$serverName」删除「${subscription.name}」吗？关联的提醒规则也会一并清除，此操作不可撤销。',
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
          child: const Text('删除订阅'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class _SubscriptionActionsSheet extends ConsumerStatefulWidget {
  const _SubscriptionActionsSheet({
    required this.subscription,
    required this.timezone,
    this.onDeleted,
    this.onMutated,
  });

  final Subscription subscription;
  final String timezone;
  final VoidCallback? onDeleted;
  final VoidCallback? onMutated;

  @override
  ConsumerState<_SubscriptionActionsSheet> createState() =>
      _SubscriptionActionsSheetState();
}

class _SubscriptionActionsSheetState
    extends ConsumerState<_SubscriptionActionsSheet> {
  bool _busy = false;

  Future<void> _sendTestNotify() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发送测试通知'),
        content: Text(
          '将通过服务端已启用的远端渠道向「${widget.subscription.name}」发送一次真实测试通知，确定继续吗？',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('发送测试'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _busy) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    setState(() => _busy = true);
    try {
      final msg = await repo.testNotify(widget.subscription.id);
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('测试失败：$e')));
      }
    }
  }

  Future<void> _toggleStatus() async {
    if (_busy) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    final sub = widget.subscription;
    setState(() => _busy = true);
    try {
      await repo.toggleStatus(sub.id, !sub.isActive);
      HapticFeedback.lightImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      widget.onMutated?.call();
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(sub.isActive ? '已停用 ${sub.name}' : '已启用 ${sub.name}')),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.isNetworkError ? '未能确认结果，请先刷新核对' : '切换失败：${e.message}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('切换失败：$e')));
      }
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final sub = widget.subscription;
    final confirmed = await confirmDeleteSubscription(
      context,
      ref,
      subscription: sub,
    );
    if (!confirmed || !mounted) return;
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;
    setState(() => _busy = true);
    try {
      await repo.delete(sub.id);
      HapticFeedback.mediumImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (mounted) {
        Navigator.of(context).pop();
        widget.onDeleted?.call();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除 ${sub.name}')),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.isNetworkError ? '未能确认结果，请先刷新核对' : '删除失败：${e.message}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final sub = widget.subscription;
    final amountText = sub.amount != null
        ? '${formatAmount(sub.amount, currency: sub.currency)} / ${sub.periodLabel}'
        : '未定价 · ${sub.periodLabel}';

    return SafeArea(
      top: false,
      child: LiquidGlassSheet(
        maxWidth: 500,
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sub.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      amountText,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: semantic.secondaryText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: semantic.border),
              ListTile(
                enabled: !_busy,
                leading: const Icon(Icons.autorenew_rounded),
                title: const Text('续订'),
                onTap: () {
                  Navigator.of(context).pop();
                  showRenewSheet(context, ref, sub, widget.timezone);
                },
              ),
              ListTile(
                enabled: !_busy,
                leading: const Icon(Icons.edit_outlined),
                title: const Text('编辑'),
                onTap: () {
                  Navigator.of(context).pop();
                  context.push(
                    '/subscriptions/${Uri.encodeComponent(sub.id)}/edit',
                    extra: sub,
                  );
                },
              ),
              ListTile(
                enabled: !_busy,
                leading: const Icon(Icons.copy_outlined),
                title: const Text('克隆订阅'),
                onTap: () {
                  Navigator.of(context).pop();
                  context.push('/subscriptions/new', extra: sub);
                },
              ),
              ListTile(
                enabled: !_busy,
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('发送测试通知'),
                subtitle: const Text('将通过远端启用渠道真实发送'),
                onTap: _sendTestNotify,
              ),
              ListTile(
                enabled: !_busy,
                leading: Icon(
                  sub.isActive
                      ? Icons.pause_circle_outline_rounded
                      : Icons.play_circle_outline_rounded,
                ),
                title: Text(sub.isActive ? '停用' : '启用'),
                onTap: _toggleStatus,
              ),
              Divider(height: 1, color: semantic.border),
              ListTile(
                enabled: !_busy,
                leading: Icon(Icons.delete_outline_rounded, color: semantic.danger),
                title: Text('删除订阅', style: TextStyle(color: semantic.danger)),
                onTap: _delete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
