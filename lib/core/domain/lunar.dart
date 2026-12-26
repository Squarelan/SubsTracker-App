/// 1900–2100 农历转换与周期计算（忠实移植自主仓 src/core/lunar.js）。
class LunarDate {
  const LunarDate({
    required this.year,
    required this.month,
    required this.day,
    required this.isLeap,
    required this.yearStr,
    required this.monthStr,
    required this.dayStr,
    required this.fullStr,
  });

  final int year;
  final int month;
  final int day;
  final bool isLeap;
  final String yearStr;
  final String monthStr;
  final String dayStr;
  final String fullStr;

  @override
  bool operator ==(Object other) {
    return other is LunarDate &&
        other.year == year &&
        other.month == month &&
        other.day == day &&
        other.isLeap == isLeap;
  }

  @override
  int get hashCode => Object.hash(year, month, day, isLeap);

  @override
  String toString() => fullStr;
}

class SolarDate {
  const SolarDate({
    required this.year,
    required this.month,
    required this.day,
  });

  final int year;
  final int month;
  final int day;

  @override
  bool operator ==(Object other) {
    return other is SolarDate &&
        other.year == year &&
        other.month == month &&
        other.day == day;
  }

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

class LunarCalendar {
  const LunarCalendar._();

  static const List<int> lunarInfo = [
    0x04bd8, 0x04ae0, 0x0a570, 0x054d5, 0x0d260, 0x0d950, 0x16554, 0x056a0, 0x09ad0, 0x055d2,
    0x04ae0, 0x0a5b6, 0x0a4d0, 0x0d250, 0x1d255, 0x0b540, 0x0d6a0, 0x0ada2, 0x095b0, 0x14977,
    0x04970, 0x0a4b0, 0x0b4b5, 0x06a50, 0x06d40, 0x1ab54, 0x02b60, 0x09570, 0x052f2, 0x04970,
    0x06566, 0x0d4a0, 0x0ea50, 0x06e95, 0x05ad0, 0x02b60, 0x186e3, 0x092e0, 0x1c8d7, 0x0c950,
    0x0d4a0, 0x1d8a6, 0x0b550, 0x056a0, 0x1a5b4, 0x025d0, 0x092d0, 0x0d2b2, 0x0a950, 0x0b557,
    0x06ca0, 0x0b550, 0x15355, 0x04da0, 0x0a5b0, 0x14573, 0x052b0, 0x0a9a8, 0x0e950, 0x06aa0,
    0x0aea6, 0x0ab50, 0x04b60, 0x0aae4, 0x0a570, 0x05260, 0x0f263, 0x0d950, 0x05b57, 0x056a0,
    0x096d0, 0x04dd5, 0x04ad0, 0x0a4d0, 0x0d4d4, 0x0d250, 0x0d558, 0x0b540, 0x0b6a0, 0x195a6,
    0x095b0, 0x049b0, 0x0a974, 0x0a4b0, 0x0b27a, 0x06a50, 0x06d40, 0x0af46, 0x0ab60, 0x09570,
    0x04af5, 0x04970, 0x064b0, 0x074a3, 0x0ea50, 0x06b58, 0x055c0, 0x0ab60, 0x096d5, 0x092e0,
    0x0c960, 0x0d954, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7, 0x025d0, 0x092d0, 0x0cab5,
    0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0, 0x15176, 0x052b0, 0x0a930,
    0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0, 0x0d260, 0x0ea65, 0x0d530,
    0x05aa0, 0x076a3, 0x096d0, 0x04afb, 0x04ad0, 0x0a4d0, 0x1d0b6, 0x0d250, 0x0d520, 0x0dd45,
    0x0b5a0, 0x056d0, 0x055b2, 0x049b0, 0x0a577, 0x0a4b0, 0x0aa50, 0x1b255, 0x06d20, 0x0ada0,
    0x14b63, 0x09370, 0x14a38, 0x04970, 0x064b0, 0x168a6, 0x0ea50, 0x1a978, 0x16aa0, 0x0a6c0,
    0x0aa60, 0x16d63, 0x0d260, 0x0d950, 0x0d554, 0x0d4a0, 0x0da50, 0x07552, 0x056a0, 0x0abb7,
    0x025d0, 0x092d0, 0x0cab5, 0x0a950, 0x0b4a0, 0x0baa4, 0x0ad50, 0x055d9, 0x04ba0, 0x0a5b0,
    0x15176, 0x052b0, 0x0a930, 0x07954, 0x06aa0, 0x0ad50, 0x05b52, 0x04b60, 0x0a6e6, 0x0a4e0,
    0x0d260, 0x0ea65, 0x0d530, 0x05aa0, 0x076a3, 0x096d0, 0x04afb, 0x1a4bb, 0x0a4d0, 0x0d0b0,
    0x0d250,
  ];

  static const List<String> gan = [
    '甲', '乙', '丙', '丁', '戊', '己', '庚', '辛', '壬', '癸',
  ];
  static const List<String> zhi = [
    '子', '丑', '寅', '卯', '辰', '巳', '午', '未', '申', '酉', '戌', '亥',
  ];
  static const List<String> months = [
    '正', '二', '三', '四', '五', '六', '七', '八', '九', '十', '冬', '腊',
  ];
  static const List<String> days = [
    '初一', '初二', '初三', '初四', '初五', '初六', '初七', '初八', '初九', '初十',
    '十一', '十二', '十三', '十四', '十五', '十六', '十七', '十八', '十九', '二十',
    '廿一', '廿二', '廿三', '廿四', '廿五', '廿六', '廿七', '廿八', '廿九', '三十',
  ];

  static int leapMonth(int year) {
    if (year < 1900 || year > 2100) return 0;
    return lunarInfo[year - 1900] & 0xf;
  }

  static int leapDays(int year) {
    if (leapMonth(year) != 0) {
      return (lunarInfo[year - 1900] & 0x10000) != 0 ? 30 : 29;
    }
    return 0;
  }

  static int monthDays(int year, int month) {
    if (year < 1900 || year > 2100 || month < 1 || month > 12) return 0;
    return (lunarInfo[year - 1900] & (0x10000 >> month)) != 0 ? 30 : 29;
  }

  static int lunarYearDays(int year) {
    var sum = 348;
    for (var i = 0x8000; i > 0x8; i >>= 1) {
      sum += (lunarInfo[year - 1900] & i) != 0 ? 1 : 0;
    }
    return sum + leapDays(year);
  }

  static LunarDate? solar2lunar(int year, int month, int day) {
    if (year < 1900 || year > 2100) return null;

    final baseMs = DateTime.utc(1900, 1, 31).millisecondsSinceEpoch;
    final objMs = DateTime.utc(year, month, day).millisecondsSinceEpoch;
    var offset = ((objMs - baseMs) / 86400000).round();

    var temp = 0;
    var lunarYear = 1900;
    for (lunarYear = 1900; lunarYear < 2101 && offset > 0; lunarYear++) {
      temp = lunarYearDays(lunarYear);
      offset -= temp;
    }

    if (offset < 0) {
      offset += temp;
      lunarYear--;
    }

    var lunarMonth = 1;
    final leap = leapMonth(lunarYear);
    var isLeap = false;

    for (lunarMonth = 1; lunarMonth < 13 && offset > 0; lunarMonth++) {
      if (leap > 0 && lunarMonth == (leap + 1) && !isLeap) {
        --lunarMonth;
        isLeap = true;
        temp = leapDays(lunarYear);
      } else {
        temp = monthDays(lunarYear, lunarMonth);
      }

      if (isLeap && lunarMonth == (leap + 1)) isLeap = false;
      offset -= temp;
    }

    if (offset == 0 && leap > 0 && lunarMonth == leap + 1) {
      if (isLeap) {
        isLeap = false;
      } else {
        isLeap = true;
        --lunarMonth;
      }
    }

    if (offset < 0) {
      offset += temp;
      --lunarMonth;
    }

    final lunarDay = offset + 1;
    if (lunarYear < 1900 || lunarYear > 2100) return null;
    if (lunarMonth < 1 || lunarMonth > 12) return null;
    if (lunarDay < 1 || lunarDay > 30) return null;

    final ganIndex = (lunarYear - 4) % 10;
    final zhiIndex = (lunarYear - 4) % 12;
    final yearStr = '${gan[ganIndex]}${zhi[zhiIndex]}年';
    final monthStr = '${isLeap ? '闰' : ''}${months[lunarMonth - 1]}月';
    final dayStr = days[lunarDay - 1];

    return LunarDate(
      year: lunarYear,
      month: lunarMonth,
      day: lunarDay,
      isLeap: isLeap,
      yearStr: yearStr,
      monthStr: monthStr,
      dayStr: dayStr,
      fullStr: '$yearStr$monthStr$dayStr',
    );
  }

  static SolarDate? lunar2solar({
    required int year,
    required int month,
    required int day,
    bool isLeap = false,
  }) {
    if (year < 1900 || year > 2100) return null;
    if (month < 1 || month > 12 || day < 1 || day > 30) return null;
    final maxDay = isLeap ? leapDays(year) : monthDays(year, month);
    if (isLeap && leapMonth(year) != month) return null;
    if (day > maxDay) return null;

    // 累加 1900-01-31 起的精确天数，O(years) 直接换算，比三重循环快两个数量级。
    var offset = 0;
    for (var y = 1900; y < year; y++) {
      offset += lunarYearDays(y);
    }
    final leap = leapMonth(year);
    for (var m = 1; m < month; m++) {
      offset += monthDays(year, m);
      if (leap == m) {
        offset += leapDays(year);
      }
    }
    if (isLeap) {
      offset += monthDays(year, month);
    }
    offset += day - 1;

    final target = DateTime.utc(1900, 1, 31).add(Duration(days: offset));
    return SolarDate(
      year: target.year,
      month: target.month,
      day: target.day,
    );
  }

  static LunarDate? addLunarPeriod(
    LunarDate lunar,
    int periodValue,
    String periodUnit,
  ) {
    var year = lunar.year;
    var month = lunar.month;
    var day = lunar.day;
    var isLeap = lunar.isLeap;

    if (periodUnit == 'year') {
      year += periodValue;
      final leap = leapMonth(year);
      isLeap = isLeap && leap == month;
    } else if (periodUnit == 'month') {
      final totalMonths = (year - 1900) * 12 + (month - 1) + periodValue;
      year = (totalMonths ~/ 12) + 1900;
      month = (totalMonths % 12) + 1;
      final leap = leapMonth(year);
      isLeap = isLeap && leap == month;
    } else if (periodUnit == 'day') {
      final solar = lunar2solar(
        year: lunar.year,
        month: lunar.month,
        day: lunar.day,
        isLeap: lunar.isLeap,
      );
      if (solar == null) return null;
      final next = DateTime.utc(solar.year, solar.month, solar.day)
          .add(Duration(days: periodValue));
      return solar2lunar(next.year, next.month, next.day);
    }

    if (year < 1900 || year > 2100) return null;
    final maxDay = isLeap ? leapDays(year) : monthDays(year, month);
    var targetDay = day < maxDay ? day : maxDay;
    while (targetDay > 0) {
      final solar = lunar2solar(
        year: year,
        month: month,
        day: targetDay,
        isLeap: isLeap,
      );
      if (solar != null) {
        return solar2lunar(solar.year, solar.month, solar.day);
      }
      targetDay--;
    }
    return null;
  }
}
