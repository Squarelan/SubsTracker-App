import 'dart:convert';

import '../../data/models/bootstrap_data.dart';
import '../../data/models/dashboard_stats.dart';
import '../../data/models/subscription.dart';
import '../../features/widgets/widget_privacy.dart';
import 'currency_format.dart';
import 'date_utils.dart';
import 'subscription_icon.dart';

/// 桌面小组件单条即将到期订阅快照。
class WidgetUpcomingItem {
  const WidgetUpcomingItem({
    required this.id,
    required this.name,
    required this.daysRemaining,
    required this.expiryDate,
    required this.amountText,
    required this.currency,
    required this.isOverdue,
    required this.deepLink,
    this.iconMode,
    this.iconValue,
    this.iconColor,
  });

  final String id;
  final String name;
  final int daysRemaining;
  final String expiryDate;
  final String amountText;
  final String currency;
  final bool isOverdue;
  final String deepLink;
  final String? iconMode;
  final String? iconValue;
  final String? iconColor;

  factory WidgetUpcomingItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String? ?? '';
    return WidgetUpcomingItem(
      id: id,
      name: json['name'] as String? ?? '',
      daysRemaining: (json['daysRemaining'] as num?)?.toInt() ?? 0,
      expiryDate: json['expiryDate'] as String? ?? '',
      amountText: json['amountText'] as String? ?? '',
      currency: (json['currency'] as String? ?? 'CNY').toUpperCase(),
      isOverdue: json['isOverdue'] == true,
      deepLink: json['deepLink'] as String? ??
          'substracker://sub/${Uri.encodeComponent(id)}',
      iconMode: json['iconMode'] as String?,
      iconValue: json['iconValue'] as String?,
      iconColor: json['iconColor'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'daysRemaining': daysRemaining,
        'expiryDate': expiryDate,
        'amountText': amountText,
        'currency': currency,
        'isOverdue': isOverdue,
        'deepLink': deepLink,
        if (iconMode != null) 'iconMode': iconMode,
        if (iconValue != null) 'iconValue': iconValue,
        if (iconColor != null) 'iconColor': iconColor,
      };
}

/// 跨平台桌面小组件共享 JSON 快照（向后兼容 schemaVersion = 1）。
class WidgetSnapshot {
  const WidgetSnapshot({
    this.schemaVersion = 1,
    required this.updatedAt,
    required this.timezone,
    this.currencySymbol = '¥',
    this.monthlyRecurring = 0,
    this.monthlyPaid = 0,
    this.activeCount = 0,
    this.expiringSoonCount = 0,
    this.upcomingItems = const [],
    this.serverId,
    this.serverName,
    this.isPrivate = false,
  });

  final int schemaVersion;
  final String updatedAt;
  final String timezone;
  final String currencySymbol;
  final double monthlyRecurring;
  final double monthlyPaid;
  final int activeCount;
  final int expiringSoonCount;
  final List<WidgetUpcomingItem> upcomingItems;
  final String? serverId;
  final String? serverName;
  final bool isPrivate;

  factory WidgetSnapshot.empty({String timezone = 'Asia/Shanghai'}) =>
      WidgetSnapshot(
        schemaVersion: 1,
        updatedAt: '',
        timezone: timezone,
      );

  factory WidgetSnapshot.fromAppData({
    required BootstrapData bootstrap,
    DashboardStats? dashboard,
    DateTime? now,
    String? serverId,
    String? serverName,
    WidgetPrivacyPolicy privacyPolicy = const WidgetPrivacyPolicy(),
  }) {
    final refNow = (now ?? DateTime.now()).toUtc();
    final timezone = bootstrap.timezone.isNotEmpty
        ? bootstrap.timezone
        : (dashboard?.timezone ?? 'Asia/Shanghai');

    final activeSubs = bootstrap.subscriptions
        .where((s) =>
            s.isActive &&
            s.parsedExpiryDate != null &&
            s.canScheduleExpiry &&
            !s.isLifetime &&
            !s.isUnknownMode &&
            s.lifecycleState == 'normal')
        .toList();

    final withDays = <(Subscription, int)>[
      for (final sub in activeSubs)
        (
          sub,
          daysBetweenInTimezone(refNow, sub.parsedExpiryDate!, timezone),
        ),
    ].where((e) => !(e.$1.isOnce && e.$2 < 0)).toList();
    withDays.sort((a, b) => a.$2.compareTo(b.$2));

    final expiringSoonCount = dashboard?.activeSubscriptions.expiringSoon ??
        withDays.where((e) => e.$2 >= 0 && e.$2 <= 7).length;

    final querySuffix = (serverId != null && serverId.isNotEmpty)
        ? '?serverId=${Uri.encodeQueryComponent(serverId)}'
        : '';

    final topItems = withDays.take(5).map((entry) {
      final sub = entry.$1;
      final days = entry.$2;
      final rawAmountText = sub.amount != null
          ? formatAmount(sub.amount, currency: sub.currency)
          : '';
      // 锁屏/隐私开启时绝不泄露自定义字符或可反推订阅的图标。
      final resolvedIcon = privacyPolicy.hideSensitiveDetails
          ? const ResolvedSubscriptionIcon(
              mode: 'symbol',
              value: 'lock',
              color: 'gray',
            )
          : resolveSubscriptionIcon(
              fields: [sub.name, sub.customType, sub.category],
              choice: sub.iconState?.icon,
            );
      return WidgetUpcomingItem(
        id: sub.id,
        name: privacyPolicy.maskName(sub.name),
        daysRemaining: days,
        expiryDate: formatDateInTimezone(sub.parsedExpiryDate!, timezone),
        amountText: privacyPolicy.maskAmount(rawAmountText),
        currency: sub.currency,
        isOverdue: days < 0,
        deepLink: 'substracker://sub/${Uri.encodeComponent(sub.id)}$querySuffix',
        iconMode: resolvedIcon.mode,
        iconValue: resolvedIcon.value,
        iconColor: resolvedIcon.color,
      );
    }).toList();

    return WidgetSnapshot(
      schemaVersion: 1,
      updatedAt: refNow.toIso8601String(),
      timezone: timezone,
      currencySymbol: '¥',
      monthlyRecurring: dashboard?.recurringExpense.monthly ?? 0,
      monthlyPaid: dashboard?.monthlyExpense.amount ?? 0,
      activeCount: dashboard?.activeSubscriptions.active ??
          bootstrap.subscriptions
              .where((s) => s.isActive && s.lifecycleState == 'normal')
              .length,
      expiringSoonCount: expiringSoonCount,
      upcomingItems: topItems,
      serverId: serverId,
      serverName: serverName,
      isPrivate: privacyPolicy.hideSensitiveDetails,
    );
  }

  factory WidgetSnapshot.fromJson(Map<String, dynamic> json) {
    final rawItems = json['upcomingItems'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((e) =>
                WidgetUpcomingItem.fromJson(Map<String, dynamic>.from(e)))
            .take(5)
            .toList()
        : const <WidgetUpcomingItem>[];
    return WidgetSnapshot(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      updatedAt: json['updatedAt'] as String? ?? '',
      timezone: json['timezone'] as String? ?? 'Asia/Shanghai',
      currencySymbol: json['currencySymbol'] as String? ?? '¥',
      monthlyRecurring: (json['monthlyRecurring'] as num?)?.toDouble() ?? 0,
      monthlyPaid: (json['monthlyPaid'] as num?)?.toDouble() ?? 0,
      activeCount: (json['activeCount'] as num?)?.toInt() ?? 0,
      expiringSoonCount: (json['expiringSoonCount'] as num?)?.toInt() ?? 0,
      upcomingItems: items,
      serverId: json['serverId'] as String?,
      serverName: json['serverName'] as String?,
      isPrivate: json['isPrivate'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'updatedAt': updatedAt,
        'timezone': timezone,
        'currencySymbol': currencySymbol,
        'monthlyRecurring': double.parse(monthlyRecurring.toStringAsFixed(2)),
        'monthlyPaid': double.parse(monthlyPaid.toStringAsFixed(2)),
        'activeCount': activeCount,
        'expiringSoonCount': expiringSoonCount,
        'upcomingItems': upcomingItems.take(5).map((e) => e.toJson()).toList(),
        if (serverId != null) 'serverId': serverId,
        if (serverName != null) 'serverName': serverName,
        'isPrivate': isPrivate,
      };

  String toJsonString() => jsonEncode(toJson());
}
