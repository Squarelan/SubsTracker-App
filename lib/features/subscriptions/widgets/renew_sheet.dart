import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/date_utils.dart';
import '../../../core/domain/expr_parser.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/subscription.dart';
import '../../auth/auth_controller.dart';
import 'lunar_date_picker_sheet.dart';
import 'math_amount_field.dart';

Future<Subscription?> showRenewSheet(
  BuildContext context,
  WidgetRef ref,
  Subscription subscription,
  String timezone,
) {
  return showModalBottomSheet<Subscription>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RenewSheet(
      subscription: subscription,
      timezone: timezone,
    ),
  );
}

class _RenewSheet extends ConsumerStatefulWidget {
  const _RenewSheet({
    required this.subscription,
    required this.timezone,
  });

  final Subscription subscription;
  final String timezone;

  @override
  ConsumerState<_RenewSheet> createState() => _RenewSheetState();
}

class _RenewSheetState extends ConsumerState<_RenewSheet> {
  late final TextEditingController _amountCtrl;
  final TextEditingController _noteCtrl = TextEditingController(text: '手动续订');
  late DateTime _paymentDate;
  int _multiplier = 1;
  bool _submitting = false;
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

  Future<void> _submit() async {
    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;

    double? amount;
    final rawAmt = _amountCtrl.text.trim();
    if (rawAmt.isNotEmpty) {
      final evaluated = ExprParser.evaluate(rawAmt);
      if (!evaluated.ok) {
        setState(() => _error = evaluated.error);
        return;
      }
      amount = evaluated.value;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final updated = await repo.renew(
        widget.subscription.id,
        paymentDate: formatDateInTimezone(_paymentDate, 'UTC'),
        amount: amount,
        periodMultiplier: _multiplier,
        note: _noteCtrl.text.trim(),
      );
      HapticFeedback.mediumImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted) return;
      final newExp = updated.parsedExpiryDate;
      final expStr = newExp != null
          ? formatDateInTimezone(newExp, widget.timezone)
          : updated.expiryDate;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('续订成功，新到期日：$expStr')),
      );
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final sub = widget.subscription;
    final isReset = sub.subscriptionMode == 'reset';
    final curExp = sub.parsedExpiryDate;
    final curExpStr =
        curExp != null ? formatDateInTimezone(curExp, widget.timezone) : '-';

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: semantic.cardSurface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: semantic.border)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: semantic.fill2,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '续订：${sub.name}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '当前到期：$curExpStr · ${isReset ? '到期重置（从支付日起算）' : '循环订阅（从到期日接续）'}',
                  style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
                ),
                const SizedBox(height: 16),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickPaymentDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: semantic.fill1,
                      borderRadius: BorderRadius.circular(12),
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
                  children: [1, 2, 3, 6, 12].map((m) {
                    return ChoiceChip(
                      label: Text('$m×'),
                      selected: _multiplier == m,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        setState(() => _multiplier = m);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(
                    labelText: '备注',
                    hintText: '手动续订',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: semantic.danger, fontSize: 13),
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('确认续订'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
