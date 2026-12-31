import '../../core/domain/subscription_icon.dart';
import '../../core/domain/subscription_modes.dart';
import 'payment_record.dart';
import 'reminder_rule.dart';

class Subscription {
  const Subscription({
    required this.id,
    required this.name,
    this.subscriptionMode = 'cycle',
    this.customType = '',
    this.category = '',
    this.startDate,
    this.expiryDate = '',
    this.expiryDay,
    this.periodValue = 1,
    this.periodUnit = 'month',
    this.endOfMonth = false,
    this.notes = '',
    this.amount,
    this.currency = 'CNY',
    this.lastPaymentDate,
    this.paymentHistory = const [],
    this.isActive = true,
    this.autoRenew = true,
    this.useLunar = false,
    this.expiryAction,
    this.retentionDays,
    this.lifecycleState = 'normal',
    this.revision = 0,
    this.processedAt,
    this.purgeAt,
    this.reminderRules = const [],
    this.reminderRulesSummary,
    this.reminderUnit,
    this.reminderValue,
    this.iconState,
  });

  final String id;
  final String name;
  final String subscriptionMode; // 'cycle' | 'reset' | 'once' | 'lifetime' | unknown
  final String customType;
  final String category;
  final String? startDate;
  final String expiryDate; // '' when lifetime (serialized as null)
  final String? expiryDay; // stable YYYY-MM-DD for 'once'
  final int periodValue;
  final String periodUnit; // 'day' | 'month' | 'year'
  final bool endOfMonth;
  final String notes;
  final double? amount;
  final String currency;
  final String? lastPaymentDate;
  final List<PaymentRecord> paymentHistory;
  final bool isActive;
  final bool autoRenew;
  final bool useLunar;
  final String? expiryAction; // 'delete' | 'archive' | 'keep' for 'once'
  final int? retentionDays; // 7 for once+delete
  final String lifecycleState; // 'normal' | 'archived' | 'trashed' | 'purged'
  final int revision;
  final String? processedAt;
  final String? purgeAt;
  final List<ReminderRule> reminderRules;
  final String? reminderRulesSummary;
  final String? reminderUnit;
  final int? reminderValue;
  final SubscriptionIconState? iconState;

  SubscriptionMode get mode => SubscriptionMode.parse(subscriptionMode);
  bool get isUnknownMode => mode == SubscriptionMode.unknown;
  bool get isOnce => mode == SubscriptionMode.once;
  bool get isLifetime => mode == SubscriptionMode.lifetime;
  bool get isRecurring =>
      lifecycleState == 'normal' &&
      (mode == SubscriptionMode.cycle || mode == SubscriptionMode.reset);
  bool get canRenew => isRecurring;
  bool get canScheduleExpiry =>
      lifecycleState == 'normal' &&
      isActive &&
      !isLifetime &&
      !isUnknownMode &&
      parsedExpiryDate != null;
  bool get canRestore => lifecycleState == 'archived' || lifecycleState == 'trashed';

  DateTime? get parsedExpiryDate =>
      isLifetime || expiryDate.trim().isEmpty ? null : DateTime.tryParse(expiryDate)?.toUtc();

  String get expiryLabel {
    if (isLifetime) return '永久有效';
    if (isUnknownMode) return '暂不支持';
    if (expiryDay != null && expiryDay!.isNotEmpty) return expiryDay!;
    if (expiryDate.isNotEmpty) return expiryDate.split('T').first;
    return '日期待确认';
  }

  String get periodLabel {
    if (isLifetime) return '永久';
    if (isOnce) return '一次性';
    if (isUnknownMode) return '暂不支持';
    final unitText = switch (periodUnit) {
      'day' => '天',
      'year' => '年',
      _ => '个月',
    };
    if (periodValue == 1 && periodUnit == 'month') return '每月';
    if (periodValue == 3 && periodUnit == 'month') return '每季';
    if (periodValue == 6 && periodUnit == 'month') return '每半年';
    if (periodValue == 1 && periodUnit == 'year') return '每年';
    return '每 $periodValue $unitText';
  }

  factory Subscription.fromJson(Map<String, dynamic> json) {
    final rawPayments = json['paymentHistory'];
    final payments = rawPayments is List
        ? rawPayments
            .whereType<Map>()
            .map((e) => PaymentRecord.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <PaymentRecord>[];
    final rawRules = json['reminderRules'];
    final rules = rawRules is List
        ? rawRules
            .whereType<Map>()
            .map((e) => ReminderRule.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ReminderRule>[];

    final rawMode = json['subscriptionMode'] as String?;
    final modeStr = (rawMode == null || rawMode.trim().isEmpty) ? 'cycle' : rawMode.trim();
    final isNonRecurring = modeStr == 'once' || modeStr == 'lifetime';

    return Subscription(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      subscriptionMode: modeStr,
      customType: json['customType'] as String? ?? '',
      category: json['category'] as String? ?? '',
      startDate: json['startDate'] as String?,
      expiryDate: modeStr == 'lifetime' ? '' : (json['expiryDate'] as String? ?? ''),
      expiryDay: json['expiryDay'] as String?,
      periodValue: (json['periodValue'] as num?)?.toInt() ?? 1,
      periodUnit: json['periodUnit'] as String? ?? 'month',
      endOfMonth: isNonRecurring ? false : json['endOfMonth'] == true,
      notes: json['notes'] as String? ?? '',
      amount: (json['amount'] as num?)?.toDouble(),
      currency: (json['currency'] as String? ?? 'CNY').toUpperCase(),
      lastPaymentDate: json['lastPaymentDate'] as String?,
      paymentHistory: payments,
      isActive: json['isActive'] != false,
      autoRenew: isNonRecurring ? false : json['autoRenew'] != false,
      useLunar: isNonRecurring ? false : json['useLunar'] == true,
      expiryAction: json['expiryAction'] as String?,
      retentionDays: (json['retentionDays'] as num?)?.toInt(),
      lifecycleState: json['lifecycleState'] as String? ?? 'normal',
      revision: (json['revision'] as num?)?.toInt() ?? 0,
      processedAt: json['processedAt'] as String?,
      purgeAt: json['purgeAt'] as String?,
      reminderRules: modeStr == 'lifetime' ? const [] : rules,
      reminderRulesSummary: json['reminderRulesSummary'] as String?,
      reminderUnit: json['reminderUnit'] as String?,
      reminderValue: (json['reminderValue'] as num?)?.toInt(),
      iconState: SubscriptionIconState.tryParse(json['iconState']),
    );
  }

  Map<String, dynamic> toJson() {
    final nonRec = isOnce || isLifetime;
    return {
      if (id.isNotEmpty) 'id': id,
      'name': name,
      'subscriptionMode': subscriptionMode,
      'customType': customType,
      'category': category,
      'startDate': startDate,
      'expiryDate': isLifetime ? null : expiryDate,
      if (isOnce && expiryDay != null) 'expiryDay': expiryDay,
      'periodValue': nonRec ? null : periodValue,
      'periodUnit': nonRec ? null : periodUnit,
      'endOfMonth': nonRec ? false : endOfMonth,
      'notes': notes,
      'amount': amount,
      'currency': currency,
      if (lastPaymentDate != null) 'lastPaymentDate': lastPaymentDate,
      'paymentHistory': paymentHistory.map((p) => p.toJson()).toList(),
      'isActive': isActive,
      'autoRenew': nonRec ? false : autoRenew,
      'useLunar': nonRec ? false : useLunar,
      'expiryAction': isOnce ? (expiryAction ?? 'keep') : null,
      'retentionDays': isOnce && expiryAction == 'delete' ? (retentionDays ?? 7) : null,
      'reminderRules': isLifetime
          ? const <Map<String, dynamic>>[]
          : reminderRules.map((r) => r.toJson()).toList(),
      if (reminderRulesSummary != null)
        'reminderRulesSummary': reminderRulesSummary,
      if (!isLifetime && reminderUnit != null) 'reminderUnit': reminderUnit,
      if (!isLifetime && reminderValue != null) 'reminderValue': reminderValue,
    };
  }
}
