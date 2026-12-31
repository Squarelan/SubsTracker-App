import 'package:flutter/foundation.dart';

const int kSubscriptionModesVersion = 1;
const int kDefaultRetentionDays = 7;
const String kModesHeaderName = 'X-SubsTracker-Modes';

enum SubscriptionMode {
  cycle('cycle', '循环'),
  reset('reset', '到期重置'),
  once('once', '一次性'),
  lifetime('lifetime', '永久'),
  unknown('unknown', '暂不支持');

  const SubscriptionMode(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static SubscriptionMode parse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return SubscriptionMode.cycle;
    return switch (raw.trim()) {
      'cycle' => SubscriptionMode.cycle,
      'reset' => SubscriptionMode.reset,
      'once' => SubscriptionMode.once,
      'lifetime' => SubscriptionMode.lifetime,
      _ => SubscriptionMode.unknown,
    };
  }
}

enum ExpiryAction {
  delete('delete', '自动删除'),
  archive('archive', '自动归档'),
  keep('keep', '保留记录');

  const ExpiryAction(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static ExpiryAction? tryParse(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    return switch (raw.trim()) {
      'delete' => ExpiryAction.delete,
      'archive' => ExpiryAction.archive,
      'keep' => ExpiryAction.keep,
      _ => null,
    };
  }
}

enum LifecycleState {
  normal('normal'),
  archived('archived'),
  trashed('trashed'),
  purged('purged');

  const LifecycleState(this.wireValue);
  final String wireValue;

  static LifecycleState parse(String? raw) {
    return switch (raw?.trim()) {
      'archived' => LifecycleState.archived,
      'trashed' => LifecycleState.trashed,
      'purged' => LifecycleState.purged,
      _ => LifecycleState.normal,
    };
  }
}

@immutable
class SubscriptionModesCapability {
  const SubscriptionModesCapability({
    required this.version,
    required this.modes,
    required this.actions,
    required this.retentionDays,
    required this.automationReady,
    this.serverNow,
    this.timezone,
  });

  final int version;
  final List<String> modes;
  final List<String> actions;
  final int retentionDays;
  final bool automationReady;
  final String? serverNow;
  final String? timezone;

  bool get supportsOnce => modes.contains('once');
  bool get supportsLifetime => modes.contains('lifetime');

  static SubscriptionModesCapability? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final version = (raw['version'] as num?)?.toInt() ?? 0;
    if (version < 1) return null;
    final modes = raw['modes'] is List
        ? (raw['modes'] as List).map((e) => e.toString()).toList()
        : const ['cycle', 'reset', 'once', 'lifetime'];
    final actions = raw['actions'] is List
        ? (raw['actions'] as List).map((e) => e.toString()).toList()
        : const ['delete', 'archive', 'keep'];
    return SubscriptionModesCapability(
      version: version,
      modes: modes,
      actions: actions,
      retentionDays: (raw['retentionDays'] as num?)?.toInt() ?? kDefaultRetentionDays,
      automationReady: raw['automationReady'] == true,
      serverNow: raw['serverNow'] as String?,
      timezone: raw['timezone'] as String?,
    );
  }
}

bool isValidCalendarDay(String? day) {
  if (day == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day)) {
    return false;
  }
  final parsed = DateTime.tryParse('${day}T00:00:00Z');
  if (parsed == null) return false;
  final iso = parsed.toUtc().toIso8601String();
  return iso.length >= 10 && iso.substring(0, 10) == day;
}

/// 纯函数判定（与 Web `decideTransition` 及冻结 `transitions.json` 严格一致）。
String decideLifecycleTransition({
  required String subscriptionMode,
  required String? expiryDay,
  required String? expiryAction,
  required String lifecycleState,
  required bool isActive,
  required int revision,
  required int? taskRevision,
  required String nowIso,
  required String timezone,
  String? processedAt,
  String? purgeAt,
}) {
  if (taskRevision != null && taskRevision != revision) return 'none';
  if (subscriptionMode != 'once') return 'none';
  if (!isValidCalendarDay(expiryDay)) return 'none';
  final now = DateTime.tryParse(nowIso)?.toUtc();
  if (now == null) return 'none';

  final todayDay = _localDayForOffset(now, timezone);
  if (todayDay == null) return 'none';

  if (lifecycleState == 'trashed') {
    if (expiryAction != 'delete') return 'none';
    final p = processedAt != null ? DateTime.tryParse(processedAt)?.toUtc() : null;
    final pg = purgeAt != null ? DateTime.tryParse(purgeAt)?.toUtc() : null;
    if (p == null || pg == null) return 'none';
    if (pg.difference(p).inHours != 168 ||
        pg.millisecondsSinceEpoch - p.millisecondsSinceEpoch != 168 * 3600000) {
      return 'none';
    }
    return now.millisecondsSinceEpoch >= pg.millisecondsSinceEpoch ? 'purge' : 'none';
  }

  if (!isActive || lifecycleState != 'normal') return 'none';
  if (todayDay.compareTo(expiryDay!) <= 0) return 'none';
  if (expiryAction == 'delete') return 'trash';
  if (expiryAction == 'archive') return 'archive';
  return 'none';
}

String? _localDayForOffset(DateTime utc, String timezone) {
  // 支持常见测试与生产 IANA 时区（严格 DST 处理，未知时区返回 null）。
  final offsetMinutes = _ianaOffsetMinutes(utc, timezone);
  if (offsetMinutes == null) return null;
  final local = utc.add(Duration(minutes: offsetMinutes));
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

int? _ianaOffsetMinutes(DateTime utc, String timezone) {
  switch (timezone) {
    case 'UTC':
    case 'Etc/UTC':
      return 0;
    case 'Asia/Shanghai':
      return 480;
    case 'Asia/Tokyo':
      return 540;
    case 'Asia/Hong_Kong':
    case 'Asia/Taipei':
      return 480;
    case 'America/New_York':
      return _isUsDst(utc, standardOffsetHours: -5) ? -240 : -300;
    case 'America/Los_Angeles':
      return _isUsDst(utc, standardOffsetHours: -8) ? -420 : -480;
    default:
      return null;
  }
}

bool _isUsDst(DateTime utc, {required int standardOffsetHours}) {
  final year = utc.year;
  // 2nd Sunday of March at 02:00 local standard time
  final marchFirst = DateTime.utc(year, 3, 1);
  final marchFirstSun = 1 + ((7 - marchFirst.weekday) % 7);
  final secondSunMarch = marchFirstSun + 7;
  final dstStartUtc = DateTime.utc(year, 3, secondSunMarch, 2 - standardOffsetHours);

  // 1st Sunday of November at 02:00 local daylight time (standard + 1)
  final novFirst = DateTime.utc(year, 11, 1);
  final novFirstSun = 1 + ((7 - novFirst.weekday) % 7);
  final dstEndUtc = DateTime.utc(year, 11, novFirstSun, 2 - (standardOffsetHours + 1));

  return !utc.isBefore(dstStartUtc) && utc.isBefore(dstEndUtc);
}
