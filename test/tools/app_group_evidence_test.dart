import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/check_release_artifacts.dart' as checker;

Uint8List _minimalStoredZip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var offset = 0;
  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final data = entry.value;
    final local = ByteData(30)
      ..setUint32(0, 0x04034b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint32(18, data.length, Endian.little)
      ..setUint32(22, data.length, Endian.little)
      ..setUint16(26, nameBytes.length, Endian.little);
    out.add(local.buffer.asUint8List());
    out.add(nameBytes);
    out.add(data);

    final cd = ByteData(46)
      ..setUint32(0, 0x02014b50, Endian.little)
      ..setUint16(4, 20, Endian.little)
      ..setUint16(6, 20, Endian.little)
      ..setUint32(20, data.length, Endian.little)
      ..setUint32(24, data.length, Endian.little)
      ..setUint16(28, nameBytes.length, Endian.little)
      ..setUint32(42, offset, Endian.little);
    central.add(cd.buffer.asUint8List());
    central.add(nameBytes);
    offset += 30 + nameBytes.length + data.length;
  }
  final cdBytes = central.toBytes();
  final eocd = ByteData(22)
    ..setUint32(0, 0x06054b50, Endian.little)
    ..setUint16(8, files.length, Endian.little)
    ..setUint16(10, files.length, Endian.little)
    ..setUint32(12, cdBytes.length, Endian.little)
    ..setUint32(16, offset, Endian.little);
  out.add(cdBytes);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}

String _infoPlist({
  required String bundleId,
  required String version,
  required String build,
  bool main = false,
}) {
  final extra = main
      ? '''
  <key>CFBundleURLTypes</key>
  <array><dict><key>CFBundleURLSchemes</key><array><string>substracker</string></array></dict></array>
  <key>BGTaskSchedulerPermittedIdentifiers</key>
  <array><string>$bundleId.refresh</string></array>'''
      : '';
  return '''<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$bundleId</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build</string>
  $extra
</dict></plist>''';
}

void main() {
  const expectedGroup = 'group.dev.sqdevs.substracker';

  group('signed App Group entitlement validation', () {
    test('rejects missing main or widget entitlement evidence', () {
      final errors = <String>[];
      checker.validateSignedAppGroupEntitlements(
        fileName: 'fixture.ipa',
        evidence: const checker.IosEntitlementEvidence(
          mainGroups: null,
          widgetGroups: null,
          source: 'codesign entitlements',
        ),
        expectedAppGroup: expectedGroup,
        errors: errors,
      );
      expect(errors.length, 2);
      expect(errors.any((e) => e.contains('main app')), isTrue);
      expect(errors.any((e) => e.contains('widget extension')), isTrue);

      final emptyErrors = <String>[];
      checker.validateSignedAppGroupEntitlements(
        fileName: 'fixture.ipa',
        evidence: const checker.IosEntitlementEvidence(
          mainGroups: [],
          widgetGroups: [expectedGroup],
          source: 'codesign entitlements',
        ),
        expectedAppGroup: expectedGroup,
        errors: emptyErrors,
      );
      expect(emptyErrors.any((e) => e.contains('main app')), isTrue);
    });

    test('rejects host and widget App Group mismatch', () {
      final errors = <String>[];
      checker.validateSignedAppGroupEntitlements(
        fileName: 'fixture.ipa',
        evidence: const checker.IosEntitlementEvidence(
          mainGroups: [expectedGroup],
          widgetGroups: ['group.other.mismatch'],
          source: 'codesign entitlements',
        ),
        expectedAppGroup: expectedGroup,
        errors: errors,
      );
      expect(errors.any((e) => e.contains('mismatch')), isTrue);
      expect(errors.any((e) => e.contains('widget extension')), isTrue);
    });

    test('rejects wrong expected App Group', () {
      final errors = <String>[];
      checker.validateSignedAppGroupEntitlements(
        fileName: 'fixture.ipa',
        evidence: const checker.IosEntitlementEvidence(
          mainGroups: [expectedGroup],
          widgetGroups: [expectedGroup],
          source: 'codesign entitlements',
        ),
        expectedAppGroup: 'group.invalid.expected',
        errors: errors,
      );
      expect(errors.any((e) => e.contains('group.invalid.expected')), isTrue);
    });

    test('accepts matching host and widget App Group', () {
      final errors = <String>[];
      checker.validateSignedAppGroupEntitlements(
        fileName: 'fixture.ipa',
        evidence: const checker.IosEntitlementEvidence(
          mainGroups: [expectedGroup],
          widgetGroups: [expectedGroup],
          source: 'codesign entitlements',
        ),
        expectedAppGroup: expectedGroup,
        errors: errors,
      );
      expect(errors, isEmpty);
    });
  });

  test('unsigned IPA rejects wrong expected App Group using real project entitlements', () async {
    final dir = Directory.systemTemp.createTempSync('ipa_app_group_unsigned_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final ipa = File('${dir.path}${Platform.pathSeparator}unsigned.ipa')
      ..writeAsBytesSync(
        _minimalStoredZip({
          'Payload/Runner.app/Info.plist': utf8.encode(
            _infoPlist(
              bundleId: 'dev.sqdevs.substracker',
              version: '1.1.0',
              build: '2002',
              main: true,
            ),
          ),
          'Payload/Runner.app/PlugIns/SubsTrackerWidgetExtension.appex/Info.plist':
              utf8.encode(
            _infoPlist(
              bundleId: 'dev.sqdevs.substracker.widget',
              version: '1.1.0',
              build: '2002',
            ),
          ),
        }),
      );

    final optsWrong = checker.parseCliArgs([
      '--ipa-signing-mode',
      'unsigned',
      '--ios-project-root',
      Directory.current.path,
      '--expect-ios-bundle-id',
      'dev.sqdevs.substracker',
      '--expect-ios-app-group',
      'group.invalid.expected',
      '--expect-version',
      '1.1.0',
      '--expect-version-code',
      '2002',
    ]).options!;
    final wrongErrors = <String>[];
    await checker.verifyIpas([ipa], options: optsWrong, errors: wrongErrors);
    expect(wrongErrors.any((e) => e.contains('group.invalid.expected')), isTrue);
  });

  test('signed IPA mode fails loudly when codesign is unavailable', () async {
    if (Platform.isMacOS) return;
    final dir = Directory.systemTemp.createTempSync('ipa_app_group_signed_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final ipa = File('${dir.path}${Platform.pathSeparator}signed.ipa')
      ..writeAsBytesSync(
        _minimalStoredZip({
          'Payload/Runner.app/Info.plist': utf8.encode(
            _infoPlist(
              bundleId: 'dev.sqdevs.substracker',
              version: '1.1.0',
              build: '2002',
              main: true,
            ),
          ),
          'Payload/Runner.app/PlugIns/SubsTrackerWidgetExtension.appex/Info.plist':
              utf8.encode(
            _infoPlist(
              bundleId: 'dev.sqdevs.substracker.widget',
              version: '1.1.0',
              build: '2002',
            ),
          ),
        }),
      );
    final opts = checker.parseCliArgs([
      '--ipa-signing-mode',
      'signed',
      '--expect-ios-bundle-id',
      'dev.sqdevs.substracker',
      '--expect-ios-app-group',
      expectedGroup,
      '--expect-version',
      '1.1.0',
      '--expect-version-code',
      '2002',
    ]).options!;
    final errors = <String>[];
    await checker.verifyIpas([ipa], options: opts, errors: errors);
    expect(errors.any((e) => e.contains('codesign is unavailable')), isTrue);
  });
}
