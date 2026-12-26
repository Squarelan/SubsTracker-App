import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/lunar.dart';

void main() {
  group('LunarCalendar', () {
    test('converts known solar dates to lunar accurately', () {
      // 2026 春节：公历 2026-02-17 = 丙午年正月初一
      final sf2026 = LunarCalendar.solar2lunar(2026, 2, 17);
      expect(sf2026, isNotNull);
      expect(sf2026!.year, 2026);
      expect(sf2026.month, 1);
      expect(sf2026.day, 1);
      expect(sf2026.isLeap, isFalse);
      expect(sf2026.fullStr, '丙午年正月初一');

      // 2025 闰六月：公历 2025-07-25 = 乙巳年闰六月初一
      final leap2025 = LunarCalendar.solar2lunar(2025, 7, 25);
      expect(leap2025, isNotNull);
      expect(leap2025!.year, 2025);
      expect(leap2025.month, 6);
      expect(leap2025.day, 1);
      expect(leap2025.isLeap, isTrue);
      expect(leap2025.monthStr, '闰六月');
    });

    test('round-trips lunar2solar and solar2lunar including leap month', () {
      final dates = [
        const SolarDate(year: 2024, month: 2, day: 10),
        const SolarDate(year: 2025, month: 7, day: 25),
        const SolarDate(year: 2025, month: 8, day: 10),
        const SolarDate(year: 2026, month: 12, day: 27),
      ];
      for (final d in dates) {
        final l = LunarCalendar.solar2lunar(d.year, d.month, d.day);
        expect(l, isNotNull);
        final back = LunarCalendar.lunar2solar(
          year: l!.year,
          month: l.month,
          day: l.day,
          isLeap: l.isLeap,
        );
        expect(back, d);
      }
    });

    test('returns null outside 1900-2100 bounds', () {
      expect(LunarCalendar.solar2lunar(1899, 12, 31), isNull);
      expect(LunarCalendar.solar2lunar(2101, 1, 1), isNull);
    });

    test('addLunarPeriod handles year, month, and day', () {
      final base = LunarCalendar.solar2lunar(2026, 2, 17)!;
      final plusYear = LunarCalendar.addLunarPeriod(base, 1, 'year');
      expect(plusYear?.year, 2027);
      expect(plusYear?.month, 1);
      expect(plusYear?.day, 1);

      final plusMonth = LunarCalendar.addLunarPeriod(base, 1, 'month');
      expect(plusMonth?.year, 2026);
      expect(plusMonth?.month, 2);
      expect(plusMonth?.day, 1);

      final plusDays = LunarCalendar.addLunarPeriod(base, 30, 'day');
      expect(plusDays, isNotNull);
      final solarBack = LunarCalendar.lunar2solar(
        year: plusDays!.year,
        month: plusDays.month,
        day: plusDays.day,
        isLeap: plusDays.isLeap,
      );
      expect(solarBack, const SolarDate(year: 2026, month: 3, day: 19));
    });
  });
}
