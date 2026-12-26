import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/domain/expr_parser.dart';
import '../../core/domain/lunar.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/reminder_rule.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import 'widgets/lunar_date_picker_sheet.dart';
import 'widgets/math_amount_field.dart';
import 'widgets/reminder_rules_editor.dart';

class SubscriptionFormScreen extends ConsumerStatefulWidget {
  const SubscriptionFormScreen({
    super.key,
    this.editingSubscription,
    this.cloneFrom,
  });

  final Subscription? editingSubscription;
  final Subscription? cloneFrom;

  @override
  ConsumerState<SubscriptionFormScreen> createState() =>
      _SubscriptionFormScreenState();
}

class _SubscriptionFormScreenState
    extends ConsumerState<SubscriptionFormScreen> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _typeCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _periodCtrl;
  late final TextEditingController _notesCtrl;

  late String _currency;
  late String _mode; // 'cycle' | 'reset'
  late String _periodUnit; // 'day' | 'month' | 'year'
  late bool _useLunar;
  late bool _endOfMonth;
  late bool _autoRenew;
  late bool _isActive;
  DateTime? _startDate;
  late DateTime _expiryDate;
  late List<ReminderRule> _rules;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.editingSubscription != null;

  @override
  void initState() {
    super.initState();
    final bootstrap = ref.read(bootstrapControllerProvider).data;
    final tz = bootstrap?.timezone ?? 'Asia/Shanghai';
    final nowLocal = dateInTimezone(DateTime.now().toUtc(), tz);
    final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);

    final src = widget.editingSubscription ?? widget.cloneFrom;
    final isClone = widget.cloneFrom != null && widget.editingSubscription == null;

    _nameCtrl = TextEditingController(
      text: src == null ? '' : (isClone ? '${src.name} 副本' : src.name),
    );
    _typeCtrl = TextEditingController(text: src?.customType ?? '');
    _categoryCtrl = TextEditingController(text: src?.category ?? '');
    _amountCtrl = TextEditingController(
      text: src?.amount != null ? src!.amount!.toStringAsFixed(2) : '',
    );
    _periodCtrl = TextEditingController(
      text: (src?.periodValue ?? 1).toString(),
    );
    _notesCtrl = TextEditingController(text: src?.notes ?? '');

    _currency = (src?.currency ?? 'CNY').toUpperCase();
    if (!currencySymbols.containsKey(_currency)) _currency = 'CNY';
    _mode = src?.subscriptionMode ?? 'cycle';
    _periodUnit = src?.periodUnit ?? 'month';
    _useLunar = src?.useLunar ?? false;
    _endOfMonth = src?.endOfMonth ?? false;
    _autoRenew = src?.autoRenew ?? true;
    _isActive = src?.isActive ?? true;

    final startParsed =
        src?.startDate != null ? DateTime.tryParse(src!.startDate!)?.toUtc() : null;
    if (startParsed != null) {
      final sl = dateInTimezone(startParsed, tz);
      _startDate = DateTime.utc(sl.year, sl.month, sl.day);
    }

    final expParsed = src?.parsedExpiryDate;
    if (expParsed != null) {
      final el = dateInTimezone(expParsed, tz);
      _expiryDate = DateTime.utc(el.year, el.month, el.day);
    } else {
      _expiryDate = today.add(const Duration(days: 30));
    }

    _rules = src != null && src.reminderRules.isNotEmpty
        ? List<ReminderRule>.from(src.reminderRules)
        : defaultPresetReminderRules();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _typeCtrl.dispose();
    _categoryCtrl.dispose();
    _amountCtrl.dispose();
    _periodCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _applyQuickPeriod(int value, String unit) {
    HapticFeedback.selectionClick();
    setState(() {
      _periodCtrl.text = value.toString();
      _periodUnit = unit;
    });
  }

  String _formatDateWithLunar(DateTime utcDate) {
    final s = formatDateInTimezone(utcDate, 'UTC');
    if (!_useLunar) return s;
    final l = LunarCalendar.solar2lunar(utcDate.year, utcDate.month, utcDate.day);
    return l != null ? '$s（${l.monthStr}${l.dayStr}）' : s;
  }

  Future<void> _saveTemplate(String name, List<ReminderRule> rules) async {
    final configRepo = ref.read(configRepositoryProvider);
    final bootstrap = ref.read(bootstrapControllerProvider).data;
    if (configRepo == null || bootstrap == null) return;
    final existing = List<ReminderRuleTemplate>.from(
      bootstrap.config.reminderRuleTemplates,
    );
    final idx = existing.indexWhere((t) => t.name == name);
    final tpl = ReminderRuleTemplate(
      id: idx >= 0
          ? existing[idx].id
          : 'tpl-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      rules: rules,
    );
    if (idx >= 0) {
      existing[idx] = tpl;
    } else {
      existing.add(tpl);
    }
    try {
      await configRepo.saveReminderRuleTemplates(existing);
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已保存模版「$name」')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存模版失败：$e')));
      }
    }
  }

  Future<void> _deleteTemplate(ReminderRuleTemplate tpl) async {
    final configRepo = ref.read(configRepositoryProvider);
    final bootstrap = ref.read(bootstrapControllerProvider).data;
    if (configRepo == null || bootstrap == null) return;
    final next = bootstrap.config.reminderRuleTemplates
        .where((t) => t.id != tpl.id)
        .toList();
    try {
      await configRepo.saveReminderRuleTemplates(next);
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已删除模版「${tpl.name}」')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('删除模版失败：$e')));
      }
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写订阅名称');
      return;
    }

    double? amount;
    final rawAmt = _amountCtrl.text.trim();
    if (rawAmt.isNotEmpty) {
      final evaluated = ExprParser.evaluate(rawAmt);
      if (!evaluated.ok) {
        setState(() => _error = '金额算式无效：${evaluated.error}');
        return;
      }
      amount = evaluated.value;
      _amountCtrl.text = evaluated.formatted!;
    }

    final periodValue = int.tryParse(_periodCtrl.text.trim());
    if (periodValue == null || periodValue < 1 || periodValue > 1000) {
      setState(() => _error = '周期数值必须为 1–1000 的整数');
      return;
    }

    final repo = ref.read(subscriptionRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    final payload = <String, dynamic>{
      'name': name,
      'subscriptionMode': _mode,
      'customType': _typeCtrl.text.trim(),
      'category': _categoryCtrl.text.trim(),
      if (_startDate != null)
        'startDate': formatDateInTimezone(_startDate!, 'UTC'),
      'expiryDate': formatDateInTimezone(_expiryDate, 'UTC'),
      'periodValue': periodValue,
      'periodUnit': _periodUnit,
      'endOfMonth': _useLunar ? false : _endOfMonth,
      'notes': _notesCtrl.text.trim(),
      'amount': amount,
      'currency': _currency,
      'isActive': _isActive,
      'autoRenew': _autoRenew,
      'useLunar': _useLunar,
      'reminderRules': _rules.map((r) => r.toJson()).toList(),
    };

    try {
      if (_isEditing) {
        await repo.update(widget.editingSubscription!.id, payload);
      } else {
        await repo.create(payload);
      }
      HapticFeedback.mediumImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_isEditing ? '已保存修改' : '已创建订阅')),
      );
      context.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bootstrap = ref.watch(bootstrapControllerProvider).data;
    final categories = bootstrap?.categories ?? const <String>[];
    final templates = bootstrap?.config.reminderRuleTemplates ?? const [];
    final semantic = context.semantic;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? '编辑订阅'
              : (widget.cloneFrom != null ? '克隆订阅' : '新建订阅'),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: AdaptiveContentFrame(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          children: [
          if (_error != null) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: semantic.dangerSoft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: semantic.danger.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                _error!,
                style: TextStyle(color: semantic.danger, fontSize: 13),
              ),
            ),
          ],
          _FormSection('基本信息'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '订阅名称 *',
                      hintText: '例如：iCloud+ / Netflix',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _typeCtrl,
                          decoration: const InputDecoration(
                            labelText: '类型',
                            hintText: '如：VPS / 域名 / 会员',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _categoryCtrl,
                          decoration: const InputDecoration(
                            labelText: '分类',
                            hintText: '选择或直接输入',
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (categories.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: categories.map((cat) {
                        return ChoiceChip(
                          label: Text(cat),
                          visualDensity: VisualDensity.compact,
                          selected: _categoryCtrl.text.trim() == cat,
                          onSelected: (_) {
                            setState(() => _categoryCtrl.text = cat);
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '备注',
                      hintText: '账号、用途或注意事项',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _FormSection('金额与币种'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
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
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _currency = v);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _FormSection('周期与日期'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'cycle', label: Text('循环订阅')),
                      ButtonSegment(value: 'reset', label: Text('到期重置')),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (s) => setState(() => _mode = s.first),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        label: const Text('月付'),
                        onPressed: () => _applyQuickPeriod(1, 'month'),
                      ),
                      ActionChip(
                        label: const Text('季付'),
                        onPressed: () => _applyQuickPeriod(3, 'month'),
                      ),
                      ActionChip(
                        label: const Text('半年'),
                        onPressed: () => _applyQuickPeriod(6, 'month'),
                      ),
                      ActionChip(
                        label: const Text('年付'),
                        onPressed: () => _applyQuickPeriod(1, 'year'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _periodCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '周期数值'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _periodUnit,
                          decoration: const InputDecoration(labelText: '单位'),
                          items: const [
                            DropdownMenuItem(value: 'day', child: Text('天')),
                            DropdownMenuItem(value: 'month', child: Text('月')),
                            DropdownMenuItem(value: 'year', child: Text('年')),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _periodUnit = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _DatePickRow(
                    label: '到期日期 *',
                    value: _formatDateWithLunar(_expiryDate),
                    onTap: () async {
                      final picked = await showLunarDatePickerSheet(
                        context,
                        initialDate: _expiryDate,
                        initialLunarMode: _useLunar,
                        title: '选择到期日期',
                      );
                      if (picked != null && mounted) {
                        setState(() => _expiryDate = picked);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  _DatePickRow(
                    label: '开始日期（可选）',
                    value: _startDate != null
                        ? _formatDateWithLunar(_startDate!)
                        : '未设置',
                    onTap: () async {
                      final picked = await showLunarDatePickerSheet(
                        context,
                        initialDate: _startDate ?? _expiryDate,
                        initialLunarMode: _useLunar,
                        title: '选择开始日期',
                      );
                      if (picked != null && mounted) {
                        setState(() => _startDate = picked);
                      }
                    },
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('使用农历周期'),
                    value: _useLunar,
                    onChanged: (v) => setState(() {
                      _useLunar = v;
                      if (v) _endOfMonth = false;
                    }),
                  ),
                  if (!_useLunar)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('每月最后一天'),
                      subtitle: const Text('适合月末固定账单'),
                      value: _endOfMonth,
                      onChanged: (v) => setState(() => _endOfMonth = v),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('自动续订'),
                    value: _autoRenew,
                    onChanged: (v) => setState(() => _autoRenew = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('启用订阅'),
                    value: _isActive,
                    onChanged: (v) => setState(() => _isActive = v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _FormSection('提醒规则'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: ReminderRulesEditor(
                rules: _rules,
                templates: templates,
                onChanged: (next) => setState(() => _rules = next),
                onSaveTemplate: _saveTemplate,
                onDeleteTemplate: _deleteTemplate,
              ),
            ),
          ),
          const SizedBox(height: 22),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: Text(_isEditing ? '保存修改' : '创建订阅'),
          ),
        ],
        ),
      ),
    );
  }
}

class _FormSection extends StatelessWidget {
  const _FormSection(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: context.semantic.tertiaryText,
        ),
      ),
    );
  }
}

class _DatePickRow extends StatelessWidget {
  const _DatePickRow({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: semantic.fill1,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: semantic.border),
        ),
        child: Row(
          children: [
            Text(label, style: TextStyle(color: semantic.secondaryText)),
            const Spacer(),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded,
                size: 18, color: semantic.tertiaryText),
          ],
        ),
      ),
    );
  }
}
