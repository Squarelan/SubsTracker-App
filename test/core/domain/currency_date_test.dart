import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/currency_format.dart';
import 'package:substracker_app/core/domain/date_utils.dart';

void main() {
  group('currency_format', () {
    test('formats all 9 supported currencies with exact symbols', () {
      expect(getCurrencySymbol('CNY'), '¥');
      expect(getCurrencySymbol('USD'), '\$');
      expect(getCurrencySymbol('HKD'), 'HK\$');
      expect(getCurrencySymbol('TWD'), 'NT\$');
      expect(getCurrencySymbol('JPY'), 'JP¥');
      expect(getCurrencySymbol('EUR'), '€');
      expect(getCurrencySymbol('GBP'), '£');
      expect(getCurrencySymbol('KRW'), '₩');
      expect(getCurrencySymbol('TRY'), '₺');
      expect(getCurrencySymbol('SGD'), 'SGD ');

      expect(formatAmount(123.45, currency: 'USD'), '\$123.45');
      expect(formatAmount(1000, currency: 'JPY', withDecimal: false), 'JP¥1000');
      expect(formatAmount(null, currency: 'CNY'), '');
    });
  });

  group('date_utils', () {
    setUpAll(() {
      ensureTimeZonesInitialized();
    });

    test('computes calendar day difference accurately across timezones', () {
      // 2026-12-26 20:00 UTC = 2026-12-27 04:00 Asia/Shanghai
      final a = DateTime.utc(2026, 12, 26, 20, 0);
      final b = DateTime.utc(2026, 12, 27, 2, 0);

      expect(daysBetweenInTimezone(a, b, 'UTC'), 1);
      expect(daysBetweenInTimezone(a, b, 'Asia/Shanghai'), 0);
      expect(formatDateInTimezone(a, 'Asia/Shanghai'), '2026-12-27');
      expect(formatDateInTimezone(a, 'UTC'), '2026-12-26');
    });

    test('formats countdown labels cleanly', () {
      expect(formatExpiryCountdown(-3), '已逾期 3 天');
      expect(formatExpiryCountdown(0), '今天到期');
      expect(formatExpiryCountdown(1), '明天到期');
      expect(formatExpiryCountdown(5), '剩余 5 天');
    });
  });
}
