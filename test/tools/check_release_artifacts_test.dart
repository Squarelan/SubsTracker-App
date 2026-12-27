import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/check_release_artifacts.dart' as checker;

Uint8List _buildMinimalZip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var offset = 0;

  for (final entry in files.entries) {
    final nameBytes = utf8.encode(entry.key);
    final data = entry.value;

    final local = ByteData(30);
    local.setUint32(0, 0x04034b50, Endian.little);
    local.setUint16(4, 20, Endian.little);
    local.setUint16(8, 0, Endian.little); // stored
    local.setUint32(18, data.length, Endian.little);
    local.setUint32(22, data.length, Endian.little);
    local.setUint16(26, nameBytes.length, Endian.little);
    out.add(local.buffer.asUint8List());
    out.add(nameBytes);
    out.add(data);

    final cd = ByteData(46);
    cd.setUint32(0, 0x02014b50, Endian.little);
    cd.setUint16(4, 20, Endian.little);
    cd.setUint16(6, 20, Endian.little);
    cd.setUint16(10, 0, Endian.little);
    cd.setUint32(20, data.length, Endian.little);
    cd.setUint32(24, data.length, Endian.little);
    cd.setUint16(28, nameBytes.length, Endian.little);
    cd.setUint32(42, offset, Endian.little);
    central.add(cd.buffer.asUint8List());
    central.add(nameBytes);

    offset += 30 + nameBytes.length + data.length;
  }

  final cdBytes = central.toBytes();
  final eocd = ByteData(22);
  eocd.setUint32(0, 0x06054b50, Endian.little);
  eocd.setUint16(8, files.length, Endian.little);
  eocd.setUint16(10, files.length, Endian.little);
  eocd.setUint32(12, cdBytes.length, Endian.little);
  eocd.setUint32(16, offset, Endian.little);

  out.add(cdBytes);
  out.add(eocd.buffer.asUint8List());
  return out.toBytes();
}

String _plist({
  required String bundleId,
  required String version,
  required String build,
  bool includeSchemeAndBg = false,
}) {
  final extra = includeSchemeAndBg
      ? '''
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLSchemes</key>
      <array><string>substracker</string></array>
    </dict>
  </array>
  <key>BGTaskSchedulerPermittedIdentifiers</key>
  <array><string>$bundleId.refresh</string></array>'''
      : '';
  return '''<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>$bundleId</string>
  <key>CFBundleShortVersionString</key>
  <string>$version</string>
  <key>CFBundleVersion</key>
  <string>$build</string>
  $extra
</dict>
</plist>''';
}

void main() {
  test('standalone checksums preserve release filename case', () async {
    final dir = Directory.systemTemp.createTempSync('release-sums-');
    addTearDown(() => dir.deleteSync(recursive: true));
    const name = 'SubsTracker-v1.1.0-unsigned.ipa';
    const emptyHash =
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
    final ipa = File('${dir.path}/$name')..createSync();
    final sums = File('${dir.path}/SHA256SUMS.txt')
      ..writeAsStringSync('$emptyHash  $name\n');
    final errors = <String>[];
    Future<void> verify() => checker.verifyChecksumsFile(
      options: checker.CliOptions(checksumsPath: sums.path),
      targetApks: const [],
      targetIpas: const [],
      errors: errors,
    );
    await verify();
    expect(errors, isEmpty);
    ipa.writeAsStringSync('changed');
    await verify();
    expect(errors.single, startsWith('SHA-256 mismatch for $name:'));
  });

  test('CLI rejects unknown flags and invalid version codes', () {
    expect(checker.parseCliArgs(['--unknown-flag']).error, isNotNull);
    expect(checker.parseCliArgs(['--expect-version']).error, isNotNull);
    expect(checker.parseCliArgs(['--min-version-code', 'abc']).error, isNotNull);
    expect(checker.parseCliArgs(['--expect-cert-sha256', '1234']).error, isNotNull);
  });

  test('rejects v1.0.0 APK metadata (versionCode 2001 and 1) against 1.1.0 / min 2002', () {
    final opts = checker.parseCliArgs([
      '--expect-version',
      '1.1.0',
      '--min-version-code',
      '2002',
    ]).options!;

    final arm64Old = checker.parseAapt2BadgingAndList(
      badgingOutput:
          "package: name='dev.sqdevs.substracker' versionCode='2001' versionName='1.0.0'\nnative-code: 'arm64-v8a'\n",
      listOutput: 'lib/arm64-v8a/libapp.so\n',
    )!;
    final errors1 = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.0.0-arm64-v8a.apk',
      arm64Old,
      opts,
      errors1,
    );
    expect(errors1, isNotEmpty);
    expect(errors1.any((e) => e.contains('versionName')), isTrue);
    expect(errors1.any((e) => e.contains('versionCode')), isTrue);

    final universalOld = checker.parseAapt2BadgingAndList(
      badgingOutput:
          "package: name='dev.sqdevs.substracker' versionCode='1' versionName='1.0.0'\nnative-code: 'arm64-v8a' 'armeabi-v7a'\n",
      listOutput: 'lib/arm64-v8a/libapp.so\nlib/armeabi-v7a/libapp.so\n',
    )!;
    final errors2 = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.0.0-universal.apk',
      universalOld,
      opts,
      errors2,
    );
    expect(errors2.any((e) => e.contains('versionCode 1 < min 2002')), isTrue);
  });

  test('validates ABI contract, cert pin, debug disallow, and cert consistency', () {
    final opts = checker.parseCliArgs([
      '--expect-version',
      '1.1.0',
      '--expect-version-code',
      '2002',
      '--expect-cert-sha256',
      'aa' * 32,
      '--disallow-debug-signing',
    ]).options!;

    // Wrong ABI in arm64 package
    final badArm64 = checker.ApkMetadata(
      packageName: 'dev.sqdevs.substracker',
      versionCode: 2002,
      versionName: '1.1.0',
      nativeAbis: {'arm64-v8a', 'armeabi-v7a'},
    );
    final abiErrors = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.1.0-arm64-v8a.apk',
      badArm64,
      opts,
      abiErrors,
    );
    expect(abiErrors.any((e) => e.contains('only arm64-v8a')), isTrue);

    // Universal missing armeabi-v7a
    final badUni = checker.ApkMetadata(
      packageName: 'dev.sqdevs.substracker',
      versionCode: 2002,
      versionName: '1.1.0',
      nativeAbis: {'arm64-v8a'},
    );
    final uniErrors = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.1.0-universal.apk',
      badUni,
      opts,
      uniErrors,
    );
    expect(uniErrors.any((e) => e.contains('armeabi-v7a')), isTrue);

    // Debug cert rejected + cert pin mismatch rejected
    final certErrors = <String>[];
    checker.validateApkCertificate(
      'a.apk',
      checker.ApkCertInfo(sha256: 'bb' * 32, dn: 'CN=Android Debug,O=Android,C=US'),
      opts,
      {},
      certErrors,
    );
    expect(certErrors.any((e) => e.contains('Android Debug')), isTrue);
    expect(certErrors.any((e) => e.contains('!= expected')), isTrue);
  });

  test('arm64 ABI check inspects Flutter runtime libs rather than transitive AAR libs', () {
    final opts = checker.parseCliArgs([
      '--expect-version',
      '1.1.0',
      '--expect-version-code',
      '2002',
    ]).options!;

    final meta = checker.parseAapt2BadgingAndList(
      badgingOutput:
          "package: name='dev.sqdevs.substracker' versionCode='2002' versionName='1.1.0'\nnative-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'\n",
      listOutput: [
        'lib/arm64-v8a/libapp.so',
        'lib/arm64-v8a/libflutter.so',
        'lib/arm64-v8a/libdartjni.so',
        'lib/armeabi-v7a/libdartjni.so',
        'lib/x86_64/libdartjni.so',
      ].join('\n'),
    )!;
    final arm64Errors = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.1.0-arm64-v8a.apk',
      meta,
      opts,
      arm64Errors,
    );
    expect(arm64Errors, isEmpty);

    // Same lib list packaged as universal must fail because libapp/libflutter lack armeabi-v7a
    final uniErrors = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.1.0-universal.apk',
      meta,
      opts,
      uniErrors,
    );
    expect(uniErrors.any((e) => e.contains('armeabi-v7a')), isTrue);
  });

  test('missing aapt2/apksigner fails loudly rather than silently passing', () async {
    final dir = Directory.systemTemp.createTempSync('check_apk_missing_tool_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final apk = File('${dir.path}${Platform.pathSeparator}fake.apk')
      ..writeAsBytesSync([1, 2, 3]);
    final errors = <String>[];
    await checker.verifyApks(
      [apk],
      options: const checker.CliOptions(
        aapt2Path: 'Z:/nonexistent/aapt2.exe',
        apksignerPath: 'Z:/nonexistent/apksigner.bat',
      ),
      errors: errors,
    );
    expect(errors.any((e) => e.contains('aapt2')), isTrue);
  });

  test('IPA verification checks main app + widget extension identity and versions', () async {
    final dir = Directory.systemTemp.createTempSync('check_ipa_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final opts = checker.parseCliArgs([
      '--ipa-signing-mode',
      'unsigned',
      '--ios-project-root',
      Directory.current.path,
      '--expect-version',
      '1.1.0',
      '--expect-version-code',
      '2002',
      '--expect-ios-bundle-id',
      'dev.sqdevs.substracker',
      '--expect-ios-app-group',
      'group.dev.sqdevs.substracker',
    ]).options!;

    // Valid IPA
    final goodZip = _buildMinimalZip({
      'Payload/Runner.app/Info.plist': utf8.encode(
        _plist(
          bundleId: 'dev.sqdevs.substracker',
          version: '1.1.0',
          build: '2002',
          includeSchemeAndBg: true,
        ),
      ),
      'Payload/Runner.app/PlugIns/SubsTrackerWidgetExtension.appex/Info.plist':
          utf8.encode(
        _plist(
          bundleId: 'dev.sqdevs.substracker.widget',
          version: '1.1.0',
          build: '2002',
        ),
      ),
    });
    final goodIpa = File('${dir.path}${Platform.pathSeparator}good.ipa')
      ..writeAsBytesSync(goodZip);
    final goodErrors = <String>[];
    await checker.verifyIpas([goodIpa], options: opts, errors: goodErrors);
    expect(goodErrors, isEmpty);

    // Mismatched widget version
    final badZip = _buildMinimalZip({
      'Payload/Runner.app/Info.plist': utf8.encode(
        _plist(
          bundleId: 'dev.sqdevs.substracker',
          version: '1.1.0',
          build: '2002',
          includeSchemeAndBg: true,
        ),
      ),
      'Payload/Runner.app/PlugIns/SubsTrackerWidgetExtension.appex/Info.plist':
          utf8.encode(
        _plist(
          bundleId: 'dev.sqdevs.substracker.wrong',
          version: '1.0.0',
          build: '2001',
        ),
      ),
    });
    final badIpa = File('${dir.path}${Platform.pathSeparator}bad.ipa')
      ..writeAsBytesSync(badZip);
    final badErrors = <String>[];
    await checker.verifyIpas([badIpa], options: opts, errors: badErrors);
    expect(badErrors.any((e) => e.contains('widget CFBundleIdentifier')), isTrue);
    expect(badErrors.any((e) => e.contains('version mismatch')), isTrue);
    expect(badErrors.any((e) => e.contains('build mismatch')), isTrue);
  });

  test('require-cert-pin rejects missing trusted fingerprint and previous-version-code enforces strict increment', () {
    final pinOpts = checker.parseCliArgs([
      '--require-cert-pin',
      '--expect-version',
      '1.1.0',
      '--previous-version-code',
      '2002',
    ]).options!;
    expect(pinOpts.requireCertPin, isTrue);
    expect(pinOpts.expectCertSha256, isNull);

    // Equal (duplicate) versionCode must be rejected
    final dupErrors = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.1.0-arm64-v8a.apk',
      const checker.ApkMetadata(
        packageName: 'dev.sqdevs.substracker',
        versionCode: 2002,
        versionName: '1.1.0',
        nativeAbis: {'arm64-v8a'},
      ),
      pinOpts,
      dupErrors,
    );
    expect(dupErrors.any((e) => e.contains('strictly greater than previous release 2002')), isTrue);

    // Rollback versionCode must be rejected
    final rollbackErrors = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.1.0-arm64-v8a.apk',
      const checker.ApkMetadata(
        packageName: 'dev.sqdevs.substracker',
        versionCode: 2001,
        versionName: '1.1.0',
        nativeAbis: {'arm64-v8a'},
      ),
      pinOpts,
      rollbackErrors,
    );
    expect(rollbackErrors.any((e) => e.contains('strictly greater than previous release 2002')), isTrue);

    // Strictly higher versionCode passes
    final okErrors = <String>[];
    checker.validateApkMetadata(
      'SubsTracker-v1.1.0-arm64-v8a.apk',
      const checker.ApkMetadata(
        packageName: 'dev.sqdevs.substracker',
        versionCode: 2003,
        versionName: '1.1.0',
        nativeAbis: {'arm64-v8a'},
      ),
      pinOpts,
      okErrors,
    );
    expect(okErrors, isEmpty);
  });

  test('resolvePreviousVersionCode rejects non-integers strictly and picks max when valid', () {
    for (final bad in ['abc', '-1', '0', '2002.5', '2002 ', ' 2002']) {
      final res = checker.resolvePreviousVersionCode(
        baselineVersionCode: 2001,
        envLastReleaseVersionCode: bad,
      );
      expect(res.value, isNull, reason: 'should reject "$bad"');
      expect(res.error, isNotNull, reason: 'should report error for "$bad"');
    }

    expect(
      checker.resolvePreviousVersionCode(
        baselineVersionCode: 2001,
        envLastReleaseVersionCode: '',
      ).value,
      2001,
    );
    expect(
      checker.resolvePreviousVersionCode(
        baselineVersionCode: 2001,
        envLastReleaseVersionCode: '2000',
      ).value,
      2001,
    );
    expect(
      checker.resolvePreviousVersionCode(
        baselineVersionCode: 2001,
        envLastReleaseVersionCode: '2005',
      ).value,
      2005,
    );
  });

  test('updateReleaseBaselineFile enforces strict increment and persists new tag/versionCode', () {
    final dir = Directory.systemTemp.createTempSync('baseline_update_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}release_baseline.json')
      ..writeAsStringSync(
        '{"lastPublishedReleaseTag":"v1.0.0","lastPublishedMaxVersionCode":2001}\n',
      );

    expect(
      checker.updateReleaseBaselineFile(
        baselineFile: file,
        newVersionCode: 2001,
        releaseTag: 'v1.1.0',
      ),
      isNotNull,
    );
    expect(
      checker.updateReleaseBaselineFile(
        baselineFile: file,
        newVersionCode: 2002,
        releaseTag: 'v1.1.0',
      ),
      isNull,
    );
    final updated = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(updated['lastPublishedReleaseTag'], 'v1.1.0');
    expect(updated['lastPublishedMaxVersionCode'], 2002);
  });
}
