import 'package:timezone/data/latest_10y.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

bool _tzInitialized = false;

/// 初始化 IANA 时区数据库（幂等，可在 main 与测试中安全重复调用）。
void ensureTimeZonesInitialized() {
  if (_tzInitialized) return;
  tz_data.initializeTimeZones();
  _tzInitialized = true;
}

tz.Location _resolveLocation(String timezone) {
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

/// 将 UTC 时间转换至目标时区后的日历日期对象。
DateTime dateInTimezone(DateTime dateTime, String timezone) {
  final loc = _resolveLocation(timezone);
  return tz.TZDateTime.from(dateTime.toUtc(), loc);
}

/// 计算两个时刻在指定时区下的日历天差值（to - from）。
int daysBetweenInTimezone(DateTime from, DateTime to, String timezone) {
  final fromLocal = dateInTimezone(from, timezone);
  final toLocal = dateInTimezone(to, timezone);
  final fromMid = DateTime.utc(fromLocal.year, fromLocal.month, fromLocal.day);
  final toMid = DateTime.utc(toLocal.year, toLocal.month, toLocal.day);
  return toMid.difference(fromMid).inDays;
}

/// 按指定时区格式化为 `YYYY-MM-DD`。
String formatDateInTimezone(DateTime dateTime, String timezone) {
  final local = dateInTimezone(dateTime, timezone);
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// 友好的到期倒计时文案。
String formatExpiryCountdown(int daysRemaining) {
  if (daysRemaining < 0) return '已逾期 ${-daysRemaining} 天';
  if (daysRemaining == 0) return '今天到期';
  if (daysRemaining == 1) return '明天到期';
  return '剩余 $daysRemaining 天';
}
