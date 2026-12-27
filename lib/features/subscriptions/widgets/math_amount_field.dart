import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/currency_format.dart';
import '../../../core/domain/expr_parser.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/adaptive_sheet.dart';
import '../../../core/widgets/glass_action.dart';

/// 支持四则运算的原生金额输入框 + 自定义算式键盘弹窗。
class MathAmountField extends StatefulWidget {
  const MathAmountField({
    super.key,
    required this.controller,
    this.currency = 'CNY',
    this.labelText = '金额',
    this.hintText = '支持算式，如 (15+3)*12/2',
    this.onEvaluated,
  });

  final TextEditingController controller;
  final String currency;
  final String labelText;
  final String hintText;
  final ValueChanged<double?>? onEvaluated;

  @override
  State<MathAmountField> createState() => _MathAmountFieldState();
}

class _MathAmountFieldState extends State<MathAmountField> {
  ExprResult? _preview;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _recompute();
  }

  @override
  void didUpdateWidget(covariant MathAmountField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
      _recompute();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() => _recompute();

  void _recompute() {
    final text = widget.controller.text.trim();
    if (text.isEmpty) {
      if (_preview != null) setState(() => _preview = null);
      return;
    }
    final res = ExprParser.evaluate(text);
    setState(() => _preview = res);
  }

  void _applyEvaluated() {
    final res = _preview;
    if (res != null && res.ok && res.formatted != null) {
      HapticFeedback.selectionClick();
      widget.controller.text = res.formatted!;
      widget.controller.selection = TextSelection.fromPosition(
        TextPosition(offset: widget.controller.text.length),
      );
      widget.onEvaluated?.call(res.value);
    }
  }

  Future<void> _openKeypad() async {
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => MathKeypadSheet(
        initialExpression: widget.controller.text,
        currency: widget.currency,
      ),
    );
    if (result != null) {
      widget.controller.text = result;
      widget.controller.selection = TextSelection.fromPosition(
        TextPosition(offset: result.length),
      );
      final evaluated = ExprParser.evaluate(result);
      widget.onEvaluated?.call(evaluated.ok ? evaluated.value : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final symbol = getCurrencySymbol(widget.currency);
    final hasExprHint =
        _preview != null && widget.controller.text.trim().isNotEmpty;

    return TextField(
      controller: widget.controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _applyEvaluated(),
      decoration: InputDecoration(
        labelText: widget.labelText,
        hintText: widget.hintText,
        prefixText: '$symbol ',
        prefixStyle: TextStyle(
          color: semantic.secondaryText,
          fontWeight: FontWeight.w600,
        ),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasExprHint)
              Flexible(
                child: GestureDetector(
                  onTap: _applyEvaluated,
                  child: Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _preview!.ok
                          ? semantic.onlineSoft
                          : semantic.dangerSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _preview!.ok
                          ? '= ${_preview!.formatted}'
                          : _preview!.error!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color:
                            _preview!.ok ? semantic.online : semantic.danger,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            IconButton(
              key: const Key('math_keypad_button'),
              tooltip: '算式键盘',
              icon: const Icon(Icons.calculate_outlined, size: 22),
              onPressed: _openKeypad,
            ),
          ],
        ),
      ),
    );
  }
}

class MathKeypadSheet extends StatefulWidget {
  const MathKeypadSheet({
    super.key,
    required this.initialExpression,
    this.currency = 'CNY',
  });

  final String initialExpression;
  final String currency;

  @override
  State<MathKeypadSheet> createState() => _MathKeypadSheetState();
}

class _MathKeypadSheetState extends State<MathKeypadSheet> {
  late String _expr;

  @override
  void initState() {
    super.initState();
    _expr = widget.initialExpression.trim();
  }

  void _append(String token) {
    HapticFeedback.selectionClick();
    setState(() => _expr += token);
  }

  void _backspace() {
    if (_expr.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _expr = _expr.substring(0, _expr.length - 1));
  }

  void _clear() {
    HapticFeedback.lightImpact();
    setState(() => _expr = '');
  }

  void _confirm() {
    if (_expr.trim().isEmpty) {
      Navigator.of(context).pop('');
      return;
    }
    final res = ExprParser.evaluate(_expr);
    if (!res.ok || res.formatted == null) return;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(res.formatted!);
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final res = _expr.trim().isEmpty ? null : ExprParser.evaluate(_expr);
    final canCommit = _expr.trim().isEmpty || (res?.ok == true);
    final symbol = getCurrencySymbol(widget.currency);

    final rows = <List<String>>[
      ['C', '(', ')', '÷'],
      ['7', '8', '9', '×'],
      ['4', '5', '6', '−'],
      ['1', '2', '3', '＋'],
      ['0', '.', '⌫', '完成'],
    ];

    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            Navigator.of(context).pop();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) {
            if (canCommit) _confirm();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AdaptiveSheet(
        title: '算式键盘',
        subtitle: '支持四则运算与括号（${widget.currency}）',
        maxWidth: 460,
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        trailing: GlassIconButton(
          tooltip: '关闭',
          icon: Icons.close_rounded,
          onPressed: () => Navigator.of(context).pop(),
        ),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: semantic.fill1,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: semantic.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _expr.isEmpty ? '0' : _expr,
                    key: const Key('keypad_expr_display'),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    res == null
                        ? '$symbol 0.00'
                        : res.ok
                            ? '= $symbol${res.formatted}'
                            : res.error ?? '算式错误',
                    key: const Key('keypad_preview_display'),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: res == null
                          ? semantic.tertiaryText
                          : res.ok
                              ? semantic.online
                              : semantic.danger,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ...rows.map((row) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: row.map((label) {
                    final isDone = label == '完成';
                    final isOp =
                        const {'÷', '×', '−', '＋', '(', ')'}.contains(label);
                    final isAction = label == 'C' || label == '⌫';

                    final bgColor = isDone
                        ? (canCommit
                            ? theme.colorScheme.primary
                            : semantic.fill2)
                        : isOp
                            ? theme.colorScheme.primary.withValues(alpha: 0.14)
                            : isAction
                                ? semantic.fill2
                                : semantic.fill1;

                    final fgColor = isDone
                        ? (canCommit
                            ? theme.colorScheme.onPrimary
                            : semantic.tertiaryText)
                        : isOp
                            ? theme.colorScheme.primary
                            : label == 'C'
                                ? semantic.danger
                                : theme.colorScheme.onSurface;

                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Material(
                          color: bgColor,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: isDone
                                ? (canCommit ? _confirm : null)
                                : label == 'C'
                                    ? _clear
                                    : label == '⌫'
                                        ? _backspace
                                        : () => _append(label),
                            child: SizedBox(
                              height: 50,
                              child: Center(
                                child: label == '⌫'
                                    ? Icon(Icons.backspace_outlined,
                                        size: 20, color: fgColor)
                                    : Text(
                                        label,
                                        style: TextStyle(
                                          fontSize: isDone ? 16 : 20,
                                          fontWeight: FontWeight.w600,
                                          color: fgColor,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
