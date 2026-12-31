import '../../core/domain/dashboard_dates.dart';

class MonthlyExpense {
  const MonthlyExpense({
    this.amount = 0,
    this.trend = 0,
    this.trendDirection = 'flat',
  });

  final double amount;
  final double trend;
  final String trendDirection;

  factory MonthlyExpense.fromJson(Map<String, dynamic> json) {
    return MonthlyExpense(
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      trend: (json['trend'] as num?)?.toDouble() ?? 0,
      trendDirection: json['trendDirection'] as String? ?? 'flat',
    );
  }

  Map<String, dynamic> toJson() => {
        'amount': amount,
        'trend': trend,
        'trendDirection': trendDirection,
      };
}

class YearlyExpense {
  const YearlyExpense({this.amount = 0, this.monthlyAverage = 0});

  final double amount;
  final double monthlyAverage;

  factory YearlyExpense.fromJson(Map<String, dynamic> json) {
    return YearlyExpense(
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      monthlyAverage: (json['monthlyAverage'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'amount': amount,
        'monthlyAverage': monthlyAverage,
      };
}

class RecurringExpense {
  const RecurringExpense({
    this.monthly = 0,
    this.yearly = 0,
    this.pricedCount = 0,
  });

  final double monthly;
  final double yearly;
  final int pricedCount;

  factory RecurringExpense.fromJson(Map<String, dynamic> json) {
    return RecurringExpense(
      monthly: (json['monthly'] as num?)?.toDouble() ?? 0,
      yearly: (json['yearly'] as num?)?.toDouble() ?? 0,
      pricedCount: (json['pricedCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'monthly': monthly,
        'yearly': yearly,
        'pricedCount': pricedCount,
      };
}

class ExchangeRatesMeta {
  const ExchangeRatesMeta({
    this.source = '',
    this.provider,
    this.date,
    this.updatedAt,
  });

  final String source;
  final String? provider;
  final String? date;
  final int? updatedAt;

  factory ExchangeRatesMeta.fromJson(Map<String, dynamic> json) {
    return ExchangeRatesMeta(
      source: json['source'] as String? ?? '',
      provider: json['provider'] as String?,
      date: json['date'] as String?,
      updatedAt: (json['updatedAt'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'source': source,
        if (provider != null) 'provider': provider,
        if (date != null) 'date': date,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };
}

class ActiveSubscriptionsSummary {
  const ActiveSubscriptionsSummary({
    this.active = 0,
    this.total = 0,
    this.expiringSoon = 0,
  });

  final int active;
  final int total;
  final int expiringSoon;

  factory ActiveSubscriptionsSummary.fromJson(Map<String, dynamic> json) {
    return ActiveSubscriptionsSummary(
      active: (json['active'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      expiringSoon: (json['expiringSoon'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'active': active,
        'total': total,
        'expiringSoon': expiringSoon,
      };
}

class ExpenseSlice {
  const ExpenseSlice({
    required this.label,
    this.amount = 0,
    this.percentage = 0,
  });

  final String label;
  final double amount;
  final int percentage;

  factory ExpenseSlice.fromJson(Map<String, dynamic> json, String labelKey) {
    return ExpenseSlice(
      label: json[labelKey] as String? ?? '未分类',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      percentage: (json['percentage'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson(String labelKey) => {
        labelKey: label,
        'amount': amount,
        'percentage': percentage,
      };
}

class DashboardStats {
  const DashboardStats({
    required this.monthlyExpense,
    required this.yearlyExpense,
    required this.recurringExpense,
    required this.exchangeRatesMeta,
    required this.activeSubscriptions,
    required this.recentPayments,
    required this.upcomingRenewals,
    required this.expenseByType,
    required this.expenseByCategory,
    this.schedulerStatus,
    this.schedulerStatusHistory = const [],
    this.timezone = 'Asia/Shanghai',
    this.asOf,
  });

  final MonthlyExpense monthlyExpense;
  final YearlyExpense yearlyExpense;
  final RecurringExpense recurringExpense;
  final ExchangeRatesMeta exchangeRatesMeta;
  final ActiveSubscriptionsSummary activeSubscriptions;
  final List<Map<String, dynamic>> recentPayments;
  final List<Map<String, dynamic>> upcomingRenewals;
  final List<ExpenseSlice> expenseByType;
  final List<ExpenseSlice> expenseByCategory;
  final Map<String, dynamic>? schedulerStatus;
  final List<Map<String, dynamic>> schedulerStatusHistory;
  final String timezone;
  final String? asOf;

  List<DashboardUpcomingEntry> get upcomingEntries =>
      upcomingRenewals.map(DashboardUpcomingEntry.fromJson).toList();

  List<DashboardPaymentEntry> get paymentEntries =>
      recentPayments.map(DashboardPaymentEntry.fromJson).toList();

  DateTime? get parsedAsOf =>
      asOf != null ? DateTime.tryParse(asOf!)?.toUtc() : null;

  factory DashboardStats.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> toMapList(dynamic v) => v is List
        ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];

    Map<String, dynamic> toMap(dynamic v) =>
        v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

    final byTypeRaw = json['expenseByType'];
    final byCatRaw = json['expenseByCategory'];
    final tzRaw = (json['timezone'] as String?)?.trim();
    final asOfRaw = (json['asOf'] as String?)?.trim();

    return DashboardStats(
      monthlyExpense: MonthlyExpense.fromJson(toMap(json['monthlyExpense'])),
      yearlyExpense: YearlyExpense.fromJson(toMap(json['yearlyExpense'])),
      recurringExpense:
          RecurringExpense.fromJson(toMap(json['recurringExpense'])),
      exchangeRatesMeta:
          ExchangeRatesMeta.fromJson(toMap(json['exchangeRatesMeta'])),
      activeSubscriptions: ActiveSubscriptionsSummary.fromJson(
          toMap(json['activeSubscriptions'])),
      recentPayments: toMapList(json['recentPayments']),
      upcomingRenewals: toMapList(json['upcomingRenewals']),
      expenseByType: byTypeRaw is List
          ? byTypeRaw
              .whereType<Map>()
              .map((e) =>
                  ExpenseSlice.fromJson(Map<String, dynamic>.from(e), 'type'))
              .toList()
          : const [],
      expenseByCategory: byCatRaw is List
          ? byCatRaw
              .whereType<Map>()
              .map((e) => ExpenseSlice.fromJson(
                  Map<String, dynamic>.from(e), 'category'))
              .toList()
          : const [],
      schedulerStatus: json['schedulerStatus'] is Map
          ? Map<String, dynamic>.from(json['schedulerStatus'] as Map)
          : null,
      schedulerStatusHistory: toMapList(json['schedulerStatusHistory']),
      timezone: (tzRaw != null && tzRaw.isNotEmpty) ? tzRaw : 'Asia/Shanghai',
      asOf: (asOfRaw != null && asOfRaw.isNotEmpty) ? asOfRaw : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'monthlyExpense': monthlyExpense.toJson(),
        'yearlyExpense': yearlyExpense.toJson(),
        'recurringExpense': recurringExpense.toJson(),
        'exchangeRatesMeta': exchangeRatesMeta.toJson(),
        'activeSubscriptions': activeSubscriptions.toJson(),
        'recentPayments': recentPayments,
        'upcomingRenewals': upcomingRenewals,
        'expenseByType': expenseByType.map((e) => e.toJson('type')).toList(),
        'expenseByCategory':
            expenseByCategory.map((e) => e.toJson('category')).toList(),
        if (schedulerStatus != null) 'schedulerStatus': schedulerStatus,
        'schedulerStatusHistory': schedulerStatusHistory,
        'timezone': timezone,
        if (asOf != null) 'asOf': asOf,
      };
}
