import 'package:material_ui/material_ui.dart';

import '../../../core/domain/currency_format.dart';
import '../../../core/domain/date_utils.dart';
import '../../../core/domain/expr_parser.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../../../data/models/payment_record.dart';
import 'lunar_date_picker_sheet.dart';
import 'math_amount_field.dart';

class PaymentEditPayload {
  const PaymentEditPayload({
    required this.date,
    required this.amount,
    required this.currency,
    required this.note,
  });

  final String date;
  final double amount;
  final String currency;
  final String note;

  Map<String, dynamic> toJson() => {
        'date': date,
        'amount': amount,
        'currency': currency,
        'note': note,
      };
}

/// X06 支付记录编辑弹窗（展示修改前后对比，复用算式键盘与公历/农历选择器）。
Future<PaymentEditPayload?> showPaymentEditorSheet(
  BuildContext context, {
  required PaymentRecord payment,
  required String timezone,
}) {
  return showModalBottomSheet<PaymentEditPayload>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _PaymentEditorSheet(
      payment: payment,
      timezone: timezone,
    ),
  );
}

class _PaymentEditorSheet extends StatefulWidget {
  const _PaymentEditorSheet({
    required this.payment,
    required this.timezone,
  });

  final PaymentRecord payment;
  final String timezone;

  @override
  State<_PaymentEditorSheet> createState() => _PaymentEditorSheetState();
}

class _PaymentEditorSheetState extends State<_PaymentEditorSheet> {
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  late String _currency;
  late DateTime _selectedDate;
  late final String _origDateStr;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.payment;
    _currency = currencySymbols.containsKey(p.currency) ? p.currency : 'CNY';
    _amountCtrl = TextEditingController(text: p.amount.toStringAsFixed(2));
    _noteCtrl = TextEditingController(text: p.note);
    final parsedDate =
        DateTime.tryParse(p.date)?.toUtc() ?? DateTime.now().toUtc();
    final localDate = dateInTimezone(parsedDate, widget.timezone);
    _selectedDate = DateTime.utc(localDate.year, localDate.month, localDate.day);
    _origDateStr = formatDateInTimezone(_selectedDate, 'UTC');
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    final evaluated = ExprParser.evaluate(_amountCtrl.text.trim());
    if (!evaluated.ok || evaluated.value == null || !evaluated.value!.isFinite) {
      setState(() => _error = evaluated.error ?? '请输入有效金额');
      return;
    }
    Navigator.of(context).pop(
      PaymentEditPayload(
        date: formatDateInTimezone(_selectedDate, 'UTC'),
        amount: evaluated.value!,
        currency: _currency,
        note: _noteCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final p = widget.payment;
    final newDateStr = formatDateInTimezone(_selectedDate, 'UTC');

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: LiquidGlassSheet(
          maxWidth: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '编辑支付记录',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  '原记录：$_origDateStr · ${formatAmount(p.amount, currency: p.currency)}'
                  '${p.note.isNotEmpty ? ' · ${p.note}' : ''}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: semantic.tertiaryText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 14),
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final picked = await showLunarDatePickerSheet(
                      context,
                      initialDate: _selectedDate,
                      title: '选择支付日期',
                    );
                    if (picked != null && mounted) {
                      setState(() => _selectedDate = picked);
                    }
                  },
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
                        const Text('支付日期'),
                        const Spacer(),
                        Text(
                          newDateStr,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: MathAmountField(
                        controller: _amountCtrl,
                        currency: _currency,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<String>(
                        initialValue: _currency,
                        decoration: const InputDecoration(labelText: '币种'),
                        items: currencySymbols.keys
                            .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _currency = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _noteCtrl,
                  decoration: const InputDecoration(labelText: '备注'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: TextStyle(fontSize: 12.5, color: semantic.danger),
                  ),
                ],
                const SizedBox(height: 18),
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
                        onPressed: _confirm,
                        child: const Text('保存修改'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
