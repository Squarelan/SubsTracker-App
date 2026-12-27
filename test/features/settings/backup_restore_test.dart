import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/features/settings/backup_preflight.dart';

void main() {
  test('preflightBackupBytes accepts valid backup and binds to serverId', () {
    final bytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format': 'substracker-backup',
          'subscriptions': [
            {'id': 's1', 'name': 'Demo'},
          ],
          'reminderRules': {
            's1': [
              {'id': 'r1'},
            ],
          },
          'categories': ['cloud'],
        }),
      ),
    );
    final res = preflightBackupBytes(
      bytes: bytes,
      fileName: 'ok.json',
      serverId: 'srv-a',
      serverName: 'Instance A',
    );
    expect(res.ok, isTrue);
    expect(res.subscriptionCount, 1);
    expect(res.ruleCount, 1);
    expect(res.categoryCount, 1);
    expect(res.isValidFor('srv-a'), isTrue);
    expect(res.isValidFor('srv-b'), isFalse);
  });

  test('preflightBackupBytes rejects files larger than 5MB before decoding JSON',
      () {
    final big = Uint8List(5 * 1024 * 1024 + 1);
    final res = preflightBackupBytes(
      bytes: big,
      fileName: 'too-big.json',
      serverId: 'srv-a',
      serverName: 'Instance A',
    );
    expect(res.ok, isFalse);
    expect(res.error, contains('5MB'));
  });

  test('preflightBackupBytes rejects corrupt JSON cleanly', () {
    final bad = Uint8List.fromList(utf8.encode('{bad json'));
    final res = preflightBackupBytes(
      bytes: bad,
      fileName: 'bad.json',
      serverId: 'srv-a',
      serverName: 'Instance A',
    );
    expect(res.ok, isFalse);
    expect(res.error, isNotNull);
  });
}
