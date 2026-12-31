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
    this.serverId,
    this.ruleId,
    this.onceKey,
    this.intervalKey,
  });

  final int id;
  final String subscriptionId;
  final String subscriptionName;
  final String title;
  final String body;
  final DateTime scheduledAtUtc;
  final String deepLink;
  final String? serverId;
  final String? ruleId;
  final String? onceKey;
  final String? intervalKey;
}

class _HourMinute {
  const _HourMinute(this.hour, this.minute);
  final int hour;
  final int minute;
}

class _DayRuleMatch {
  const _DayRuleMatch({
    required this.rule,
    required this.rank,
    required this.exactPriority,
    required this.title,
    required this.label,
  });

  final ReminderRule rule;
  final int rank; // 与服务端 scheduler.js 一致：on_expiry=0，before_expiry=value*24
  final int exactPriority; // 相同 rank 时 exact 优先于 range
  final String title;
  final String label;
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

bool _hasExplicitSlots(List<String> rawHours) {
  for (final raw in rawHours) {
    final s = raw.trim().replaceAll('：', ':');
    if (s.isEmpty || s == '*' || s.toLowerCase() == 'all') continue;
    final hmMatch = RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(s);
    if (hmMatch != null) {
      final h = int.tryParse(hmMatch.group(1)!);
      final m = int.tryParse(hmMatch.group(2)!);
      if (h != null && m != null && h >= 0 && h <= 23 && m >= 0 && m <= 59) {
        return true;
      }
      continue;
    }
    final hOnly = RegExp(r'^(\d{1,2})$').firstMatch(s);
    if (hOnly != null) {
      final h = int.tryParse(hOnly.group(1)!);
      if (h != null && h >= 0 && h <= 23) {
        return true;
      }
    }
  }
  return false;
}

List<_HourMinute> _parseSlots(List<String> rawHours) {
  final seen = <int>{};
  final slots = <_HourMinute>[];
  var sawWildcard = false;

  for (final raw in rawHours) {
    final s = raw.trim().replaceAll('：', ':');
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

  if (slots.isEmpty || (sawWildcard && slots.isEmpty)) {
    return const [_HourMinute(9, 0)];
  }
  slots.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
  return slots;
}

int _deterministicNotificationId(String scopeKey, String subId, int epochMinute) {
  var hash = 0x811c9dc5;
  final input = '$scopeKey|$subId@$epochMinute';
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

String _buildDeepLink(String subId, String? serverId) {
  final encodedId = Uri.encodeComponent(subId);
  if (serverId != null && serverId.isNotEmpty) {
    return 'substracker://sub/$encodedId?serverId=${Uri.encodeQueryComponent(serverId)}';
  }
  return 'substracker://sub/$encodedId';
}

String _localDayKey(DateTime dayUtc) =>
    '${dayUtc.year}-${dayUtc.month.toString().padLeft(2, '0')}-${dayUtc.day.toString().padLeft(2, '0')}';

/// 根据订阅列表与通知时段生成未来本地通知计划（纯 Dart，无平台依赖）。
///
/// 对齐服务端 `reminder-engine.js` 与 `scheduler.js` 语义：
/// - 日级规则（`on_expiry` / `before_expiry` 且 `unit != 'hours'`）遵循 `repeatInWindow`
///   （`'once'` | `'every_hour'` | 跟随全局 `notifyEveryAllowedHour`，默认每天仅一次）；
/// - 提前区间规则（`before_expiry` 且 `matchMode == 'range'`）与 `reminder-engine.js` 一致：
///   按 `[0, value]`（含到期日 `d == 0` / 到期时刻 `h == 0`）与滚动规划窗口 `[now, now + horizonDays]`
///   求交集，限制重复区间枚举成本，不再硬编码 30 天或 12 小时上限；
/// - 固定单日规则（`on_expiry` 及非 `range` 的日级 `before_expiry`）不受 `horizonDays` 截断，
///   保留所有将来候选并按时间与其他计划合并、去重后再受 `maxSlots` 条数上限约束；
/// - 逾期规则（`after_expiry`）的 `repeatInterval` 始终以**小时**为单位，并从当前时刻
///   向未来滚动 `horizonDays` 天窗口生成计划（不受到期后 7 天死上限限制）；
/// - `maxSlots`: iOS 滚动窗口默认 60；Android 默认 120；
/// - 自动过滤停用订阅、已确认停止规则及已过期时刻，并在 DST 跳变/回拨时保持去重。
List<ScheduledLocalReminder> buildLocalReminderPlan({
  required List<Subscription> subscriptions,
  required List<String> notificationHours,
  required String timezone,
  required DateTime now,
  int maxSlots = 60,
  bool notifyEveryAllowedHour = false,
  String? serverId,
  int horizonDays = 60,
  Set<String> consumedOnceKeys = const {},
  Map<String, DateTime> lastEmittedByIntervalKey = const {},
}) {
  if (maxSlots <= 0) return const [];
  final loc = _resolveTzLocation(timezone);
  final hasExplicitSlots = _hasExplicitSlots(notificationHours);
  final slots = _parseSlots(notificationHours);
  final nowUtc = now.toUtc();
  final nowLocal = tz.TZDateTime.from(nowUtc, loc);
  final nowDay = DateTime.utc(nowLocal.year, nowLocal.month, nowLocal.day);
  final safeHorizon = horizonDays.clamp(1, 365);
  final horizonEndDay = nowDay.add(Duration(days: safeHorizon));
  final horizonEndUtc = nowUtc.add(Duration(days: safeHorizon));
  final scopeKey = serverId ?? '';

  final candidates = <ScheduledLocalReminder>[];
  final eventDedupeKeys = <String>{};
  final onceDayKeys = <String>{};

  void addCandidate({
    required Subscription sub,
    required ReminderRule rule,
    required DateTime whenUtc,
    required String title,
    required String body,
    String? localDayOnceKey,
    String? intervalKey,
  }) {
    if (!whenUtc.isAfter(nowUtc)) return;
    if (localDayOnceKey != null &&
        (consumedOnceKeys.contains(localDayOnceKey) ||
            onceDayKeys.contains(localDayOnceKey))) {
      return;
    }
    final epochMinute = whenUtc.millisecondsSinceEpoch ~/ 60000;
    final key = '$scopeKey#${sub.id}#$epochMinute';
    if (!eventDedupeKeys.add(key)) return;
    if (localDayOnceKey != null) {
      onceDayKeys.add(localDayOnceKey);
    }
    candidates.add(
      ScheduledLocalReminder(
        id: _deterministicNotificationId(scopeKey, sub.id, epochMinute),
        subscriptionId: sub.id,
        subscriptionName: sub.name,
        title: title,
        body: body,
        scheduledAtUtc: whenUtc,
        deepLink: _buildDeepLink(sub.id, serverId),
        serverId: serverId,
        ruleId: rule.id,
        onceKey: localDayOnceKey,
        intervalKey: intervalKey,
      ),
    );
  }

  for (final sub in subscriptions) {
    if (!sub.isActive || sub.id.trim().isEmpty) continue;
    // 永久 / 未知模式 / 非正常状态不排程本地到期提醒
    if (!sub.canScheduleExpiry ||
        sub.isLifetime ||
        sub.isUnknownMode ||
        sub.lifecycleState != 'normal') {
      continue;
    }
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
    // 一次性订阅过期次日起不再排程本地提醒
    if (sub.isOnce && expiryDay.isBefore(nowDay)) {
      continue;
    }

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

    // 收集同一订阅、同一到期周期内各当地日的「日级非逾期」命中规则；
    // 与服务端 scheduler.js 一致：同日命中多条时仅选取最紧的一条，再按其窗口策略生成计划。
    final dayNonOverdueMatches = <DateTime, List<_DayRuleMatch>>{};

    for (final rule in effectiveRules) {
      final isAcked =
          rule.acknowledgedAt != null && rule.acknowledgedAt!.trim().isNotEmpty;
      // 仅当 repeatUntil == 'acknowledged' 且已确认时停止，或已确认规则直接跳过。
      if (isAcked) continue;

      final isHours = rule.unit == 'hours' || rule.unit == 'hour';
      final value = rule.value < 0 ? 0 : rule.value;
      final effectiveWindowMode = rule.repeatInWindow == 'once' ||
              rule.repeatInWindow == 'every_hour'
          ? rule.repeatInWindow!
          : (notifyEveryAllowedHour ? 'every_hour' : 'once');
      final emitOncePerDay = effectiveWindowMode == 'once';

      String makeOnceKey(String dayKey) =>
          '$scopeKey|${sub.id}|${rule.id}|${sub.expiryDate}|${loc.name}|$dayKey|${rule.type}:${rule.value}:${rule.unit}:${rule.matchMode ?? ''}:$effectiveWindowMode';

      if (rule.type == 'after_expiry') {
        // 服务端契约：逾期重复间隔始终以小时计（无论 unit 是 'days' 还是 'hours'）。
        final stepHours =
            (rule.repeatInterval != null && rule.repeatInterval! > 0)
                ? rule.repeatInterval!
                : 24;
        final intervalKey = '$scopeKey|${sub.id}|${rule.id}|${sub.expiryDate}';
        final persistedLastUtc = lastEmittedByIntervalKey[intervalKey]?.toUtc();
        final firstEligibleUtc = value > 0
            ? expiryUtc.add(Duration(hours: isHours ? value : value * 24))
            : expiryUtc;

        if (isHours && notificationHours.isEmpty) {
          // 纯小时级且未限制窗口时段：从锚点按 repeatInterval 小时步进至未来窗口，
          // 并遵守已持久化的最近有效投递时刻。
          var nextUtc = firstEligibleUtc;
          final earliestAfterLast = persistedLastUtc?.add(Duration(hours: stepHours));
          if (!nextUtc.isAfter(nowUtc)) {
            final elapsedMs = nowUtc.difference(firstEligibleUtc).inMilliseconds;
            final stepMs = stepHours * 3600 * 1000;
            final stepsNeeded = (elapsedMs ~/ stepMs) + 1;
            nextUtc = firstEligibleUtc.add(Duration(milliseconds: stepsNeeded * stepMs));
          }
          while (earliestAfterLast != null && nextUtc.isBefore(earliestAfterLast)) {
            nextUtc = nextUtc.add(Duration(hours: stepHours));
          }
          final maxEnd = nowUtc.add(Duration(days: safeHorizon));
          var emitted = 0;
          while (!nextUtc.isAfter(maxEnd) && emitted < maxSlots) {
            final overdueHours = nextUtc.difference(expiryUtc).inHours;
            addCandidate(
              sub: sub,
              rule: rule,
              whenUtc: nextUtc,
              title: '订阅已逾期',
              body: _buildBody(
                sub,
                overdueHours >= 24
                    ? ' 已逾期 ${overdueHours ~/ 24} 天'
                    : ' 已逾期 $overdueHours 小时',
              ),
              intervalKey: intervalKey,
            );
            emitted++;
            nextUtc = nextUtc.add(Duration(hours: stepHours));
          }
        } else {
          // 按实例时区与允许发送时段滚动检查（跨 DST 安全，不受 7 天限制）。
          // 统一首轮规划与重排逻辑：若台账存在同周期最近已推定投递时刻，直接作为初始 lastEmittedUtc。
          final startDay = expiryDay.isAfter(nowDay) ? expiryDay : nowDay;
          final endDay = nowDay.add(Duration(days: safeHorizon));
          final minIntervalMinutes = stepHours * 60;
          DateTime? lastEmittedUtc = persistedLastUtc;
          var emitted = 0;

          for (var day = startDay;
              !day.isAfter(endDay) && emitted < maxSlots;
              day = day.add(const Duration(days: 1))) {
            final dayKey = _localDayKey(day);
            for (final slot in slots) {
              final whenUtc = atLocalDaySlot(day, slot);
              if (!whenUtc.isAfter(nowUtc)) continue;
              if (whenUtc.isBefore(firstEligibleUtc)) continue;
              if (lastEmittedUtc != null &&
                  whenUtc.difference(lastEmittedUtc).inMinutes < minIntervalMinutes) {
                continue;
              }
              final overdueDays = day.difference(expiryDay).inDays;
              final overdueHours = whenUtc.difference(expiryUtc).inHours;
              final label = overdueDays > 0
                  ? ' 已逾期 $overdueDays 天'
                  : ' 已逾期 ${overdueHours < 1 ? 1 : overdueHours} 小时';
              final beforeCount = candidates.length;
              addCandidate(
                sub: sub,
                rule: rule,
                whenUtc: whenUtc,
                title: '订阅已逾期',
                body: _buildBody(sub, label),
                localDayOnceKey: emitOncePerDay && stepHours >= 24
                    ? makeOnceKey(dayKey)
                    : null,
                intervalKey: intervalKey,
              );
              if (candidates.length > beforeCount) {
                lastEmittedUtc = whenUtc;
                emitted++;
                if (emitted >= maxSlots) break;
              }
            }
          }
        }
        continue;
      }

      if (isHours) {
        switch (rule.type) {
          case 'before_expiry':
            if (rule.matchMode == 'range' && value > 0) {
              final ruleStartUtc = expiryUtc.subtract(Duration(hours: value));
              final effectiveEndUtc =
                  expiryUtc.isBefore(horizonEndUtc) ? expiryUtc : horizonEndUtc;
              if (!effectiveEndUtc.isAfter(nowUtc) ||
                  effectiveEndUtc.isBefore(ruleStartUtc)) {
                break;
              }
              if (hasExplicitSlots) {
                final scanStartUtc =
                    ruleStartUtc.isAfter(nowUtc) ? ruleStartUtc : nowUtc;
                final scanStartLocal = tz.TZDateTime.from(scanStartUtc, loc);
                final scanEndLocal = tz.TZDateTime.from(effectiveEndUtc, loc);
                final startDay = DateTime.utc(
                  scanStartLocal.year,
                  scanStartLocal.month,
                  scanStartLocal.day,
                );
                final endDay = DateTime.utc(
                  scanEndLocal.year,
                  scanEndLocal.month,
                  scanEndLocal.day,
                );
                var emitted = 0;
                for (var day = startDay;
                    !day.isAfter(endDay) && emitted < maxSlots;
                    day = day.add(const Duration(days: 1))) {
                  for (final slot in slots) {
                    final whenUtc = atLocalDaySlot(day, slot);
                    if (!whenUtc.isAfter(nowUtc)) continue;
                    if (whenUtc.isBefore(ruleStartUtc)) continue;
                    if (whenUtc.isAfter(effectiveEndUtc)) continue;
                    final remMinutes = expiryUtc.difference(whenUtc).inMinutes;
                    final remHours = (remMinutes / 60.0).ceil();
                    final label =
                        remMinutes <= 0 ? ' 即将到期' : ' 将在 $remHours 小时后到期';
                    final beforeCount = candidates.length;
                    addCandidate(
                      sub: sub,
                      rule: rule,
                      whenUtc: whenUtc,
                      title: '即将到期提醒',
                      body: _buildBody(sub, label),
                    );
                    if (candidates.length > beforeCount) {
                      emitted++;
                      if (emitted >= maxSlots) break;
                    }
                  }
                }
              } else {
                var whenUtc = ruleStartUtc;
                if (!whenUtc.isAfter(nowUtc)) {
                  final elapsedMs =
                      nowUtc.difference(ruleStartUtc).inMilliseconds;
                  const stepMs = 3600 * 1000;
                  final stepsNeeded = (elapsedMs ~/ stepMs) + 1;
                  whenUtc = ruleStartUtc
                      .add(Duration(milliseconds: stepsNeeded * stepMs));
                }
                var emitted = 0;
                while (!whenUtc.isAfter(effectiveEndUtc) && emitted < maxSlots) {
                  final remMinutes = expiryUtc.difference(whenUtc).inMinutes;
                  final remHours = (remMinutes / 60.0).ceil();
                  final label =
                      remMinutes <= 0 ? ' 即将到期' : ' 将在 $remHours 小时后到期';
                  final beforeCount = candidates.length;
                  addCandidate(
                    sub: sub,
                    rule: rule,
                    whenUtc: whenUtc,
                    title: '即将到期提醒',
                    body: _buildBody(sub, label),
                  );
                  if (candidates.length > beforeCount) {
                    emitted++;
                  }
                  whenUtc = whenUtc.add(const Duration(hours: 1));
                }
              }
            } else {
              final when = expiryUtc.subtract(Duration(hours: value));
              final label = value == 0 ? ' 即将到期' : ' 将在 $value 小时后到期';
              addCandidate(
                sub: sub,
                rule: rule,
                whenUtc: when,
                title: '即将到期提醒',
                body: _buildBody(sub, label),
              );
            }
          case 'on_expiry':
            addCandidate(
              sub: sub,
              rule: rule,
              whenUtc: expiryUtc,
              title: '今日到期提醒',
              body: _buildBody(sub, ' 已到续费时间'),
            );
        }
      } else {
        switch (rule.type) {
          case 'before_expiry':
            if (rule.matchMode == 'range' && value > 0) {
              final rangeStartDay = expiryDay.subtract(Duration(days: value));
              final clampedStartDay =
                  rangeStartDay.isAfter(nowDay) ? rangeStartDay : nowDay;
              final clampedEndDay =
                  expiryDay.isBefore(horizonEndDay) ? expiryDay : horizonEndDay;
              for (var day = clampedStartDay;
                  !day.isAfter(clampedEndDay);
                  day = day.add(const Duration(days: 1))) {
                final d = expiryDay.difference(day).inDays;
                dayNonOverdueMatches.putIfAbsent(day, () => []).add(
                      _DayRuleMatch(
                        rule: rule,
                        rank: value * 24,
                        exactPriority: 1,
                        title: d == 0 ? '今日到期提醒' : '即将到期提醒',
                        label: d == 0 ? ' 今天到期' : ' 将在 $d 天后到期',
                      ),
                    );
              }
            } else {
              final day = expiryDay.subtract(Duration(days: value));
              if (!day.isBefore(nowDay)) {
                dayNonOverdueMatches.putIfAbsent(day, () => []).add(
                      _DayRuleMatch(
                        rule: rule,
                        rank: value * 24,
                        exactPriority: 0,
                        title: value == 0 ? '今日到期提醒' : '即将到期提醒',
                        label: value == 0 ? ' 今天到期' : ' 将在 $value 天后到期',
                      ),
                    );
              }
            }
          case 'on_expiry':
            if (!expiryDay.isBefore(nowDay)) {
              dayNonOverdueMatches.putIfAbsent(expiryDay, () => []).add(
                    _DayRuleMatch(
                      rule: rule,
                      rank: 0,
                      exactPriority: 0,
                      title: '今日到期提醒',
                      label: ' 今天到期',
                    ),
                  );
            }
        }
      }
    }

    // 对每个当地日仅保留优先级最高的一条日级非逾期规则，按该规则窗口策略排程。
    final matchedDays = dayNonOverdueMatches.keys.toList()..sort();
    for (final day in matchedDays) {
      final matches = dayNonOverdueMatches[day]!
        ..sort((a, b) {
          final byRank = a.rank.compareTo(b.rank);
          if (byRank != 0) return byRank;
          final byExact = a.exactPriority.compareTo(b.exactPriority);
          if (byExact != 0) return byExact;
          return a.rule.id.compareTo(b.rule.id);
        });
      final winner = matches.first;
      final rule = winner.rule;
      final effectiveWindowMode = rule.repeatInWindow == 'once' ||
              rule.repeatInWindow == 'every_hour'
          ? rule.repeatInWindow!
          : (notifyEveryAllowedHour ? 'every_hour' : 'once');
      final emitOncePerDay = effectiveWindowMode == 'once';
      final dayKey = _localDayKey(day);
      final onceKey =
          '$scopeKey|${sub.id}|${rule.id}|${sub.expiryDate}|${loc.name}|$dayKey|${rule.type}:${rule.value}:${rule.unit}:${rule.matchMode ?? ''}:$effectiveWindowMode';

      for (final slot in slots) {
        addCandidate(
          sub: sub,
          rule: rule,
          whenUtc: atLocalDaySlot(day, slot),
          title: winner.title,
          body: _buildBody(sub, winner.label),
          localDayOnceKey: emitOncePerDay ? onceKey : null,
        );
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
