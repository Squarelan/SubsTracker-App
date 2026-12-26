import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/features/settings/channel_descriptors.dart';
import 'package:substracker_app/features/settings/channel_detail_screen.dart';
import 'package:substracker_app/features/settings/channels_list_screen.dart';
import 'package:substracker_app/features/settings/widgets/channel_field.dart';

void main() {
  test('all 11 channels and 32 fields match contract', () {
    expect(notificationChannelDescriptors.length, 11);
    final totalFields = notificationChannelDescriptors
        .fold<int>(0, (sum, d) => sum + d.fields.length);
    expect(totalFields, 32);
    expect(allBackendSecretFields.length, 14);
  });

  test('3-state secret payload omits blank, replaces value, clears explicitly', () {
    final bark = findChannelDescriptor('bark')!;

    final blankSave = buildChannelSavePayload(
      descriptor: bark,
      textValues: {'BARK_SERVER': 'https://api.day.app', 'BARK_DEVICE_KEY': ''},
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
      clearedSecrets: const {},
    );
    expect(blankSave.containsKey('BARK_DEVICE_KEY'), isFalse);
    expect(blankSave.containsKey('CLEAR_SECRET_FIELDS'), isFalse);

    final replaceSave = buildChannelSavePayload(
      descriptor: bark,
      textValues: {
        'BARK_SERVER': 'https://api.day.app',
        'BARK_DEVICE_KEY': 'new-key',
      },
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
      clearedSecrets: {'BARK_DEVICE_KEY'},
    );
    expect(replaceSave['BARK_DEVICE_KEY'], 'new-key');
    expect(replaceSave.containsKey('CLEAR_SECRET_FIELDS'), isFalse);

    final clearSave = buildChannelSavePayload(
      descriptor: bark,
      textValues: {'BARK_SERVER': 'https://api.day.app', 'BARK_DEVICE_KEY': ''},
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
      clearedSecrets: {'BARK_DEVICE_KEY'},
    );
    expect(clearSave.containsKey('BARK_DEVICE_KEY'), isFalse);
    expect(clearSave['CLEAR_SECRET_FIELDS'], ['BARK_DEVICE_KEY']);

    final testOverrides = buildChannelTestOverrides(
      descriptor: bark,
      textValues: {'BARK_SERVER': 'https://api.day.app', 'BARK_DEVICE_KEY': ''},
      boolValues: {'BARK_IS_ARCHIVE': false, 'BARK_DEEPLINK_ENABLED': true},
      selectValues: const {},
    );
    expect(testOverrides.containsKey('CLEAR_SECRET_FIELDS'), isFalse);
  });

  test('toggleChannelIdPreservingUnknown preserves unknown server channel ids', () {
    final result = toggleChannelIdPreservingUnknown(
      ['bark', 'future_channel_x'],
      'bark',
      false,
    );
    expect(result, ['future_channel_x']);
    expect(
      toggleChannelIdPreservingUnknown(result, 'telegram', true),
      ['future_channel_x', 'telegram'],
    );
  });

  test('validateWebhookHeadersJson reports syntax error without echoing secret', () {
    const secretValue = 'super-secret-bearer-token-999';
    final err = validateWebhookHeadersJson('{"Authorization": "$secretValue"');
    expect(err, isNotNull);
    expect(err!.contains(secretValue), isFalse);
    expect(validateWebhookHeadersJson('{"X-Test": "ok"}'), isNull);
    expect(validateWebhookHeadersJson('["not-an-object"]'), isNotNull);
  });
}
