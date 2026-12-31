import '../../core/domain/subscription_icon.dart';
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
    required this.expiryDate,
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
    this.reminderRules = const [],
    this.reminderRulesSummary,
    this.reminderUnit,
    this.reminderValue,
    this.iconState,
  });

  final String id;
  final String name;
  final String subscriptionMode; // 'cycle' | 'reset'
  final String customType;
  final String category;
  final String? startDate;
  final String expiryDate;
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
  final List<ReminderRule> reminderRules;
  final String? reminderRulesSummary;
  final String? reminderUnit;
  final int? reminderValue;
  final SubscriptionIconState? iconState;

  DateTime? get parsedExpiryDate => DateTime.tryParse(expiryDate)?.toUtc();

  String get periodLabel {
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

    return Subscription(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      subscriptionMode: json['subscriptionMode'] as String? ?? 'cycle',
      customType: json['customType'] as String? ?? '',
      category: json['category'] as String? ?? '',
      startDate: json['startDate'] as String?,
      expiryDate: json['expiryDate'] as String? ?? '',
      periodValue: (json['periodValue'] as num?)?.toInt() ?? 1,
      periodUnit: json['periodUnit'] as String? ?? 'month',
      endOfMonth: json['endOfMonth'] == true,
      notes: json['notes'] as String? ?? '',
      amount: (json['amount'] as num?)?.toDouble(),
      currency: (json['currency'] as String? ?? 'CNY').toUpperCase(),
      lastPaymentDate: json['lastPaymentDate'] as String?,
      paymentHistory: payments,
      isActive: json['isActive'] != false,
      autoRenew: json['autoRenew'] != false,
      useLunar: json['useLunar'] == true,
      reminderRules: rules,
      reminderRulesSummary: json['reminderRulesSummary'] as String?,
      reminderUnit: json['reminderUnit'] as String?,
      reminderValue: (json['reminderValue'] as num?)?.toInt(),
      iconState: SubscriptionIconState.tryParse(json['iconState']),
    );
  }

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'name': name,
        'subscriptionMode': subscriptionMode,
        'customType': customType,
        'category': category,
        if (startDate != null) 'startDate': startDate,
        'expiryDate': expiryDate,
        'periodValue': periodValue,
        'periodUnit': periodUnit,
        'endOfMonth': endOfMonth,
        'notes': notes,
        'amount': amount,
        'currency': currency,
        if (lastPaymentDate != null) 'lastPaymentDate': lastPaymentDate,
        'paymentHistory': paymentHistory.map((p) => p.toJson()).toList(),
        'isActive': isActive,
        'autoRenew': autoRenew,
        'useLunar': useLunar,
        'reminderRules': reminderRules.map((r) => r.toJson()).toList(),
        if (reminderRulesSummary != null)
          'reminderRulesSummary': reminderRulesSummary,
        if (reminderUnit != null) 'reminderUnit': reminderUnit,
        if (reminderValue != null) 'reminderValue': reminderValue,
      };
}
