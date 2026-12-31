import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/date_utils.dart';
import '../../../core/domain/expr_parser.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/request_ticket.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/adaptive_sheet.dart';
import '../../../core/widgets/glass_action.dart';
import '../../../data/models/subscription.dart';
import '../../auth/auth_controller.dart';
import '../../auth/session_scope.dart';
import '../unknown_write_tracker.dart';
import 'lunar_date_picker_sheet.dart';
import 'math_amount_field.dart';

/// X05 续费确认弹层（列表与详情共用；防连点、不硬编码 +30 天、明确区分超时与同步失败）。
Future<Subscription?> showRenewSheet(
  BuildContext context,
  WidgetRef ref,
  Subscription subscription,
  String timezone, {
  bool showSuccessSnackBar = true,
}) {
  if (!subscription.canRenew) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('该订阅模式不支持续订')),
    );
    return Future<Subscription?>.value(null);
  }
  return showModalBottomSheet<Subscription>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RenewSheet(
      subscription: subscription,
      timezone: timezone,
      showSuccessSnackBar: showSuccessSnackBar,
    ),
  );
}

class _RenewSheet extends ConsumerStatefulWidget {
  const _RenewSheet({
    required this.subscription,
    required this.timezone,
    this.showSuccessSnackBar = true,
  });

  final Subscription subscription;
  final String timezone;
  final bool showSuccessSnackBar;

  @override
  ConsumerState<_RenewSheet> createState() => _RenewSheetState();
}

class _RenewSheetState extends ConsumerState<_RenewSheet> {
  late final TextEditingController _amountCtrl;
  final TextEditingController _noteCtrl = TextEditingController(text: '手动续订');
  late DateTime _paymentDate;
  int _multiplier = 1;
  bool _submitting = false;
  bool _savedPendingSync = false;
  Subscription? _savedSub;
  String? _error;

  @override
  void initState() {
    super.initState();
    final nowLocal = dateInTimezone(DateTime.now().toUtc(), widget.timezone);
    _paymentDate = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
    final baseAmount = widget.subscription.amount;
    _amountCtrl = TextEditingController(
      text: baseAmount != null ? baseAmount.toStringAsFixed(2) : '',
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPaymentDate() async {
    final picked = await showLunarDatePickerSheet(
      context,
      initialDate: _paymentDate,
      initialLunarMode: widget.subscription.useLunar,
      title: '选择支付日期',
    );
    if (picked != null && mounted) {
      setState(() => _paymentDate = picked);
    }
  }

  Future<void> _retrySyncOnly() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted) return;
      Navigator.of(context).pop(_savedSub);
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = '已保存，数据同步失败，请稍后重试读取';
        });
      }
    }
  }

  String get _trackerKey => 'renew:${widget.subscription.id}';

  Future<void> _reconcileUnknown() async {
    final stamp = ref.read(activeSessionStampProvider);
    if (stamp == null || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      final subs =
          ref.read(bootstrapControllerProvider).data?.subscriptions ?? const [];
      final res = ref.read(unknownWriteTrackerProvider).reconcileAfterRefresh(
            stamp,
            _trackerKey,
            subs,
            timezone: widget.timezone,
          );
      if (!mounted) return;
      if (res.status == UnknownWriteStatus.verifiedApplied) {
        await ref.read(dashboardControllerProvider.notifier).refresh();
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(res.message)),
        );
        Navigator.of(context).pop(res.matched ?? widget.subscription);
        return;
      }
      setState(() {
        _submitting = false;
        _error = res.message;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = '核对失败，请检查网络后重试';
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_savedPendingSync) {
      await _retrySyncOnly();
      return;
    }

    final repo = ref.read(subscriptionRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;

    final tracker = ref.read(unknownWriteTrackerProvider);
    if (stamp != null) {
      final pending = tracker.getRecord(stamp, _trackerKey);
      if (pending != null && !pending.manualRetryAllowed) {
        setState(() => _error = '上次续订结果待核对，请先点击「再次核对」或显式确认重试');
        return;
      }
      if (!tracker.beginInFlight(stamp, _trackerKey)) {
        return;
      }
    }

    double? amount;
    final rawAmt = _amountCtrl.text.trim();
    if (rawAmt.isNotEmpty) {
      final evaluated = ExprParser.evaluate(rawAmt);
      if (!evaluated.ok) {
        if (stamp != null) tracker.endInFlight(stamp, _trackerKey);
        setState(() => _error = evaluated.error);
        return;
      }
      amount = evaluated.value;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    final paymentDateStr = formatDateInTimezone(_paymentDate, 'UTC');
    final noteText = _noteCtrl.text.trim();
    Subscription updated;
    try {
      updated = await repo.renew(
        widget.subscription.id,
        paymentDate: paymentDateStr,
        amount: amount,
        periodMultiplier: _multiplier,
        note: noteText,
      );
    } on ApiException catch (e) {
      if (stamp != null) {
        tracker.endInFlight(stamp, _trackerKey);
        if (e.isNetworkError || (e.statusCode != null && e.statusCode! >= 500)) {
          tracker.recordUnknown(
            stamp,
            _trackerKey,
            UnknownWriteRecord(
              kind: UnknownWriteKind.renew,
              subscriptionId: widget.subscription.id,
              baselineExpiry: widget.subscription.expiryDate,
              baselineAmount: widget.subscription.amount,
              baselinePaymentIds: widget.subscription.paymentHistory
                  .map((p) => p.id)
                  .toSet(),
              expectedAmount: amount ?? widget.subscription.amount,
              expectedCurrency: widget.subscription.currency,
              expectedPaymentDate: paymentDateStr,
              expectedPaymentNote: noteText,
              recordedAt: DateTime.now().toUtc(),
              message: '提交状态未知，请先核对，避免重复续订',
            ),
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = (e.isNetworkError ||
                (e.statusCode != null && e.statusCode! >= 500))
            ? '提交状态未知，请先核对，避免重复续订'
            : e.message;
      });
      return;
    } catch (e) {
      if (stamp != null) tracker.endInFlight(stamp, _trackerKey);
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.toString();
      });
      return;
    }

    if (stamp != null) {
      tracker.endInFlight(stamp, _trackerKey);
      tracker.clear(stamp, _trackerKey);
      final tickets = ref.read(requestTicketAllocatorProvider);
      tickets.invalidateResource(stamp, 'bootstrap');
      tickets.invalidateResource(stamp, 'dashboard');
    }

    if (!mounted) return;
    HapticFeedback.mediumImpact();
    if (stamp != null && ref.read(activeSessionStampProvider) != stamp) {
      Navigator.of(context).pop(updated);
      return;
    }

    try {
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted) return;
      if (widget.showSuccessSnackBar) {
        final newExp = updated.parsedExpiryDate;
        final expStr = newExp != null
            ? formatDateInTimezone(newExp, widget.timezone)
            : updated.expiryDate;
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(content: Text('续订成功，新到期日：$expStr')),
        );
      }
      Navigator.of(context).pop(updated);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _savedPendingSync = true;
        _savedSub = updated;
        _error = '已保存，数据同步失败，点击下方仅重试读取';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final sub = widget.subscription;
    final stamp = ref.watch(activeSessionStampProvider);
    final unknownRecord = stamp != null
        ? ref.read(unknownWriteTrackerProvider).getRecord(stamp, _trackerKey)
        : null;
    final isReset = sub.subscriptionMode == 'reset';
    final curExp = sub.parsedExpiryDate;
    final curExpStr =
        curExp != null ? formatDateInTimezone(curExp, widget.timezone) : '-';

    return AdaptiveSheet(
      title: '续订：${sub.name}',
      subtitle:
          '当前到期：$curExpStr · ${isReset ? '到期重置（从支付日起算）' : '循环订阅（从到期日接续）'} · 最终日期以服务端返回为准',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _savedPendingSync ? null : _pickPaymentDate,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 14,
              ),
              decoration: BoxDecoration(
                color: semantic.fill1,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: semantic.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.calendar_today_outlined,
                      size: 18, color: semantic.secondaryText),
                  const SizedBox(width: 10),
                  Text(
                    '支付日期',
                    style: TextStyle(color: semantic.secondaryText),
                  ),
                  const Spacer(),
                  Text(
                    formatDateInTimezone(_paymentDate, 'UTC'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded,
                      size: 18, color: semantic.tertiaryText),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          MathAmountField(
            controller: _amountCtrl,
            currency: sub.currency,
            labelText: '实付金额（${sub.currency}）',
          ),
          const SizedBox(height: 12),
          Text(
            '续订周期倍数（单次 ${sub.periodLabel}）',
            style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [1, 2, 3, 6, 12].map((m) {
              return ChoiceChip(
                label: Text('$m×'),
                selected: _multiplier == m,
                onSelected: _savedPendingSync
                    ? null
                    : (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _multiplier = m);
                      },
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            enabled: !_savedPendingSync,
            decoration: const InputDecoration(
              labelText: '备注',
              hintText: '手动续订',
            ),
          ),
          if (unknownRecord != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: semantic.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: semantic.amber.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    unknownRecord.message,
                    style: TextStyle(
                      color: semantic.amber,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const Key('renew_reconcile_button'),
                          onPressed: _submitting ? null : _reconcileUnknown,
                          child: const Text('再次核对'),
                        ),
                      ),
                      if (!unknownRecord.manualRetryAllowed) ...[
                        const SizedBox(width: 8),
                        TextButton(
                          key: const Key('renew_allow_retry_button'),
                          onPressed: _submitting || stamp == null
                              ? null
                              : () {
                                  ref
                                      .read(unknownWriteTrackerProvider)
                                      .allowManualRetryOnce(stamp, _trackerKey);
                                  setState(() {});
                                },
                          child: const Text('确认重试'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ] else if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(
                color: _savedPendingSync ? semantic.amber : semantic.danger,
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
      footer: Row(
        children: [
          Expanded(
            child: GlassCapsuleButton(
              label: _savedPendingSync ? '关闭' : '取消',
              tone: GlassActionTone.neutral,
              size: GlassCapsuleSize.primary,
              expand: true,
              onPressed: _submitting
                  ? null
                  : () => Navigator.of(context).pop(_savedSub),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: GlassCapsuleButton(
              key: const Key('renew_confirm_button'),
              label: _savedPendingSync ? '仅重试同步' : '确认续订',
              tone: GlassActionTone.accent,
              size: GlassCapsuleSize.primary,
              expand: true,
              loading: _submitting,
              onPressed: _submitting ? null : _submit,
            ),
          ),
        ],
      ),
    );
  }
}
