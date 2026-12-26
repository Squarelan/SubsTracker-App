import 'package:timezone/timezone.dart' as tz;

import '../../data/models/reminder_rule.dart';
import '../../data/models/subscription.dart';
import 'currency_format.dart';
import 'date_utils.dart';

/// 单条本地定时提醒计划。
class ScheduledLocalReminder {
  const ScheduledLocalReminder({
    required this.id,
    required this.subscriptionId,
    required this.subscriptionName,
    required this.title,
    required this.body,
    required this.scheduledAtUtc,
    required this.deepLink,
  });

  final int id;
  final String subscriptionId;
  final String subscriptionName;
  final String title;
  final String body;
  final DateTime scheduledAtUtc;
  final String deepLink;
}

class _HourMinute {
  const _HourMinute(this.hour, this.minute);
  final int hour;
  final int minute;
}

tz.Location _resolveTzLocation(String timezone) {
  ensureTimeZonesInitialized();
  final trimmed = timezone.trim();
  if (trimmed.isEmpty ||
      trimmed.toUpperCase() == 'UTC' ||
      trimmed.toUpperCase() == 'ETC/UTC' ||
      trimmed.toUpperCase() == 'GMT' ||
      trimmed.toUpperCase() == 'Z') {
    return tz.UTC;
  }
  try {
    return tz.getLocation(trimmed);
  } catch (_) {
    try {
      return tz.getLocation('Asia/Shanghai');
    } catch (_) {
      return tz.UTC;
    }
  }
}

List<_HourMinute> _parseSlots(List<String> rawHours) {
  final seen = <int>{};
  final slots = <_HourMinute>[];
  var sawWildcard = false;

  for (final raw in rawHours) {
    final s = raw.trim();
    if (s.isEmpty) continue;
    if (s == '*' || s.toLowerCase() == 'all') {
      sawWildcard = true;
      continue;
    }
    final hmMatch = RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(s);
    if (hmMatch != null) {
      final h = int.tryParse(hmMatch.group(1)!);
      final m = int.tryParse(hmMatch.group(2)!);
      if (h != null && m != null && h >= 0 && h <= 23 && m >= 0 && m <= 59) {
        final key = h * 60 + m;
        if (seen.add(key)) slots.add(_HourMinute(h, m));
      }
      continue;
    }
    final hOnly = RegExp(r'^(\d{1,2})$').firstMatch(s);
    if (hOnly != null) {
      final h = int.tryParse(hOnly.group(1)!);
      if (h != null && h >= 0 && h <= 23) {
        final key = h * 60;
        if (seen.add(key)) slots.add(_HourMinute(h, 0));
      }
    }
  }

  if (slots.isEmpty || sawWildcard && slots.isEmpty) {
    return const [_HourMinute(9, 0)];
  }
  slots.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
  return slots;
}

int _deterministicNotificationId(String subId, int epochMinute) {
  var hash = 0x811c9dc5;
  final input = '$subId@$epochMinute';
  for (final code in input.codeUnits) {
    hash ^= code;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

String _buildBody(Subscription sub, String timingLabel) {
  final priceText =
      sub.amount != null ? ' · ${formatAmount(sub.amount, currency: sub.currency)}' : '';
  return '${sub.name}$timingLabel$priceText';
}

/// 根据订阅列表与通知时段生成未来本地通知计划（纯 Dart，无平台依赖）。
///
/// - `maxSlots`: iOS 滚动窗口默认 60；Android 默认 120。
/// - 自动过滤停用订阅、已确认规则及已过期时刻，按 `(subscriptionId, minute)` 去重。
List<ScheduledLocalReminder> buildLocalReminderPlan({
  required List<Subscription> subscriptions,
  required List<String> notificationHours,
  required String timezone,
  required DateTime now,
  int maxSlots = 60,
}) {
  if (maxSlots <= 0) return const [];
  final loc = _resolveTzLocation(timezone);
  final slots = _parseSlots(notificationHours);
  final nowUtc = now.toUtc();
  final candidates = <ScheduledLocalReminder>[];
  final dedupeKeys = <String>{};

  void addCandidate({
    required Subscription sub,
    required DateTime whenUtc,
    required String title,
    required String body,
  }) {
    if (!whenUtc.isAfter(nowUtc)) return;
    final epochMinute = whenUtc.millisecondsSinceEpoch ~/ 60000;
    final key = '${sub.id}#$epochMinute';
    if (!dedupeKeys.add(key)) return;
    final encodedId = Uri.encodeComponent(sub.id);
    candidates.add(
      ScheduledLocalReminder(
        id: _deterministicNotificationId(sub.id, epochMinute),
        subscriptionId: sub.id,
        subscriptionName: sub.name,
        title: title,
        body: body,
        scheduledAtUtc: whenUtc,
        deepLink: 'substracker://sub/$encodedId',
      ),
    );
  }

  for (final sub in subscriptions) {
    if (!sub.isActive || sub.id.trim().isEmpty) continue;
    final expiryUtc = sub.parsedExpiryDate;
    if (expiryUtc == null) continue;

    final List<ReminderRule> effectiveRules;
    if (sub.reminderRules.isNotEmpty) {
      effectiveRules = sub.reminderRules.where((r) => r.isEnabled).toList();
      if (effectiveRules.isEmpty) {
        // 所有规则被显式禁用 => 静音该订阅
        continue;
      }
    } else if (sub.reminderValue != null && sub.reminderValue! >= 0) {
      final rawUnit = (sub.reminderUnit ?? 'days').toLowerCase();
      final unit = (rawUnit == 'hour' || rawUnit == 'hours') ? 'hours' : 'days';
      effectiveRules = [
        ReminderRule(
          id: 'legacy',
          type: sub.reminderValue == 0 ? 'on_expiry' : 'before_expiry',
          value: sub.reminderValue!,
          unit: unit,
          matchMode: 'exact',
        ),
      ];
    } else {
      effectiveRules = const [
        ReminderRule(
          id: 'default',
          type: 'before_expiry',
          value: 3,
          unit: 'days',
          matchMode: 'exact',
        ),
      ];
    }

    final expiryLocal = tz.TZDateTime.from(expiryUtc, loc);
    final expiryDay = DateTime.utc(
      expiryLocal.year,
      expiryLocal.month,
      expiryLocal.day,
    );

    DateTime atLocalDaySlot(DateTime dayUtc, _HourMinute slot) {
      return tz.TZDateTime(
        loc,
        dayUtc.year,
        dayUtc.month,
        dayUtc.day,
        slot.hour,
        slot.minute,
      ).toUtc();
    }

    for (final rule in effectiveRules) {
      final isAcked =
          rule.acknowledgedAt != null && rule.acknowledgedAt!.trim().isNotEmpty;
      if (isAcked) continue;

      final isHours = rule.unit == 'hours' || rule.unit == 'hour';
      final value = rule.value < 0 ? 0 : rule.value;

      if (isHours) {
        switch (rule.type) {
          case 'before_expiry':
            if (rule.matchMode == 'range' && value > 0) {
              final startHour = value > 12 ? 12 : value;
              for (var h = startHour; h >= 1; h--) {
                addCandidate(
                  sub: sub,
                  whenUtc: expiryUtc.subtract(Duration(hours: h)),
                  title: '即将到期提醒',
                  body: _buildBody(sub, ' 将在 $h 小时后到期'),
                );
              }
            } else {
              final when = expiryUtc.subtract(Duration(hours: value));
              final label = value == 0 ? ' 即将到期' : ' 将在 $value 小时后到期';
              addCandidate(
                sub: sub,
                whenUtc: when,
                title: '即将到期提醒',
                body: _buildBody(sub, label),
              );
            }
          case 'on_expiry':
            addCandidate(
              sub: sub,
              whenUtc: expiryUtc,
              title: '今日到期提醒',
              body: _buildBody(sub, ' 已到续费时间'),
            );
          case 'after_expiry':
            final firstStep = value > 0 ? value : 1;
            final stepHours =
                (rule.repeatInterval != null && rule.repeatInterval! > 0)
                    ? rule.repeatInterval!
                    : firstStep;
            final maxHours = 7 * 24;
            var count = 0;
            for (var h = firstStep; h <= maxHours && count < 10; h += stepHours) {
              addCandidate(
                sub: sub,
                whenUtc: expiryUtc.add(Duration(hours: h)),
                title: '订阅已逾期',
                body: _buildBody(sub, ' 已逾期 $h 小时'),
              );
              count++;
            }
        }
      } else {
        switch (rule.type) {
          case 'before_expiry':
            if (rule.matchMode == 'range' && value > 0) {
              final startDayOffset = value > 30 ? 30 : value;
              for (var d = startDayOffset; d >= 1; d--) {
                final day = expiryDay.subtract(Duration(days: d));
                for (final slot in slots) {
                  addCandidate(
                    sub: sub,
                    whenUtc: atLocalDaySlot(day, slot),
                    title: '即将到期提醒',
                    body: _buildBody(sub, ' 将在 $d 天后到期'),
                  );
                }
              }
            } else {
              final day = expiryDay.subtract(Duration(days: value));
              final label = value == 0 ? ' 今天到期' : ' 将在 $value 天后到期';
              for (final slot in slots) {
                addCandidate(
                  sub: sub,
                  whenUtc: atLocalDaySlot(day, slot),
                  title: value == 0 ? '今日到期提醒' : '即将到期提醒',
                  body: _buildBody(sub, label),
                );
              }
            }
          case 'on_expiry':
            for (final slot in slots) {
              addCandidate(
                sub: sub,
                whenUtc: atLocalDaySlot(expiryDay, slot),
                title: '今日到期提醒',
                body: _buildBody(sub, ' 今天到期'),
              );
            }
          case 'after_expiry':
            final firstDay = value > 0 ? value : 1;
            final stepDays =
                (rule.repeatInterval != null && rule.repeatInterval! > 0)
                    ? rule.repeatInterval!
                    : 1;
            var count = 0;
            for (var d = firstDay; d <= 7 && count < 10; d += stepDays) {
              final day = expiryDay.add(Duration(days: d));
              for (final slot in slots) {
                addCandidate(
                  sub: sub,
                  whenUtc: atLocalDaySlot(day, slot),
                  title: '订阅已逾期',
                  body: _buildBody(sub, ' 已逾期 $d 天'),
                );
              }
              count++;
            }
        }
      }
    }
  }

  candidates.sort((a, b) {
    final cmp = a.scheduledAtUtc.compareTo(b.scheduledAtUtc);
    if (cmp != 0) return cmp;
    return a.subscriptionName.compareTo(b.subscriptionName);
  });

  if (candidates.length > maxSlots) {
    return candidates.sublist(0, maxSlots);
  }
  return candidates;
}
