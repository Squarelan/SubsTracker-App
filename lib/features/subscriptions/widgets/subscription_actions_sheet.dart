import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/currency_format.dart';
import '../../../core/domain/date_utils.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/adaptive_sheet.dart';
import '../../../data/models/subscription.dart';
import '../../auth/app_lock_controller.dart';
import '../../auth/auth_controller.dart';
import '../../auth/session_scope.dart';
import '../icon_sync_store.dart';
import 'renew_sheet.dart';
import 'subscription_icon_picker_sheet.dart';

/// 删除目标快照：固定 serverID、会话代次、subscriptionID、实例名与订阅名，
/// 避免弹窗期间列表刷新、排序或切服导致误删其他对象。
class DeleteTargetSnapshot {
  const DeleteTargetSnapshot({
    required this.serverId,
    required this.sessionEpoch,
    required this.serverName,
    required this.subscriptionId,
    required this.subscriptionName,
    required this.expiryDisplay,
    required this.hasDuplicateName,
  });

  final String serverId;
  final int sessionEpoch;
  final String serverName;
  final String subscriptionId;
  final String subscriptionName;
  final String expiryDisplay;
  final bool hasDuplicateName;

  String get guardKey => '$serverId::$subscriptionId';

  String get shortId =>
      subscriptionId.length <= 6 ? subscriptionId : subscriptionId.substring(0, 6);

  String buildMessage() {
    final base =
        '将从『$serverName』删除『$subscriptionName』及其关联付款记录，并清理提醒规则。此操作无法撤销。';
    if (hasDuplicateName) {
      return '$base\n到期日：$expiryDisplay · ID：$shortId';
    }
    return base;
  }

  static DeleteTargetSnapshot? capture(
    ProviderContainer container, {
    required Subscription subscription,
    required String timezone,
  }) {
    final stamp = container.read(activeSessionStampProvider);
    if (stamp == null) return null;
    final serverName =
        container.read(authControllerProvider).activeProfile?.name ?? '当前实例';
    final subs =
        container.read(bootstrapControllerProvider).data?.subscriptions ??
            const <Subscription>[];
    final dupCount = subs
        .where((s) => s.name.trim() == subscription.name.trim())
        .length;
    final exp = subscription.parsedExpiryDate;
    final expiryDisplay = exp != null
        ? formatDateInTimezone(exp, timezone)
        : (subscription.expiryDate.trim().isNotEmpty
            ? subscription.expiryDate.trim()
            : '无日期');
    return DeleteTargetSnapshot(
      serverId: stamp.serverId,
      sessionEpoch: stamp.epoch,
      serverName: serverName,
      subscriptionId: subscription.id,
      subscriptionName: subscription.name,
      expiryDisplay: expiryDisplay,
      hasDuplicateName: dupCount > 1,
    );
  }
}

/// 按 `serverId::subscriptionId` 防止快速双击重复提交 DELETE。
final Set<String> _inFlightDeletes = <String>{};

@visibleForTesting
void debugResetDeleteGuards() => _inFlightDeletes.clear();

bool _stampMatches(SessionStamp? current, DeleteTargetSnapshot target) =>
    current != null &&
    current.serverId == target.serverId &&
    current.epoch == target.sessionEpoch;

/// X04 统一单项操作与危险确认面板（订阅列表与详情共用，确保所有滑动操作均有按钮/读屏替代）。
Future<void> showSubscriptionActionsSheet(
  BuildContext context,
  WidgetRef ref, {
  required Subscription subscription,
  required String timezone,
  void Function(String deletedId)? onDeleted,
  VoidCallback? onMutated,
}) async {
  final hostContext = context;
  final container = ProviderScope.containerOf(hostContext, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(hostContext);
  final pendingDelete = await showModalBottomSheet<DeleteTargetSnapshot?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _SubscriptionActionsSheet(
      subscription: subscription,
      timezone: timezone,
      hostContext: hostContext,
      hostContainer: container,
      hostMessenger: messenger,
      onDeleted: onDeleted,
      onMutated: onMutated,
    ),
  );
  if (pendingDelete == null || !hostContext.mounted) return;
  final confirmed = await confirmDeleteTarget(hostContext, target: pendingDelete);
  if (!confirmed) return;
  await executeDeleteSubscription(
    container: container,
    messenger: messenger,
    target: pendingDelete,
    onDeleted: onDeleted,
  );
}

Future<bool> confirmDeleteSubscription(
  BuildContext context,
  WidgetRef ref, {
  required Subscription subscription,
  String timezone = 'Asia/Shanghai',
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final target = DeleteTargetSnapshot.capture(
    container,
    subscription: subscription,
    timezone: timezone,
  );
  if (target == null) return false;
  return confirmDeleteTarget(context, target: target);
}

/// 唯一确认弹窗（无第三层确认）；弹窗期间若切换实例、登出或锁屏自动关闭并返回 false。
Future<bool> confirmDeleteTarget(
  BuildContext context, {
  required DeleteTargetSnapshot target,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ConfirmDeleteDialog(target: target),
  );
  return confirmed == true;
}

class _ConfirmDeleteDialog extends ConsumerStatefulWidget {
  const _ConfirmDeleteDialog({required this.target});

  final DeleteTargetSnapshot target;

  @override
  ConsumerState<_ConfirmDeleteDialog> createState() =>
      _ConfirmDeleteDialogState();
}

class _ConfirmDeleteDialogState extends ConsumerState<_ConfirmDeleteDialog> {
  bool _autoDismissed = false;

  void _dismissForSessionChange() {
    if (_autoDismissed || !mounted) return;
    _autoDismissed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    ref.listen<SessionStamp?>(activeSessionStampProvider, (_, next) {
      if (!_stampMatches(next, widget.target)) {
        _dismissForSessionChange();
      }
    });
    ref.listen<bool>(appLockLockedProvider, (_, locked) {
      if (locked) {
        _dismissForSessionChange();
      }
    });

    final currentStamp = ref.watch(activeSessionStampProvider);
    final locked = ref.watch(appLockLockedProvider);
    if (!_stampMatches(currentStamp, widget.target) || locked) {
      _dismissForSessionChange();
    }

    return AlertDialog(
      title: const Text('确定删除此订阅？'),
      content: Text(widget.target.buildMessage()),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: semantic.danger),
          onPressed: () {
            final stamp = ref.read(activeSessionStampProvider);
            final isLocked = ref.read(appLockLockedProvider);
            if (!_stampMatches(stamp, widget.target) || isLocked) {
              Navigator.of(context).pop(false);
              return;
            }
            Navigator.of(context).pop(true);
          },
          child: const Text('确定删除'),
        ),
      ],
    );
  }
}

/// 执行单次 DELETE /api/subscriptions/{id}，防重入、校验会话代次、区分删除结果与刷新失败。
Future<void> executeDeleteSubscription({
  required ProviderContainer container,
  ScaffoldMessengerState? messenger,
  required DeleteTargetSnapshot target,
  void Function(String deletedId)? onDeleted,
}) async {
  if (_inFlightDeletes.contains(target.guardKey)) return;
  final stampBefore = container.read(activeSessionStampProvider);
  final lockedBefore = container.read(appLockLockedProvider);
  if (!_stampMatches(stampBefore, target) || lockedBefore) return;
  final repo = container.read(subscriptionRepositoryProvider);
  if (repo == null) return;

  _inFlightDeletes.add(target.guardKey);
  try {
    await repo.delete(target.subscriptionId);
    HapticFeedback.mediumImpact();

    // 无论当前是否已切服，都清理原实例该订阅的本地图标、待同步队列与冲突缓存。
    await container
        .read(iconSyncStoreProvider)
        .removeForSubscription(target.serverId, target.subscriptionId);
    container.read(iconRevisionTickProvider.notifier).bump();

    // 若请求返回时会话已切换/登出，绝不关闭新页面、不刷新新实例、不污染同 ID 数据。
    final stampAfter = container.read(activeSessionStampProvider);
    if (!_stampMatches(stampAfter, target)) {
      return;
    }

    onDeleted?.call(target.subscriptionId);

    String feedback = '已删除『${target.subscriptionName}』';
    try {
      await Future.wait([
        container.read(bootstrapControllerProvider.notifier).refresh(),
        container.read(dashboardControllerProvider.notifier).refresh(),
      ]);
    } catch (_) {
      feedback = '已删除『${target.subscriptionName}』，但刷新列表失败，请稍后重试';
    }
    if (_stampMatches(container.read(activeSessionStampProvider), target)) {
      messenger?.showSnackBar(SnackBar(content: Text(feedback)));
    }
  } on ApiException catch (e) {
    final stampAfter = container.read(activeSessionStampProvider);
    if (!_stampMatches(stampAfter, target)) return;

    if (e.isNetworkError) {
      messenger?.showSnackBar(
        SnackBar(
          content: const Text('删除结果待确认，请刷新核对'),
          action: SnackBarAction(
            label: '核对状态',
            onPressed: () {
              verifyDeleteOutcome(
                container: container,
                messenger: messenger,
                target: target,
                onConfirmedAbsent: onDeleted,
              );
            },
          ),
        ),
      );
      return;
    }
    // 明确拒绝（包含服务端 400 订阅不存在 / 403 无权限）不盲目按成功处理，保留原数据并提示原因。
    messenger?.showSnackBar(
      SnackBar(content: Text('删除失败：${e.message}')),
    );
  } catch (e) {
    final stampAfter = container.read(activeSessionStampProvider);
    if (!_stampMatches(stampAfter, target)) return;
    messenger?.showSnackBar(
      SnackBar(content: Text('删除失败：$e')),
    );
  } finally {
    _inFlightDeletes.remove(target.guardKey);
  }
}

/// 断网/超时后按原实例与原订阅 ID 回读权威状态，区分未找到 / 无权限 / 网络失败。
Future<void> verifyDeleteOutcome({
  required ProviderContainer container,
  ScaffoldMessengerState? messenger,
  required DeleteTargetSnapshot target,
  void Function(String deletedId)? onConfirmedAbsent,
}) async {
  if (!_stampMatches(container.read(activeSessionStampProvider), target)) {
    return;
  }
  final repo = container.read(subscriptionRepositoryProvider);
  if (repo == null) return;
  try {
    await repo.getById(target.subscriptionId);
    if (!_stampMatches(container.read(activeSessionStampProvider), target)) {
      return;
    }
    messenger?.showSnackBar(
      SnackBar(content: Text('核对结果：『${target.subscriptionName}』仍存在于服务端')),
    );
  } on ApiException catch (e) {
    if (!_stampMatches(container.read(activeSessionStampProvider), target)) {
      return;
    }
    if (e.statusCode == 404) {
      await container
          .read(iconSyncStoreProvider)
          .removeForSubscription(target.serverId, target.subscriptionId);
      container.read(iconRevisionTickProvider.notifier).bump();
      onConfirmedAbsent?.call(target.subscriptionId);
      try {
        await Future.wait([
          container.read(bootstrapControllerProvider.notifier).refresh(),
          container.read(dashboardControllerProvider.notifier).refresh(),
        ]);
      } catch (_) {}
      messenger?.showSnackBar(
        SnackBar(content: Text('核对结果：服务端已无『${target.subscriptionName}』')),
      );
    } else if (e.statusCode == 401 || e.statusCode == 403) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('无权限核对删除状态，请重新登录')),
      );
    } else if (e.isNetworkError) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('仍无法连接服务器，请稍后刷新核对')),
      );
    } else {
      messenger?.showSnackBar(
        SnackBar(content: Text('核对失败：${e.message}')),
      );
    }
  } catch (e) {
    if (!_stampMatches(container.read(activeSessionStampProvider), target)) {
      return;
    }
    messenger?.showSnackBar(SnackBar(content: Text('核对失败：$e')));
  }
}

class _SubscriptionActionsSheet extends ConsumerStatefulWidget {
  const _SubscriptionActionsSheet({
    required this.subscription,
    required this.timezone,
    required this.hostContext,
    required this.hostContainer,
    required this.hostMessenger,
    this.onDeleted,
    this.onMutated,
  });

  final Subscription subscription;
  final String timezone;
  final BuildContext hostContext;
  final ProviderContainer hostContainer;
  final ScaffoldMessengerState? hostMessenger;
  final void Function(String deletedId)? onDeleted;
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
        widget.hostMessenger?.showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        widget.hostMessenger
            ?.showSnackBar(SnackBar(content: Text('测试失败：$e')));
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
        widget.hostMessenger?.showSnackBar(
          SnackBar(content: Text(sub.isActive ? '已停用 ${sub.name}' : '已启用 ${sub.name}')),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        widget.hostMessenger?.showSnackBar(
          SnackBar(
            content: Text(e.isNetworkError ? '未能确认结果，请先刷新核对' : '切换失败：${e.message}'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        widget.hostMessenger
            ?.showSnackBar(SnackBar(content: Text('切换失败：$e')));
      }
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final target = DeleteTargetSnapshot.capture(
      widget.hostContainer,
      subscription: widget.subscription,
      timezone: widget.timezone,
    );
    if (target == null) return;
    // 先收起操作菜单并返回删除目标快照，由稳定页面上下文弹出唯一确认框。
    Navigator.of(context).pop(target);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final sub = widget.subscription;
    final amountText = sub.amount != null
        ? '${formatAmount(sub.amount, currency: sub.currency)} / ${sub.periodLabel}'
        : '未定价 · ${sub.periodLabel}';

    return AdaptiveSheet(
      title: sub.name,
      subtitle: amountText,
      maxWidth: 500,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: semantic.border),
          if (sub.canRenew)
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
            leading: const Icon(Icons.palette_outlined),
            title: const Text('更换图标'),
            onTap: () {
              final hostCtx = widget.hostContext;
              Navigator.of(context).pop();
              showSubscriptionIconPickerSheet(
                hostCtx,
                ref,
                subscription: sub,
              ).then((saved) {
                if (saved != null) widget.onMutated?.call();
              });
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
    );
  }
}
