import 'dart:math';

import '../../core/domain/currency_format.dart';
import '../../core/domain/date_utils.dart';
import '../../core/domain/expr_parser.dart';
import '../../data/models/reminder_rule.dart';
import '../../data/models/subscription.dart';

enum SubscriptionFormMode { create, clone, edit }

String generateFreshRuleId() {
  final rng = Random.secure();
  final hex = List.generate(12, (_) => rng.nextInt(16).toRadixString(16)).join();
  return 'rule-$hex';
}

/// 将规则深拷贝为新身份（清除 `acknowledgedAt`，严格保留来源 `isEnabled` 开关状态）。
List<ReminderRule> cloneReminderRulesFresh(List<ReminderRule> source) {
  final nowIso = DateTime.now().toUtc().toIso8601String();
  return source
      .map(
        (r) => ReminderRule(
          id: generateFreshRuleId(),
          type: r.type,
          value: r.value,
          unit: r.unit,
          matchMode: r.matchMode,
          repeatInWindow: r.repeatInWindow,
          repeatInterval: r.repeatInterval,
          repeatUntil: r.repeatUntil,
          isEnabled: r.isEnabled,
          createdAt: nowIso,
          acknowledgedAt: null,
        ),
      )
      .toList();
}

/// 表单草稿模型：显式区分 create / clone / edit，确保克隆不携带 ID、支付历史与确认状态，
/// 并且农历模式下强制 `endOfMonth = false`。
class SubscriptionDraft {
  const SubscriptionDraft({
    required this.mode,
    this.editingId,
    required this.name,
    required this.customType,
    required this.category,
    required this.amountText,
    required this.currency,
    required this.subscriptionMode,
    this.expiryAction,
    this.retentionDays,
    this.deleteConfirmed = false,
    this.expectedRevision,
    required this.periodValueText,
    required this.periodUnit,
    required this.useLunar,
    required this.endOfMonth,
    required this.autoRenew,
    required this.isActive,
    this.startDate,
    this.expiryDate,
    required this.notes,
    required this.rules,
  });

  final SubscriptionFormMode mode;
  final String? editingId;
  final String name;
  final String customType;
  final String category;
  final String amountText;
  final String currency;
  final String subscriptionMode;
  final String? expiryAction;
  final int? retentionDays;
  final bool deleteConfirmed;
  final int? expectedRevision;
  final String periodValueText;
  final String periodUnit;
  final bool useLunar;
  final bool endOfMonth;
  final bool autoRenew;
  final bool isActive;
  final DateTime? startDate;
  final DateTime? expiryDate;
  final String notes;
  final List<ReminderRule> rules;

  bool get isOnce => subscriptionMode == 'once';
  bool get isLifetime => subscriptionMode == 'lifetime';
  bool get isRecurring => !isOnce && !isLifetime;

  factory SubscriptionDraft.initial({
    Subscription? editingSubscription,
    Subscription? cloneFrom,
    required String timezone,
    required List<ReminderRule> defaultRules,
    DateTime? nowUtc,
  }) {
    final nowLocal = dateInTimezone((nowUtc ?? DateTime.now()).toUtc(), timezone);
    final today = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);

    final isEdit = editingSubscription != null;
    final isClone = !isEdit && cloneFrom != null;
    final src = editingSubscription ?? cloneFrom;

    var currency = (src?.currency ?? 'CNY').toUpperCase();
    if (!currencySymbols.containsKey(currency)) currency = 'CNY';

    final subMode = src?.subscriptionMode ?? 'cycle';
    final isLifetime = subMode == 'lifetime';
    final isOnce = subMode == 'once';

    DateTime? startDate;
    final startParsed = src?.startDate != null
        ? DateTime.tryParse(src!.startDate!)?.toUtc()
        : null;
    if (startParsed != null) {
      final sl = dateInTimezone(startParsed, timezone);
      startDate = DateTime.utc(sl.year, sl.month, sl.day);
    }

    final expParsed = src?.parsedExpiryDate;
    final DateTime? expiryDate = isLifetime
        ? null
        : (expParsed != null
            ? (() {
                final el = dateInTimezone(expParsed, timezone);
                return DateTime.utc(el.year, el.month, el.day);
              })()
            : today.add(const Duration(days: 30)));

    final useLunar = (isOnce || isLifetime) ? false : (src?.useLunar ?? false);
    final endOfMonth = (useLunar || isOnce || isLifetime) ? false : (src?.endOfMonth ?? false);

    // 克隆严格保留来源规则的启用/禁用状态（包括全部禁用的静音来源），但生成全新 ID 且清除确认时间。
    final List<ReminderRule> rules;
    if (isLifetime) {
      rules = const [];
    } else if (isClone) {
      rules = src!.reminderRules.isNotEmpty
          ? cloneReminderRulesFresh(src.reminderRules)
          : const [];
    } else if (isEdit) {
      rules = List<ReminderRule>.from(src!.reminderRules);
    } else {
      rules = defaultRules;
    }

    return SubscriptionDraft(
      mode: isEdit
          ? SubscriptionFormMode.edit
          : (isClone ? SubscriptionFormMode.clone : SubscriptionFormMode.create),
      editingId: isEdit ? editingSubscription.id : null,
      name: src == null ? '' : (isClone ? '${src.name} 副本' : src.name),
      customType: src?.customType ?? '',
      category: src?.category ?? '',
      amountText: src?.amount != null ? src!.amount!.toStringAsFixed(2) : '',
      currency: currency,
      subscriptionMode: subMode,
      expiryAction: isOnce ? (src?.expiryAction ?? (isEdit ? 'keep' : 'delete')) : null,
      retentionDays: isOnce && (src?.expiryAction == 'delete' || (!isEdit && src?.expiryAction == null)) ? 7 : null,
      expectedRevision: isEdit ? editingSubscription.revision : null,
      periodValueText: (src?.periodValue ?? 1).toString(),
      periodUnit: src?.periodUnit ?? 'month',
      useLunar: useLunar,
      endOfMonth: endOfMonth,
      autoRenew: (isOnce || isLifetime) ? false : (src?.autoRenew ?? true),
      isActive: src?.isActive ?? true,
      startDate: startDate,
      expiryDate: expiryDate,
      notes: src?.notes ?? '',
      rules: rules,
    );
  }

  /// 返回按字段键组织的校验错误；为空 Map 表示通过。
  Map<String, String> validate() {
    final errors = <String, String>{};
    if (name.trim().isEmpty) {
      errors['name'] = '请填写订阅名称';
    }
    final rawAmt = amountText.trim();
    if (rawAmt.isNotEmpty) {
      final evaluated = ExprParser.evaluate(rawAmt);
      if (!evaluated.ok || evaluated.value == null || !evaluated.value!.isFinite) {
        errors['amount'] = '金额算式无效：${evaluated.error ?? '请检查输入'}';
      } else if (evaluated.value! < 0) {
        errors['amount'] = '金额不能为负数';
      }
    }
    if (isRecurring) {
      final period = int.tryParse(periodValueText.trim());
      if (period == null || period < 1 || period > 1000) {
        errors['period'] = '周期数值必须为 1–1000 的整数';
      }
    }
    if (!isLifetime && expiryDate == null) {
      errors['expiryDate'] = '请选择到期日期';
    }
    return errors;
  }

  /// 构建服务端请求体；新建/克隆不包含 `id` 与 `paymentHistory`。
  Map<String, dynamic> toPayload() {
    double? amount;
    final rawAmt = amountText.trim();
    if (rawAmt.isNotEmpty) {
      final evaluated = ExprParser.evaluate(rawAmt);
      if (evaluated.ok && evaluated.value != null && evaluated.value!.isFinite) {
        amount = evaluated.value;
      }
    }
    final periodValue = int.tryParse(periodValueText.trim()) ?? 1;
    final resolvedAction = isOnce ? (expiryAction ?? 'keep') : null;

    return <String, dynamic>{
      'name': name.trim(),
      'subscriptionMode': subscriptionMode,
      'customType': customType.trim(),
      'category': category.trim(),
      if (startDate != null)
        'startDate': formatDateInTimezone(startDate!, 'UTC'),
      'expiryDate': isLifetime || expiryDate == null
          ? null
          : formatDateInTimezone(expiryDate!, 'UTC'),
      'periodValue': isRecurring ? periodValue : null,
      'periodUnit': isRecurring ? periodUnit : null,
      'endOfMonth': isRecurring && !useLunar ? endOfMonth : false,
      'notes': notes.trim(),
      'amount': amount,
      'currency': currency,
      'isActive': isActive,
      'autoRenew': isRecurring ? autoRenew : false,
      'useLunar': isRecurring ? useLunar : false,
      'expiryAction': resolvedAction,
      'retentionDays': (isOnce && resolvedAction == 'delete') ? 7 : null,
      if (isOnce && deleteConfirmed) 'deleteConfirmed': true,
      if (expectedRevision != null) 'expectedRevision': expectedRevision,
      'reminderRules': isLifetime
          ? const <Map<String, dynamic>>[]
          : rules.map((r) => r.toJson()).toList(),
    };
  }

  String fingerprint() {
    final ruleSig = isLifetime
        ? ''
        : rules
            .map(
              (r) =>
                  '${r.type}|${r.value}|${r.unit}|${r.matchMode}|${r.repeatInWindow}|${r.repeatInterval}|${r.repeatUntil}|${r.isEnabled}',
            )
            .join(';');
    return [
      name.trim(),
      customType.trim(),
      category.trim(),
      amountText.trim(),
      currency,
      subscriptionMode,
      expiryAction ?? '',
      isRecurring ? periodValueText.trim() : '',
      isRecurring ? periodUnit : '',
      isRecurring ? useLunar : false,
      (isRecurring && !useLunar) ? endOfMonth : false,
      isRecurring ? autoRenew : false,
      isActive,
      startDate?.toIso8601String() ?? '',
      (isLifetime || expiryDate == null)
          ? ''
          : formatDateInTimezone(expiryDate!, 'UTC'),
      notes.trim(),
      ruleSig,
    ].join('||');
  }
}
