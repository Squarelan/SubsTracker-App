import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/date_utils.dart';
import 'package:substracker_app/core/domain/schedule_preview.dart';

void main() {
  setUpAll(ensureTimeZonesInitialized);

  group('computeNextSchedulePreview', () {
    test('returns next HH:mm today when available', () {
      // 2026-12-27 02:30 UTC = 10:30 Asia/Shanghai
      final nowUtc = DateTime.utc(2026, 12, 27, 2, 30);
      expect(
        computeNextSchedulePreview(['08:00', '16:30', '21:01'], 'Asia/Shanghai', nowUtc),
        '今天 16:30',
      );
    });

    test('rolls over to tomorrow when all slots passed', () {
      final nowUtc = DateTime.utc(2026, 12, 27, 14, 0); // 22:00 CST
      expect(
        computeNextSchedulePreview(['08:00', '16:30', '21:01'], 'Asia/Shanghai', nowUtc),
        '明天 08:00',
      );
    });

    test('supports legacy hour-only strings and empty/wildcard', () {
      final nowUtc = DateTime.utc(2026, 12, 27, 2, 30); // 10:30 CST
      expect(
        computeNextSchedulePreview(['9', '15'], 'Asia/Shanghai', nowUtc),
        '今天 15:00',
      );
      expect(
        computeNextSchedulePreview(const [], 'Asia/Shanghai', nowUtc),
        '今天 11:00（每整点）',
      );
      expect(
        computeNextSchedulePreview(const ['*'], 'Asia/Shanghai', DateTime.utc(2026, 12, 27, 15, 30)),
        '明天 00:00（每整点）',
      );
    });
  });

  group('generateSecureToken', () {
    test('generates unique hex tokens of expected length', () {
      final a = generateSecureToken(byteLength: 32);
      final b = generateSecureToken(byteLength: 32);
      expect(a.length, 64);
      expect(b.length, 64);
      expect(a, isNot(b));
      expect(RegExp(r'^[0-9a-f]+$').hasMatch(a), isTrue);
    });
  });

  group('validateBackupJson', () {
    test('accepts valid substracker-backup JSON', () {
      final raw = jsonEncode({
        'format': 'substracker-backup',
        'version': 1,
        'config': {'TIMEZONE': 'Asia/Shanghai'},
        'categories': ['云服务', 'AI'],
        'subscriptions': [
          {'id': 's1', 'name': 'iCloud+'},
        ],
        'reminderRules': {
          's1': [
            {'type': 'on_expiry'},
          ],
        },
      });
      final res = validateBackupJson(raw);
      expect(res.ok, isTrue);
      expect(res.subscriptionCount, 1);
      expect(res.ruleCount, 1);
      expect(res.categoryCount, 2);
      expect(res.hasConfig, isTrue);
    });

    test('rejects invalid format, missing subscriptions, and bad JSON', () {
      expect(validateBackupJson('not json').ok, isFalse);
      expect(validateBackupJson('[]').ok, isFalse);
      expect(
        validateBackupJson(jsonEncode({'format': 'other', 'subscriptions': []})).ok,
        isFalse,
      );
      expect(
        validateBackupJson(jsonEncode({'format': 'substracker-backup'})).ok,
        isFalse,
      );
    });

    test('rejects oversized backup over 5MB', () {
      final huge = '{"format":"substracker-backup","subscriptions":[],"pad":"${'a' * (5 * 1024 * 1024)}"}';
      expect(validateBackupJson(huge).ok, isFalse);
    });
  });
}
