import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../../../data/models/reminder_rule.dart';

String _ruleId() {
  final rng = Random.secure();
  final hex = List.generate(
    12,
    (_) => rng.nextInt(16).toRadixString(16),
  ).join();
  return 'rule-$hex';
}

List<ReminderRule> defaultPresetReminderRules() {
  final now = DateTime.now().toUtc().toIso8601String();
  return [
    ReminderRule(
      id: _ruleId(),
      type: 'before_expiry',
      value: 7,
      unit: 'days',
      matchMode: 'exact',
      isEnabled: true,
      createdAt: now,
    ),
    ReminderRule(
      id: _ruleId(),
      type: 'before_expiry',
      value: 3,
      unit: 'days',
      matchMode: 'exact',
      isEnabled: true,
      createdAt: now,
    ),
    ReminderRule(
      id: _ruleId(),
      type: 'before_expiry',
      value: 1,
      unit: 'days',
      matchMode: 'exact',
      isEnabled: true,
      createdAt: now,
    ),
    ReminderRule(
      id: _ruleId(),
      type: 'on_expiry',
      value: 0,
      unit: 'days',
      isEnabled: true,
      createdAt: now,
    ),
  ];
}

String describeReminderRule(ReminderRule rule) {
  final windowSuffix = switch (rule.repeatInWindow) {
    'once' => ' · 每天1次',
    'every_hour' => ' · 每时段重复',
    _ => '',
  };
  return switch (rule.type) {
    'on_expiry' => '到期当天$windowSuffix',
    'after_expiry' =>
      '逾期后每 ${rule.repeatInterval ?? 24} 小时 · ${switch (rule.repeatUntil) {
        'acknowledged' => '直到确认',
        'never' => '持续提醒',
        _ => '直到续费',
      }}',
    _ =>
      '提前 ${rule.value} ${rule.unit == 'hours' ? '小时' : '天'}'
          '（${rule.matchMode == 'exact' ? '仅该天' : '期内每天'}）$windowSuffix',
  };
}

class ReminderRulesEditor extends StatelessWidget {
  const ReminderRulesEditor({
    super.key,
    required this.rules,
    required this.templates,
    required this.onChanged,
    this.onSaveTemplate,
    this.onDeleteTemplate,
  });

  final List<ReminderRule> rules;
  final List<ReminderRuleTemplate> templates;
  final ValueChanged<List<ReminderRule>> onChanged;
  final Future<void> Function(String name, List<ReminderRule> rules)?
      onSaveTemplate;
  final Future<void> Function(ReminderRuleTemplate template)? onDeleteTemplate;

  Future<void> _editRule(
    BuildContext context, {
    ReminderRule? existing,
    int? index,
  }) async {
    final result = await showModalBottomSheet<ReminderRule>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RuleEditorSheet(existing: existing),
    );
    if (result == null) return;
    final next = List<ReminderRule>.from(rules);
    if (index != null && index >= 0 && index < next.length) {
      next[index] = result;
    } else {
      next.add(result);
    }
    onChanged(next);
  }

  Future<void> _applyRulesWithConfirm(
    BuildContext context,
    List<ReminderRule> nextRules, {
    String label = '模版规则',
  }) async {
    if (rules.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('替换当前规则'),
          content: Text(
            '当前已有 ${rules.length} 条提醒规则，使用「$label」将会替换现有规则。',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('替换'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    HapticFeedback.selectionClick();
    onChanged(nextRules);
  }

  List<ReminderRule> _cloneTemplateRules(List<ReminderRule> source) {
    final now = DateTime.now().toUtc().toIso8601String();
    return source
        .map(
          (r) => ReminderRule(
            id: _ruleId(),
            type: r.type,
            value: r.type == 'before_expiry' ? r.value : 0,
            unit: r.type == 'before_expiry' ? r.unit : 'days',
            matchMode: r.type == 'before_expiry' ? (r.matchMode ?? 'exact') : null,
            repeatInWindow: (r.type == 'on_expiry' ||
                    (r.type == 'before_expiry' && r.unit != 'hours'))
                ? r.repeatInWindow
                : null,
            repeatInterval:
                r.type == 'after_expiry' ? (r.repeatInterval ?? 24) : null,
            repeatUntil: r.type == 'after_expiry' ? r.repeatUntil : 'renewed',
            isEnabled: r.isEnabled,
            createdAt: now,
            acknowledgedAt: null,
          ),
        )
        .toList();
  }

  Future<void> _openTemplatesSheet(BuildContext context) async {
    final semantic = context.semantic;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        top: false,
        child: LiquidGlassSheet(
          maxWidth: 480,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '规则模版（云端同步）',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  minVerticalPadding: 12,
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('内置预设：7/3/1 天 + 当天'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _applyRulesWithConfirm(
                      context,
                      defaultPresetReminderRules(),
                      label: '内置预设：7/3/1 天 + 当天',
                    );
                  },
                ),
                ...templates.map(
                  (tpl) => ListTile(
                    minVerticalPadding: 12,
                    leading: const Icon(Icons.bookmark_outline_rounded),
                    title: Text(tpl.name),
                    subtitle: Text('${tpl.rules.length} 条规则'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _applyRulesWithConfirm(
                        context,
                        _cloneTemplateRules(tpl.rules),
                        label: tpl.name,
                      );
                    },
                    trailing: onDeleteTemplate == null
                        ? null
                        : IconButton(
                            tooltip: '删除模版',
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: semantic.danger,
                            ),
                            onPressed: () async {
                              Navigator.of(ctx).pop();
                              await onDeleteTemplate!(tpl);
                            },
                          ),
                  ),
                ),
                if (onSaveTemplate != null && rules.isNotEmpty) ...[
                  Divider(height: 16, color: semantic.border),
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      final name = await _promptTemplateName(context);
                      if (name != null && name.isNotEmpty) {
                        await onSaveTemplate!(name, rules);
                      }
                    },
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text('将当前规则存为模版'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<String?> _promptTemplateName(BuildContext context) async {
    final ctrl = TextEditingController();
    final existingNames =
        templates.map((t) => t.name.trim().toLowerCase()).toSet();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final trimmed = ctrl.text.trim();
          final isDuplicate =
              trimmed.isNotEmpty && existingNames.contains(trimmed.toLowerCase());
          return AlertDialog(
            title: const Text('存为规则模版'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              maxLength: 40,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: '模版名称',
                hintText: '例如：保号卡每天催',
                helperText: isDuplicate ? '已存在同名模版，保存后可能产生重复条目' : null,
                helperStyle: isDuplicate
                    ? TextStyle(color: context.semantic.amber)
                    : null,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: trimmed.isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop(trimmed),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    ctrl.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
              label: const Text('预设：7/3/1/当天'),
              onPressed: () => _applyRulesWithConfirm(
                context,
                defaultPresetReminderRules(),
                label: '预设：7/3/1/当天',
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.bookmarks_outlined, size: 16),
              label: Text('模版${templates.isNotEmpty ? ' (${templates.length})' : ''}'),
              onPressed: () => _openTemplatesSheet(context),
            ),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 16),
              label: const Text('添加规则'),
              onPressed: () => _editRule(context),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (rules.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: semantic.fill1,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: semantic.border),
            ),
            child: Text(
              '当前未配置提醒规则（静音状态）',
              style: TextStyle(fontSize: 13, color: semantic.tertiaryText),
              textAlign: TextAlign.center,
            ),
          )
        else
          ...rules.asMap().entries.map((entry) {
            final idx = entry.key;
            final rule = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: semantic.fill1,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: semantic.border),
                ),
                child: ListTile(
                dense: true,
                onTap: () => _editRule(context, existing: rule, index: idx),
                title: Text(
                  describeReminderRule(rule),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: rule.isEnabled ? null : semantic.tertiaryText,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: rule.isEnabled,
                      onChanged: (val) {
                        HapticFeedback.selectionClick();
                        final next = List<ReminderRule>.from(rules);
                        next[idx] = ReminderRule(
                          id: rule.id,
                          type: rule.type,
                          value: rule.value,
                          unit: rule.unit,
                          matchMode: rule.matchMode,
                          repeatInWindow: rule.repeatInWindow,
                          repeatInterval: rule.repeatInterval,
                          repeatUntil: rule.repeatUntil,
                          isEnabled: val,
                          createdAt: rule.createdAt,
                          acknowledgedAt: rule.acknowledgedAt,
                        );
                        onChanged(next);
                      },
                    ),
                    IconButton(
                      tooltip: '移除规则',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(Icons.close_rounded,
                          size: 18, color: semantic.tertiaryText),
                      onPressed: () {
                        final next = List<ReminderRule>.from(rules)..removeAt(idx);
                        onChanged(next);
                      },
                    ),
                  ],
                ),
              ),
              ),
            );
          }),
      ],
    );
  }
}

class _RuleEditorSheet extends StatefulWidget {
  const _RuleEditorSheet({this.existing});

  final ReminderRule? existing;

  @override
  State<_RuleEditorSheet> createState() => _RuleEditorSheetState();
}

class _RuleEditorSheetState extends State<_RuleEditorSheet> {
  late String _type;
  late int _value;
  late String _unit;
  late String _matchMode;
  String? _repeatInWindow;
  late int _repeatInterval;
  late String _repeatUntil;

  late final TextEditingController _numCtrl;
  String? _numberError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? 'before_expiry';
    _value = e?.value ?? 7;
    _unit = e?.unit ?? 'days';
    _matchMode = e?.matchMode ?? 'exact';
    _repeatInWindow = e?.repeatInWindow;
    _repeatInterval = e?.repeatInterval ?? 24;
    _repeatUntil = e?.repeatUntil ?? 'renewed';
    _numCtrl = TextEditingController(
      text: (_type == 'after_expiry' ? _repeatInterval : _value).toString(),
    );
  }

  String? _validateNumber(String raw) {
    final trimmed = raw.trim();
    final n = int.tryParse(trimmed);
    if (_type == 'before_expiry') {
      if (n == null || n < 0 || n > 3650) {
        return '请输入 0–3650 之间的整数';
      }
    } else if (_type == 'after_expiry') {
      if (n == null || n < 1 || n > 720) {
        return '请输入 1–720 之间的整数（小时）';
      }
    }
    return null;
  }

  void _submit(bool supportsWindowRepeat) {
    if (_type == 'before_expiry' || _type == 'after_expiry') {
      final err = _validateNumber(_numCtrl.text);
      if (err != null) {
        setState(() => _numberError = err);
        return;
      }
    }
    final parsedNum = int.tryParse(_numCtrl.text.trim());
    final safeVal = _type == 'before_expiry' ? parsedNum! : 0;
    final safeInterval = _type == 'after_expiry' ? parsedNum! : null;
    Navigator.of(context).pop(
      ReminderRule(
        id: widget.existing?.id ?? _ruleId(),
        type: _type,
        value: safeVal,
        unit: _type == 'before_expiry' ? _unit : 'days',
        matchMode: _type == 'before_expiry' ? _matchMode : null,
        repeatInWindow: supportsWindowRepeat ? _repeatInWindow : null,
        repeatInterval: safeInterval,
        repeatUntil: _type == 'after_expiry' ? _repeatUntil : 'renewed',
        isEnabled: widget.existing?.isEnabled ?? true,
        createdAt: widget.existing?.createdAt ??
            DateTime.now().toUtc().toIso8601String(),
        acknowledgedAt: widget.existing?.acknowledgedAt,
      ),
    );
  }

  @override
  void dispose() {
    _numCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final supportsWindowRepeat =
        _type == 'on_expiry' || (_type == 'before_expiry' && _unit != 'hours');

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: LiquidGlassSheet(
          maxWidth: 500,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.existing == null ? '新增提醒规则' : '编辑提醒规则',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 14),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'before_expiry', label: Text('到期前')),
                    ButtonSegment(value: 'on_expiry', label: Text('当天')),
                    ButtonSegment(value: 'after_expiry', label: Text('逾期后')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) {
                    setState(() {
                      _type = s.first;
                      _numberError = null;
                      if (_type == 'after_expiry') {
                        _repeatInWindow = null;
                        _numCtrl.text = _repeatInterval.toString();
                      } else if (_type == 'before_expiry') {
                        _numCtrl.text = _value.toString();
                      } else {
                        _numCtrl.text = '0';
                      }
                    });
                  },
                ),
                if (_type == 'before_expiry') ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('rule_number_field'),
                          controller: _numCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                          ),
                          decoration: InputDecoration(
                            labelText: '提前数值（0–3650）',
                            errorText: _numberError,
                          ),
                          onChanged: (v) {
                            final err = _validateNumber(v);
                            final n = int.tryParse(v.trim());
                            setState(() {
                              _numberError = err;
                              if (err == null && n != null) _value = n;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(value: 'days', label: Text('天')),
                          ButtonSegment(value: 'hours', label: Text('小时')),
                        ],
                        selected: {_unit},
                        onSelectionChanged: (s) => setState(() {
                          _unit = s.first;
                          if (_unit == 'hours') _repeatInWindow = null;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'exact', label: Text('仅该天/时')),
                      ButtonSegment(value: 'range', label: Text('期内每天')),
                    ],
                    selected: {_matchMode},
                    onSelectionChanged: (s) =>
                        setState(() => _matchMode = s.first),
                  ),
                ],
                if (_type == 'after_expiry') ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('rule_number_field'),
                    controller: _numCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: true,
                    ),
                    decoration: InputDecoration(
                      labelText: '重复间隔（小时，1–720）',
                      errorText: _numberError,
                    ),
                    onChanged: (v) {
                      final err = _validateNumber(v);
                      final n = int.tryParse(v.trim());
                      setState(() {
                        _numberError = err;
                        if (err == null && n != null) {
                          _repeatInterval = n;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'renewed', label: Text('直到续费')),
                      ButtonSegment(value: 'acknowledged', label: Text('直到确认')),
                      ButtonSegment(value: 'never', label: Text('不停止')),
                    ],
                    selected: {_repeatUntil},
                    onSelectionChanged: (s) =>
                        setState(() => _repeatUntil = s.first),
                  ),
                ],
                if (supportsWindowRepeat) ...[
                  const SizedBox(height: 12),
                  Text(
                    '同日多时段重复策略',
                    style: TextStyle(fontSize: 12.5, color: semantic.secondaryText),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('跟随全局'),
                        selected: _repeatInWindow == null,
                        onSelected: (_) =>
                            setState(() => _repeatInWindow = null),
                      ),
                      ChoiceChip(
                        label: const Text('每天仅一次'),
                        selected: _repeatInWindow == 'once',
                        onSelected: (_) =>
                            setState(() => _repeatInWindow = 'once'),
                      ),
                      ChoiceChip(
                        label: const Text('每个允许时段'),
                        selected: _repeatInWindow == 'every_hour',
                        onSelected: (_) =>
                            setState(() => _repeatInWindow = 'every_hour'),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: () => _submit(supportsWindowRepeat),
                  child: const Text('保存规则'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
