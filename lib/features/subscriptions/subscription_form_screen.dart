import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/domain/expr_parser.dart';
import '../../core/domain/lunar.dart';
import '../../core/domain/subscription_icon.dart';
import '../../core/network/api_client.dart';
import '../../core/network/request_ticket.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/reminder_rule.dart';
import '../../data/models/subscription.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'icon_sync_store.dart';
import 'subscription_draft.dart';
import 'unknown_write_tracker.dart';
import 'widgets/lunar_date_picker_sheet.dart';
import 'widgets/math_amount_field.dart';
import 'widgets/reminder_rules_editor.dart';
import 'widgets/subscription_icon_badge.dart';
import 'widgets/subscription_icon_picker_sheet.dart';

/// P04 新建/克隆 与 P06 编辑表单：
/// - 显式区分 create / clone / edit，编辑永不退回 POST；
/// - 脏表单离开前弹出「继续编辑 / 放弃修改」确认；
/// - 超时提示先刷新核对，同步失败仅提示重试读取，禁止自动重放写入。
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
  final ScrollController _scrollCtrl = ScrollController();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _typeCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _periodCtrl;
  late final TextEditingController _notesCtrl;

  late final SubscriptionFormMode _formMode;
  late final String _initialFingerprint;
  late String _currency;
  late String _mode;
  late String _periodUnit;
  late bool _useLunar;
  late bool _endOfMonth;
  late bool _autoRenew;
  late bool _isActive;
  DateTime? _startDate;
  late DateTime _expiryDate;
  late List<ReminderRule> _rules;

  bool _advancedExpanded = false;
  bool _saving = false;
  bool _savedPendingSync = false;
  bool _allowPop = false;
  String? _error;
  SubscriptionIconPreference? _pendingIconPref;

  bool get _isEditing => _formMode == SubscriptionFormMode.edit;

  @override
  void initState() {
    super.initState();
    final bootstrap = ref.read(bootstrapControllerProvider).data;
    final tz = bootstrap?.timezone ?? 'Asia/Shanghai';
    final initial = SubscriptionDraft.initial(
      editingSubscription: widget.editingSubscription,
      cloneFrom: widget.cloneFrom,
      timezone: tz,
      defaultRules: defaultPresetReminderRules(),
    );

    _formMode = initial.mode;
    _nameCtrl = TextEditingController(text: initial.name);
    _typeCtrl = TextEditingController(text: initial.customType);
    _categoryCtrl = TextEditingController(text: initial.category);
    _amountCtrl = TextEditingController(text: initial.amountText);
    _periodCtrl = TextEditingController(text: initial.periodValueText);
    _notesCtrl = TextEditingController(text: initial.notes);

    _currency = initial.currency;
    _mode = initial.subscriptionMode;
    _periodUnit = initial.periodUnit;
    _useLunar = initial.useLunar;
    _endOfMonth = initial.endOfMonth;
    _autoRenew = initial.autoRenew;
    _isActive = initial.isActive;
    _startDate = initial.startDate;
    _expiryDate = initial.expiryDate;
    _rules = initial.rules;
    _initialFingerprint = initial.fingerprint();
    _advancedExpanded = _isEditing ||
        _formMode == SubscriptionFormMode.clone ||
        _typeCtrl.text.isNotEmpty ||
        _categoryCtrl.text.isNotEmpty ||
        _notesCtrl.text.isNotEmpty ||
        _startDate != null ||
        _useLunar ||
        _endOfMonth;
  }

  SubscriptionDraft _currentDraft() => SubscriptionDraft(
        mode: _formMode,
        editingId: widget.editingSubscription?.id,
        name: _nameCtrl.text,
        customType: _typeCtrl.text,
        category: _categoryCtrl.text,
        amountText: _amountCtrl.text,
        currency: _currency,
        subscriptionMode: _mode,
        periodValueText: _periodCtrl.text,
        periodUnit: _periodUnit,
        useLunar: _useLunar,
        endOfMonth: _useLunar ? false : _endOfMonth,
        autoRenew: _autoRenew,
        isActive: _isActive,
        startDate: _startDate,
        expiryDate: _expiryDate,
        notes: _notesCtrl.text,
        rules: _rules,
      );

  bool get _isDirty =>
      !_savedPendingSync && _currentDraft().fingerprint() != _initialFingerprint;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _nameCtrl.dispose();
    _typeCtrl.dispose();
    _categoryCtrl.dispose();
    _amountCtrl.dispose();
    _periodCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<bool> _confirmDiscard() async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('还有未保存的更改'),
        content: const Text('离开当前页面将丢失已编辑的内容。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.semantic.danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('放弃修改'),
          ),
        ],
      ),
    );
    return res == true;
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
    if (idx >= 0) {
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('模版名称已存在'),
          content: Text('是否覆盖云端模版「$name」？'),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('覆盖模版'),
            ),
          ],
        ),
      );
      if (overwrite != true || !mounted) return;
    }

    final tpl = ReminderRuleTemplate(
      id: idx >= 0
          ? existing[idx].id
          : 'tpl-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      rules: cloneReminderRulesFresh(rules),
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

  Future<void> _retrySyncOnly() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted) return;
      _allowPop = true;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/subscriptions');
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '已保存，数据同步失败，请稍后重试读取';
        });
      }
    }
  }

  String _trackerKeyFor(SubscriptionDraft draft) => _isEditing
      ? 'edit:${widget.editingSubscription!.id}'
      : 'create:${draft.name.trim()}|${formatDateInTimezone(draft.expiryDate, 'UTC')}|${draft.currency}';

  Future<void> _reconcileUnknown() async {
    final stamp = ref.read(activeSessionStampProvider);
    if (stamp == null || _saving) return;
    final key = _trackerKeyFor(_currentDraft());
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      final bootstrap = ref.read(bootstrapControllerProvider).data;
      final res = ref.read(unknownWriteTrackerProvider).reconcileAfterRefresh(
            stamp,
            key,
            bootstrap?.subscriptions ?? const [],
            timezone: bootstrap?.timezone ?? 'Asia/Shanghai',
          );
      if (!mounted) return;
      if (res.status == UnknownWriteStatus.verifiedApplied) {
        await ref.read(dashboardControllerProvider.notifier).refresh();
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(res.message)),
        );
        _allowPop = true;
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/subscriptions');
        }
        return;
      }
      setState(() {
        _saving = false;
        _error = res.message;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '核对失败，请检查网络后重试';
        });
      }
    }
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (_savedPendingSync) {
      await _retrySyncOnly();
      return;
    }

    final draft = _currentDraft();
    final errors = draft.validate();
    if (errors.isNotEmpty) {
      setState(() => _error = errors.values.first);
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
      return;
    }

    final repo = ref.read(subscriptionRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;

    final tracker = ref.read(unknownWriteTrackerProvider);
    final trackerKey = _trackerKeyFor(draft);
    if (stamp != null) {
      final pending = tracker.getRecord(stamp, trackerKey);
      if (pending != null && !pending.manualRetryAllowed) {
        setState(() => _error = '提交状态未知，请先点击「再次核对」或显式确认重试');
        return;
      }
      if (!tracker.beginInFlight(stamp, trackerKey)) {
        return;
      }
    }

    final rawAmt = _amountCtrl.text.trim();
    if (rawAmt.isNotEmpty) {
      final evaluated = ExprParser.evaluate(rawAmt);
      if (evaluated.ok && evaluated.formatted != null) {
        _amountCtrl.text = evaluated.formatted!;
      }
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final preSubmitSubs =
        ref.read(bootstrapControllerProvider).data?.subscriptions ?? const [];
    final payload = _currentDraft().toPayload();
    Subscription? createdSub;
    try {
      if (_isEditing) {
        await repo.update(widget.editingSubscription!.id, payload);
      } else {
        createdSub = await repo.create(payload);
      }
    } on ApiException catch (e) {
      final isUnknown =
          e.isNetworkError || (e.statusCode != null && e.statusCode! >= 500);
      if (stamp != null) {
        tracker.endInFlight(stamp, trackerKey);
        if (isUnknown) {
          tracker.recordUnknown(
            stamp,
            trackerKey,
            UnknownWriteRecord(
              kind:
                  _isEditing ? UnknownWriteKind.edit : UnknownWriteKind.create,
              subscriptionId: widget.editingSubscription?.id,
              draftFingerprint: draft.fingerprint(),
              baselineSubIds: preSubmitSubs.map((s) => s.id).toSet(),
              expectedName: payload['name'] as String?,
              expectedExpiryDate: payload['expiryDate'] as String?,
              expectedAmount: (payload['amount'] as num?)?.toDouble(),
              expectedCurrency: payload['currency'] as String?,
              expectedNotes: payload['notes'] as String?,
              expectedIsActive: payload['isActive'] as bool?,
              expectedRuleCount: _rules.length,
              recordedAt: DateTime.now().toUtc(),
              message: _isEditing
                  ? '提交状态未知，请先核对，避免覆盖或重复修改'
                  : '提交状态未知，请先核对，避免重复创建',
            ),
          );
        }
      }
      if (mounted) {
        setState(() {
          _saving = false;
          _error = isUnknown
              ? (_isEditing
                  ? '提交状态未知，请先核对，避免覆盖或重复修改'
                  : '提交状态未知，请先核对，避免重复创建')
              : e.message;
        });
      }
      return;
    } catch (e) {
      if (stamp != null) tracker.endInFlight(stamp, trackerKey);
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
      return;
    }

    if (stamp != null) {
      tracker.endInFlight(stamp, trackerKey);
      tracker.clear(stamp, trackerKey);
      final tickets = ref.read(requestTicketAllocatorProvider);
      tickets.invalidateResource(stamp, 'bootstrap');
      tickets.invalidateResource(stamp, 'dashboard');
    }

    if (!mounted) return;
    HapticFeedback.mediumImpact();
    if (stamp != null && ref.read(activeSessionStampProvider) != stamp) {
      _allowPop = true;
      if (context.canPop()) context.pop();
      return;
    }

    String? iconSyncNotice;
    if (createdSub != null &&
        _pendingIconPref != null &&
        !_pendingIconPref!.isAutoDefault) {
      final serverId = ref.read(authControllerProvider).activeProfile?.id;
      final store = ref.read(iconSyncStoreProvider);
      final supportsRemote =
          ref.read(bootstrapControllerProvider).data?.supportsSubscriptionIcons ??
              false;
      final mutationId = IconSyncStore.newMutationId();
      if (serverId != null && serverId.isNotEmpty) {
        if (!supportsRemote) {
          await store.saveLocalOnly(serverId, createdSub.id, _pendingIconPref!);
        } else {
          try {
            final savedIcon = await repo.putIcon(
              createdSub.id,
              expectedRevision: 0,
              mutationId: mutationId,
              icon: _pendingIconPref!,
            );
            await store.saveConfirmed(serverId, createdSub.id, savedIcon);
          } catch (_) {
            await store.queuePending(
              serverId,
              subId: createdSub.id,
              expectedRevision: 0,
              icon: _pendingIconPref!,
              mutationId: mutationId,
            );
            iconSyncNotice = '订阅已保存，图标待同步';
          }
        }
        ref.read(iconRevisionTickProvider.notifier).bump();
      }
    }

    try {
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            iconSyncNotice ?? (_isEditing ? '已保存修改' : '已创建订阅'),
          ),
        ),
      );
      _allowPop = true;
      if (context.canPop()) {
        context.pop();
      } else {
        context.go('/subscriptions');
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _savedPendingSync = true;
          _error = '已保存，数据同步失败，点击下方仅重试读取';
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

    final basicGroup = SectionGroup(
      title: '基本信息与金额',
      padding: const EdgeInsets.all(16),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Builder(
                  builder: (ctx) {
                    ref.watch(iconRevisionTickProvider);
                    final sid = ref.watch(
                      authControllerProvider.select((s) => s.activeProfile?.id),
                    );
                    final previewSub = widget.editingSubscription ??
                        Subscription(
                          id: '',
                          name: _nameCtrl.text,
                          customType: _typeCtrl.text,
                          category: _categoryCtrl.text,
                          expiryDate: formatDateInTimezone(_expiryDate, 'UTC'),
                        );
                    final effectivePref = _isEditing
                        ? ref
                            .read(iconSyncStoreProvider)
                            .effectiveStateFor(sid, previewSub)
                            .icon
                        : (_pendingIconPref ??
                            const SubscriptionIconPreference.auto());
                    final resolved = resolveSubscriptionIcon(
                      fields: [_nameCtrl.text, _typeCtrl.text, _categoryCtrl.text],
                      choice: effectivePref,
                    );
                    return Semantics(
                      label: '更换图标',
                      button: true,
                      child: InkWell(
                        key: const Key('sub_form_icon_button'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          final picked = await showSubscriptionIconPickerSheet(
                            context,
                            ref,
                            subscription: previewSub,
                            initialPreference: effectivePref,
                            persistImmediately: _isEditing,
                          );
                          if (picked != null && mounted && !_isEditing) {
                            setState(() => _pendingIconPref = picked);
                          }
                        },
                        child: SubscriptionIconBadge(
                          resolved: resolved,
                          size: 48,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const Key('sub_form_name_field'),
                    controller: _nameCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: '订阅名称 *',
                      hintText: '例如：iCloud+ / Netflix',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (MediaQuery.textScalerOf(context).scale(14) >= 18) ...[
              MathAmountField(
                controller: _amountCtrl,
                currency: _currency,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _currency,
                decoration: const InputDecoration(labelText: '币种'),
                items: currencySymbols.keys
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _currency = v);
                },
              ),
            ] else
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
                      isExpanded: true,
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
          ],
        ),
      ],
    );

    final cycleGroup = SectionGroup(
      title: '周期与日期',
      padding: const EdgeInsets.all(16),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'cycle', label: Text('循环订阅')),
                ButtonSegment(value: 'reset', label: Text('到期重置')),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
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
                    decoration: const InputDecoration(labelText: '周期数值（1–1000）'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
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
          ],
        ),
      ],
    );

    final reminderGroup = SectionGroup(
      title: '提醒规则（${_rules.length}）',
      padding: const EdgeInsets.all(14),
      children: [
        ReminderRulesEditor(
          rules: _rules,
          templates: templates,
          onChanged: (next) => setState(() => _rules = next),
          onSaveTemplate: _saveTemplate,
          onDeleteTemplate: _deleteTemplate,
        ),
      ],
    );

    final advancedGroup = SectionGroup(
      title: '高级选项',
      trailing: TextButton.icon(
        onPressed: () => setState(() => _advancedExpanded = !_advancedExpanded),
        icon: Icon(
          _advancedExpanded
              ? Icons.expand_less_rounded
              : Icons.expand_more_rounded,
          size: 18,
        ),
        label: Text(_advancedExpanded ? '收起' : '展开'),
      ),
      padding: _advancedExpanded
          ? const EdgeInsets.all(16)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      children: [
        if (!_advancedExpanded)
          Text(
            '分类、类型、起始日期、农历、月末对齐、自动续订与备注',
            style: TextStyle(fontSize: 13, color: semantic.tertiaryText),
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                      onSelected: (_) => setState(() => _categoryCtrl.text = cat),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 12),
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
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('使用农历周期'),
                subtitle: _useLunar
                    ? const Text('已启用农历，自动关闭「每月最后一天」')
                    : null,
                value: _useLunar,
                onChanged: (v) => setState(() {
                  _useLunar = v;
                  if (v) _endOfMonth = false;
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('每月最后一天'),
                subtitle: Text(
                  _useLunar ? '农历模式下不可用' : '适合月末固定账单',
                ),
                value: _useLunar ? false : _endOfMonth,
                onChanged: _useLunar
                    ? null
                    : (v) => setState(() => _endOfMonth = v),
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
              const SizedBox(height: 8),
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
      ],
    );

    return PopScope(
      canPop: _allowPop || !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard && context.mounted) {
          setState(() => _allowPop = true);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 720;
            final hPad = math.max(16.0, (constraints.maxWidth - 820.0) / 2.0);
            final bottomPad = MediaQuery.paddingOf(context).bottom + 24.0;
            final title = _isEditing
                ? '编辑订阅'
                : (_formMode == SubscriptionFormMode.clone ? '克隆订阅' : '新建订阅');

            return CustomScrollView(
              controller: _scrollCtrl,
              slivers: [
                MiuixCollapsingHeaderSliver(
                  title: title,
                  horizontalPadding: hPad,
                  forceCompact: context.isCompactLandscape,
                  actionsReservedWidth: 112,
                  leading: GlassIconButton(
                    tooltip: '返回',
                    icon: Icons.arrow_back_rounded,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  actions: [
                    GlassCapsuleButton(
                      key: const Key('sub_form_save_button'),
                      label: _savedPendingSync ? '重试同步' : '保存',
                      size: GlassCapsuleSize.toolbar,
                      tone: GlassActionTone.accent,
                      loading: _saving,
                      onPressed: _saving ? null : _submit,
                    ),
                  ],
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 4, hPad, bottomPad),
                  sliver: SliverList.list(
                    children: [
                      Builder(
                        builder: (ctx) {
                          final stamp = ref.watch(activeSessionStampProvider);
                          final key = _trackerKeyFor(_currentDraft());
                          final unknownRecord = stamp != null
                              ? ref
                                  .read(unknownWriteTrackerProvider)
                                  .getRecord(stamp, key)
                              : null;
                          if (unknownRecord != null) {
                            return Container(
                              margin: const EdgeInsets.only(bottom: 14),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: semantic.amberSoft,
                                borderRadius: BorderRadius.circular(14),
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
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton(
                                          key: const Key(
                                            'sub_form_reconcile_button',
                                          ),
                                          onPressed: _saving
                                              ? null
                                              : _reconcileUnknown,
                                          child: const Text('再次核对'),
                                        ),
                                      ),
                                      if (!unknownRecord.manualRetryAllowed) ...[
                                        const SizedBox(width: 8),
                                        TextButton(
                                          key: const Key(
                                            'sub_form_allow_retry_button',
                                          ),
                                          onPressed: _saving || stamp == null
                                              ? null
                                              : () {
                                                  ref
                                                      .read(
                                                        unknownWriteTrackerProvider,
                                                      )
                                                      .allowManualRetryOnce(
                                                        stamp,
                                                        key,
                                                      );
                                                  setState(() {});
                                                },
                                          child: const Text('确认重试'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }
                          if (_error != null) {
                            return PageStatusBanner(
                              icon: Icons.error_outline_rounded,
                              message: _error!,
                              color: _savedPendingSync
                                  ? semantic.amber
                                  : semantic.danger,
                              backgroundColor: _savedPendingSync
                                  ? semantic.amberSoft
                                  : semantic.dangerSoft,
                              margin: const EdgeInsets.only(bottom: 14),
                            );
                          }
                          return const SizedBox.shrink();
                        },
                      ),
                      if (isWide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                children: [
                                  basicGroup,
                                  const SizedBox(height: 16),
                                  advancedGroup,
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                children: [
                                  cycleGroup,
                                  const SizedBox(height: 16),
                                  reminderGroup,
                                ],
                              ),
                            ),
                          ],
                        )
                      else ...[
                        basicGroup,
                        const SizedBox(height: 16),
                        cycleGroup,
                        const SizedBox(height: 16),
                        reminderGroup,
                        const SizedBox(height: 16),
                        advancedGroup,
                      ],
                      const SizedBox(height: 22),
                      GlassCapsuleButton(
                        label: _savedPendingSync
                            ? '仅重试同步'
                            : (_isEditing ? '保存修改' : '创建订阅'),
                        tone: GlassActionTone.accent,
                        size: GlassCapsuleSize.primary,
                        expand: true,
                        loading: _saving,
                        onPressed: _saving ? null : _submit,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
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
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: semantic.fill1,
          borderRadius: BorderRadius.circular(14),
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
