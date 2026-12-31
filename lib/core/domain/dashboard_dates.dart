import '../../data/models/subscription.dart';
import 'currency_format.dart';
import 'date_utils.dart';

/// 仪表盘价格语义，区分未定价、明确免费（0）与有价订阅。
enum DashboardPriceState {
  unpriced,
  zero,
  priced;

  static DashboardPriceState? tryParse(dynamic raw) {
    if (raw is! String) return null;
    return switch (raw.trim().toLowerCase()) {
      'unpriced' => DashboardPriceState.unpriced,
      'zero' => DashboardPriceState.zero,
      'priced' => DashboardPriceState.priced,
      _ => null,
    };
  }
}

/// 纯日历日（无时区偏移），用于安全计算自然日差值。
class CalendarDay {
  const CalendarDay(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  String get formatted =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  int daysUntil(CalendarDay other) {
    final from = DateTime.utc(year, month, day);
    final to = DateTime.utc(other.year, other.month, other.day);
    return to.difference(from).inDays;
  }

  @override
  bool operator ==(Object other) =>
      other is CalendarDay &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => formatted;
}

final RegExp _plainDayPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final RegExp _intStringPattern = RegExp(r'^[+-]?\d+$');
final RegExp _tzSuffixPattern = RegExp(r'(?:[zZ]|[+-]\d{2}:?\d{2})$');

/// 严格整数解析：接受 int、无小数部分的有限 double、纯整数字符串；拒绝 null/空串/bool/小数。
int? strictIntOrNull(dynamic raw) {
  if (raw == null || raw is bool) return null;
  if (raw is int) return raw;
  if (raw is double) {
    if (!raw.isFinite || raw.truncateToDouble() != raw) return null;
    return raw.toInt();
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || !_intStringPattern.hasMatch(trimmed)) return null;
    return int.tryParse(trimmed);
  }
  return null;
}

/// 严格金额解析：在数值转换前拦截 null、空字符串、bool、NaN、Infinity。
double? strictAmountOrNull(dynamic raw) {
  if (raw == null || raw is bool) return null;
  if (raw is num) {
    final value = raw.toDouble();
    return value.isFinite ? value : null;
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }
  return null;
}

String? _nonEmptyString(dynamic raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// 解析并校验合法的纯日历日 `YYYY-MM-DD`。
CalendarDay? parsePlainCalendarDay(String raw) {
  final trimmed = raw.trim();
  final match = _plainDayPattern.firstMatch(trimmed);
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final probe = DateTime.utc(year, month, day);
  if (probe.year != year || probe.month != month || probe.day != day) {
    return null;
  }
  return CalendarDay(year, month, day);
}

CalendarDay calendarDayFromInstant(DateTime instant, String timezone) {
  final local = dateInTimezone(instant.toUtc(), timezone);
  return CalendarDay(local.year, local.month, local.day);
}

/// 解析到期或支付日期：优先纯 `YYYY-MM-DD`，否则带时区时刻投影到实例 IANA 时区。
CalendarDay? resolveCalendarDay(String? raw, String timezone) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final plain = parsePlainCalendarDay(trimmed);
  if (plain != null) return plain;
  final parsed = DateTime.tryParse(trimmed);
  if (parsed == null) return null;
  if (_tzSuffixPattern.hasMatch(trimmed)) {
    return calendarDayFromInstant(parsed.toUtc(), timezone);
  }
  return CalendarDay(parsed.year, parsed.month, parsed.day);
}

bool isSameCalendarDayInTimezone(DateTime a, DateTime b, String timezone) {
  return calendarDayFromInstant(a, timezone) ==
      calendarDayFromInstant(b, timezone);
}

String? _readSubscriptionId(Map<String, dynamic> map) {
  return _nonEmptyString(map['subscriptionId']) ??
      _nonEmptyString(map['subId']) ??
      _nonEmptyString(map['subID']);
}

class DashboardUpcomingEntry {
  const DashboardUpcomingEntry({
    required this.name,
    required this.currency,
    required this.raw,
    this.subscriptionId,
    this.amount,
    this.amountCNY,
    this.rawRenewalDate,
    this.rawDaysUntilRenewal,
    this.priceState,
    this.customType,
    this.subscriptionMode = 'cycle',
    this.canRenew,
  });

  final String name;
  final String? subscriptionId;
  final double? amount;
  final double? amountCNY;
  final String currency;
  final String? rawRenewalDate;
  final int? rawDaysUntilRenewal;
  final DashboardPriceState? priceState;
  final String? customType;
  final String subscriptionMode;
  final bool? canRenew;
  final Map<String, dynamic> raw;

  bool get isOnce => subscriptionMode == 'once';

  factory DashboardUpcomingEntry.fromJson(Map<String, dynamic> json) {
    final renewalDate = _nonEmptyString(json['renewalDate']) ??
        _nonEmptyString(json['expiryDate']);
    final days = strictIntOrNull(json['daysUntilRenewal']) ??
        strictIntOrNull(json['daysRemaining']);
    final mode = _nonEmptyString(json['subscriptionMode']) ?? 'cycle';
    return DashboardUpcomingEntry(
      name: _nonEmptyString(json['name']) ?? '已失效订阅',
      subscriptionId: _readSubscriptionId(json),
      amount: strictAmountOrNull(json['amount']),
      amountCNY: strictAmountOrNull(json['amountCNY']),
      currency: (_nonEmptyString(json['currency']) ?? 'CNY').toUpperCase(),
      rawRenewalDate: renewalDate,
      rawDaysUntilRenewal: days,
      priceState: DashboardPriceState.tryParse(json['priceState']),
      customType: _nonEmptyString(json['customType']),
      subscriptionMode: mode,
      canRenew: json['canRenew'] is bool ? json['canRenew'] as bool : null,
      raw: json,
    );
  }
}

class DashboardPaymentEntry {
  const DashboardPaymentEntry({
    required this.name,
    required this.currency,
    required this.note,
    required this.raw,
    this.subscriptionId,
    this.paymentId,
    this.amount,
    this.amountCNY,
    this.rawPaymentDate,
    this.priceState,
    this.subscriptionPurged = false,
  });

  final String name;
  final String? subscriptionId;
  final String? paymentId;
  final double? amount;
  final double? amountCNY;
  final String currency;
  final String? rawPaymentDate;
  final String note;
  final DashboardPriceState? priceState;
  final bool subscriptionPurged;
  final Map<String, dynamic> raw;

  factory DashboardPaymentEntry.fromJson(Map<String, dynamic> json) {
    return DashboardPaymentEntry(
      name: _nonEmptyString(json['name']) ?? '已失效订阅',
      subscriptionId: _readSubscriptionId(json),
      paymentId: _nonEmptyString(json['paymentId']) ?? _nonEmptyString(json['id']),
      amount: strictAmountOrNull(json['amount']),
      amountCNY: strictAmountOrNull(json['amountCNY']),
      currency: (_nonEmptyString(json['currency']) ?? 'CNY').toUpperCase(),
      rawPaymentDate:
          _nonEmptyString(json['paymentDate']) ?? _nonEmptyString(json['date']),
      note: (json['note'] as String? ?? '').trim(),
      priceState: DashboardPriceState.tryParse(json['priceState']),
      subscriptionPurged: json['subscriptionPurged'] == true,
      raw: json,
    );
  }
}

class UpcomingDisplayResult {
  const UpcomingDisplayResult({
    required this.subtitle,
    this.dateText,
    this.days,
    this.dateDisagreesWithServer = false,
    this.isOutOfWindow = false,
  });

  final String? dateText;
  final int? days;
  final String subtitle;
  final bool dateDisagreesWithServer;
  final bool isOutOfWindow;
}

/// 统一计算即将到期项的日期、倒计时与副标题（严禁出现「— · 今天到期」）。
UpcomingDisplayResult resolveUpcomingDisplay(
  DashboardUpcomingEntry entry, {
  required String timezone,
  required DateTime now,
  bool snapshotFreshSameDay = true,
}) {
  final targetDay = resolveCalendarDay(entry.rawRenewalDate, timezone);
  if (targetDay != null) {
    final today = calendarDayFromInstant(now, timezone);
    final days = today.daysUntil(targetDay);
    final disagrees = entry.rawDaysUntilRenewal != null &&
        entry.rawDaysUntilRenewal != days;
    return UpcomingDisplayResult(
      dateText: targetDay.formatted,
      days: days,
      subtitle: '${targetDay.formatted} · ${formatExpiryCountdown(days)}',
      dateDisagreesWithServer: disagrees,
      isOutOfWindow: days < 0 || days > 7,
    );
  }

  if (snapshotFreshSameDay && entry.rawDaysUntilRenewal != null) {
    final days = entry.rawDaysUntilRenewal!;
    return UpcomingDisplayResult(
      days: days,
      subtitle: formatExpiryCountdown(days),
      isOutOfWindow: days < 0 || days > 7,
    );
  }

  return const UpcomingDisplayResult(subtitle: '到期日待确认');
}

String formatPaymentSubtitle(
  DashboardPaymentEntry entry, {
  required String timezone,
}) {
  final day = resolveCalendarDay(entry.rawPaymentDate, timezone);
  final dateText = day?.formatted ?? '支付日待确认';
  return entry.note.isNotEmpty ? '$dateText · ${entry.note}' : dateText;
}

String formatDashboardPrice({
  required DashboardPriceState? priceState,
  required double? amount,
  required String currency,
  Subscription? matchedSubscription,
}) {
  switch (priceState) {
    case DashboardPriceState.unpriced:
      return '未定价';
    case DashboardPriceState.zero:
      return formatAmount(0, currency: currency);
    case DashboardPriceState.priced:
      if (amount != null && amount > 0) {
        return formatAmount(amount, currency: currency);
      }
      return '价格待确认';
    case null:
      if (amount != null && amount > 0) {
        return formatAmount(amount, currency: currency);
      }
      if (matchedSubscription != null) {
        final subAmount = matchedSubscription.amount;
        if (subAmount == null) return '未定价';
        if (subAmount == 0) return formatAmount(0, currency: currency);
        if (subAmount > 0) return formatAmount(subAmount, currency: currency);
      }
      return '价格待确认';
  }
}

sealed class SubscriptionMatchResult {
  const SubscriptionMatchResult();
}

class SubscriptionMatched extends SubscriptionMatchResult {
  const SubscriptionMatched(this.subscription);
  final Subscription subscription;
}

class SubscriptionAmbiguous extends SubscriptionMatchResult {
  const SubscriptionAmbiguous(this.candidates);
  final List<Subscription> candidates;
}

class SubscriptionNotFound extends SubscriptionMatchResult {
  const SubscriptionNotFound();
}

/// 严格按订阅 ID 关联；仅旧版缺 ID 时允许唯一同名匹配，否则要求用户选择。
SubscriptionMatchResult resolveSubscriptionMatch({
  required String? subscriptionId,
  required String name,
  required List<Subscription> subscriptions,
}) {
  if (subscriptionId != null && subscriptionId.isNotEmpty) {
    for (final s in subscriptions) {
      if (s.id == subscriptionId) {
        return SubscriptionMatched(s);
      }
    }
    return const SubscriptionNotFound();
  }

  final trimmedName = name.trim();
  if (trimmedName.isEmpty) return const SubscriptionNotFound();

  final candidates = subscriptions.where((s) => s.name == trimmedName).toList();
  if (candidates.length == 1) return SubscriptionMatched(candidates.first);
  if (candidates.length > 1) return SubscriptionAmbiguous(candidates);
  return const SubscriptionNotFound();
}
