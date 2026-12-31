import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/subscription_icon.dart';

void main() {
  test('frozen icon catalog v1 SHA-256 and counts match contract', () {
    final catalogBytes = File(
      'contracts/subscription-icons/v1/icon-catalog.v1.json',
    ).readAsBytesSync();
    final digest = sha256.convert(catalogBytes).toString().toUpperCase();
    expect(
      digest,
      'BC8979202B78703328C6734A8B595A546DE3360665B76BD1BB2403D5F479ECE6',
    );

    final catalog = jsonDecode(utf8.decode(catalogBytes)) as Map<String, dynamic>;
    final colors = (catalog['colors'] as List).cast<Map<String, dynamic>>();
    final symbols = (catalog['symbols'] as List).cast<Map<String, dynamic>>();
    final rules = (catalog['rules'] as List).cast<Map<String, dynamic>>();

    expect(kSubscriptionIconColors.length, 10);
    expect(kSubscriptionIconColors.map((c) => c.id).toList(),
        colors.map((c) => c['id']).toList());
    expect(kSubscriptionIconSymbols.length, 36);
    expect(kSubscriptionIconSymbols.map((s) => s.id).toList(),
        symbols.map((s) => s['id']).toList());
    expect(kSubscriptionIconRules.length, rules.length);
  });

  test('passes all 24 shared contract vectors in icon-cases.json', () {
    final raw = File('contracts/subscription-icons/v1/icon-cases.json')
        .readAsStringSync();
    final cases = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    expect(cases.length, 24);

    for (final c in cases) {
      final name = c['name'] as String;
      final choice = c['choice'] as Map<String, dynamic>;
      final expectedValid = c['valid'] == true;
      final validation = validateSubscriptionIconPreference(choice);
      expect(
        validation.valid,
        expectedValid,
        reason: 'validation mismatch for vector "$name": ${validation.error}',
      );

      if (expectedValid) {
        final fields = ((c['fields'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        final expected = c['expected'] as Map<String, dynamic>;
        final resolved = resolveSubscriptionIcon(
          fields: fields,
          choice: validation.preference,
        );
        expect(resolved.mode, expected['mode'], reason: 'mode for "$name"');
        expect(resolved.value, expected['value'], reason: 'value for "$name"');
        expect(resolved.color, expected['color'], reason: 'color for "$name"');
      }
    }
  });

  test('handles HTML injection, leading VS16, trailing ZWJ, and v2 downgrade', () {
    expect(validateSubscriptionIconCharacter('<'), isNotNull);
    expect(validateSubscriptionIconCharacter('>'), isNotNull);
    expect(validateSubscriptionIconCharacter('\uFE0F'), isNotNull);
    expect(validateSubscriptionIconCharacter('a\u200D'), isNotNull);

    final v2 = SubscriptionIconPreference.tryParseLenient({
      'v': 2,
      'mode': 'future_kind',
      'value': 'xyz',
      'color': 'teal',
    });
    expect(v2, isNotNull);
    final resolved = resolveSubscriptionIcon(
      fields: const ['Netflix'],
      choice: v2,
    );
    expect(resolved.mode, 'symbol');
    expect(resolved.value, 'play');
    expect(resolved.color, 'teal');
  });
}
