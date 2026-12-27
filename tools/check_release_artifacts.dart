import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Strict release project & artifact verifier for SubsTracker App.
///
/// Modes:
/// - `--check-project`: validates pubspec version/buildNumber, Android signing/versionCode config,
///   release workflow gates, and iOS BGTask/URL scheme/App Group alignment.
/// - `--apk-dir <dir>` / `--apk <path>`: runs REAL `aapt2` and `apksigner` checks on every APK.
///   Missing `aapt2` or `apksigner` is a HARD FAILURE (exit 1), never skipped.
/// - `--ipa <path>`: parses the IPA ZIP directly in Dart, verifies main app + WidgetKit `.appex`
///   existence, matching Bundle ID / `CFBundleShortVersionString` / `CFBundleVersion`, URL scheme,
///   BGTask identifier, and App Group (when entitlements are present).
/// - `--verify-checksums` / `--checksums <path>`: strictly verifies `SHA256SUMS.txt` covers every
///   target artifact and matches every SHA-256 hash.
Future<void> main(List<String> args) async {
  final parsed = parseCliArgs(args);
  if (parsed.error != null) {
    stderr.writeln('Error: ${parsed.error}');
    stderr.writeln(_usageText);
    exitCode = 2;
    return;
  }

  final opts = parsed.options!;
  if (opts.resolvePreviousVc) {
    final baselineFile = File(opts.baselineFilePath ?? 'tools/release_baseline.json');
    if (!baselineFile.existsSync()) {
      stderr.writeln('Release baseline file not found: ${baselineFile.path}');
      exitCode = 1;
      return;
    }
    int baselineVc;
    try {
      final decoded = jsonDecode(baselineFile.readAsStringSync());
      final raw = decoded is Map ? decoded['lastPublishedMaxVersionCode'] : null;
      if (raw is! int || raw <= 0) {
        stderr.writeln(
          '${baselineFile.path} lastPublishedMaxVersionCode must be a positive integer',
        );
        exitCode = 1;
        return;
      }
      baselineVc = raw;
    } catch (e) {
      stderr.writeln('Invalid JSON in ${baselineFile.path}: $e');
      exitCode = 1;
      return;
    }
    final resolved = resolvePreviousVersionCode(
      baselineVersionCode: baselineVc,
      envLastReleaseVersionCode: opts.envLastVc,
    );
    if (resolved.error != null) {
      stderr.writeln(resolved.error);
      exitCode = 1;
      return;
    }
    stdout.writeln(resolved.value);
    return;
  }

  if (opts.updateBaselineVersionCode != null) {
    final baselineFile = File(opts.baselineFilePath ?? 'tools/release_baseline.json');
    final tag = opts.baselineTag;
    if (tag == null || tag.trim().isEmpty) {
      stderr.writeln('--update-baseline requires --baseline-tag <tag>');
      exitCode = 2;
      return;
    }
    final err = updateReleaseBaselineFile(
      baselineFile: baselineFile,
      newVersionCode: opts.updateBaselineVersionCode!,
      releaseTag: tag.trim(),
    );
    if (err != null) {
      stderr.writeln(err);
      exitCode = 1;
      return;
    }
    stdout.writeln(
      'Updated ${baselineFile.path} to $tag (lastPublishedMaxVersionCode=${opts.updateBaselineVersionCode}).',
    );
    return;
  }

  if (!opts.checkProject &&
      opts.apkDirs.isEmpty &&
      opts.apkFiles.isEmpty &&
      opts.ipaFiles.isEmpty &&
      !opts.verifyChecksums &&
      opts.checksumsPath == null) {
    stderr.writeln(_usageText);
    exitCode = 2;
    return;
  }

  final errors = <String>[];
  if (opts.checkProject) {
    verifyProjectFiles(Directory.current, errors);
  }

  final targetApks = <File>[...opts.apkFiles.map(File.new)];
  for (final dirPath in opts.apkDirs) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      errors.add('APK directory does not exist: $dirPath');
      continue;
    }
    final found = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.apk'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (found.isEmpty) {
      errors.add('No APK files found in $dirPath');
      continue;
    }
    targetApks.addAll(found);
  }

  final targetIpas = <File>[...opts.ipaFiles.map(File.new)];

  if (targetApks.isNotEmpty) {
    await verifyApks(
      targetApks,
      options: opts,
      errors: errors,
    );
  }

  if (targetIpas.isNotEmpty) {
    await verifyIpas(
      targetIpas,
      options: opts,
      errors: errors,
    );
  }

  if (opts.verifyChecksums || opts.checksumsPath != null) {
    await verifyChecksumsFile(
      options: opts,
      targetApks: targetApks,
      targetIpas: targetIpas,
      errors: errors,
    );
  }

  if (errors.isNotEmpty) {
    stderr.writeln('Release artifact check FAILED:');
    for (final err in errors) {
      stderr.writeln('  - $err');
    }
    exitCode = 1;
    return;
  }

  stdout.writeln('Release artifact check PASSED.');
}

const String _usageText =
    'Usage: dart run tools/check_release_artifacts.dart '
    '[--check-project] [--apk-dir <dir>] [--apk <path>] [--ipa <path>] '
    '[--checksums <path>] [--verify-checksums] '
    '[--expect-package <id>] [--expect-version <ver>] '
    '[--min-version-code <int>] [--expect-version-code <int>] '
    '[--previous-version-code <int>] [--require-cert-pin] '
    '[--expect-cert-sha256 <hex>] [--disallow-debug-signing] '
    '[--expect-ios-bundle-id <id>] [--expect-ios-app-group <group>] '
    '[--ipa-signing-mode <auto|signed|unsigned>] [--ios-project-root <dir>] '
    '[--resolve-previous-vc] [--env-last-vc <raw>] '
    '[--update-baseline <int>] [--baseline-tag <tag>] [--baseline-file <path>] '
    '[--aapt2 <path>] [--apksigner <path>]';

class CliOptions {
  const CliOptions({
    this.checkProject = false,
    this.apkDirs = const [],
    this.apkFiles = const [],
    this.ipaFiles = const [],
    this.checksumsPath,
    this.verifyChecksums = false,
    this.expectPackage = 'dev.sqdevs.substracker',
    this.expectVersion,
    this.minVersionCode,
    this.expectVersionCode,
    this.previousVersionCode,
    this.requireCertPin = false,
    this.expectCertSha256,
    this.disallowDebugSigning = false,
    this.expectIosBundleId = 'dev.sqdevs.substracker',
    this.expectIosAppGroup = 'group.dev.sqdevs.substracker',
    this.ipaSigningMode = 'auto',
    this.iosProjectRoot,
    this.resolvePreviousVc = false,
    this.envLastVc,
    this.updateBaselineVersionCode,
    this.baselineTag,
    this.baselineFilePath,
    this.aapt2Path,
    this.apksignerPath,
  });

  final bool checkProject;
  final List<String> apkDirs;
  final List<String> apkFiles;
  final List<String> ipaFiles;
  final String? checksumsPath;
  final bool verifyChecksums;
  final String expectPackage;
  final String? expectVersion;
  final int? minVersionCode;
  final int? expectVersionCode;
  final int? previousVersionCode;
  final bool requireCertPin;
  final String? expectCertSha256;
  final bool disallowDebugSigning;
  final String expectIosBundleId;
  final String expectIosAppGroup;
  final String ipaSigningMode;
  final String? iosProjectRoot;
  final bool resolvePreviousVc;
  final String? envLastVc;
  final int? updateBaselineVersionCode;
  final String? baselineTag;
  final String? baselineFilePath;
  final String? aapt2Path;
  final String? apksignerPath;
}

class CliParseResult {
  const CliParseResult.ok(this.options) : error = null;
  const CliParseResult.err(this.error) : options = null;
  final CliOptions? options;
  final String? error;
}

CliParseResult parseCliArgs(List<String> args) {
  var checkProject = false;
  final apkDirs = <String>[];
  final apkFiles = <String>[];
  final ipaFiles = <String>[];
  String? checksumsPath;
  var verifyChecksums = false;
  var expectPackage = 'dev.sqdevs.substracker';
  String? expectVersion;
  int? minVersionCode;
  int? expectVersionCode;
  int? previousVersionCode;
  var requireCertPin = false;
  String? expectCertSha256;
  var disallowDebugSigning = false;
  var expectIosBundleId = 'dev.sqdevs.substracker';
  var expectIosAppGroup = 'group.dev.sqdevs.substracker';
  var ipaSigningMode = 'auto';
  String? iosProjectRoot;
  var resolvePreviousVc = false;
  String? envLastVc;
  int? updateBaselineVersionCode;
  String? baselineTag;
  String? baselineFilePath;
  String? aapt2Path;
  String? apksignerPath;

  String? takeValue(int idx, String flag) {
    if (idx + 1 >= args.length) return null;
    final val = args[idx + 1];
    if (val.startsWith('--')) return null;
    return val;
  }

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '--check-project':
        checkProject = true;
      case '--verify-checksums':
        verifyChecksums = true;
      case '--disallow-debug-signing':
        disallowDebugSigning = true;
      case '--require-cert-pin':
        requireCertPin = true;
      case '--apk-dir':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        apkDirs.add(v);
        i++;
      case '--apk':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        apkFiles.add(v);
        i++;
      case '--ipa':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        ipaFiles.add(v);
        i++;
      case '--checksums':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        checksumsPath = v;
        verifyChecksums = true;
        i++;
      case '--expect-package':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        expectPackage = v;
        i++;
      case '--expect-version':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        expectVersion = v;
        i++;
      case '--min-version-code':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        final parsed = int.tryParse(v);
        if (parsed == null || parsed <= 0) {
          return CliParseResult.err('Invalid integer for $arg: $v');
        }
        minVersionCode = parsed;
        i++;
      case '--expect-version-code':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        final parsed = int.tryParse(v);
        if (parsed == null || parsed <= 0) {
          return CliParseResult.err('Invalid integer for $arg: $v');
        }
        expectVersionCode = parsed;
        i++;
      case '--previous-version-code':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        final parsed = int.tryParse(v);
        if (parsed == null || parsed <= 0) {
          return CliParseResult.err('Invalid integer for $arg: $v');
        }
        previousVersionCode = parsed;
        i++;
      case '--expect-cert-sha256':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        final normalized = normalizeSha256(v);
        if (normalized == null) {
          return CliParseResult.err('Invalid SHA-256 fingerprint for $arg: $v');
        }
        expectCertSha256 = normalized;
        i++;
      case '--expect-ios-bundle-id':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        expectIosBundleId = v;
        i++;
      case '--expect-ios-app-group':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        expectIosAppGroup = v;
        i++;
      case '--ipa-signing-mode':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        final normalized = v.trim().toLowerCase();
        if (normalized != 'auto' &&
            normalized != 'signed' &&
            normalized != 'unsigned') {
          return CliParseResult.err(
            'Invalid value for $arg: $v (expected auto|signed|unsigned)',
          );
        }
        ipaSigningMode = normalized;
        i++;
      case '--ios-project-root':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        iosProjectRoot = v;
        i++;
      case '--resolve-previous-vc':
        resolvePreviousVc = true;
      case '--env-last-vc':
        if (i + 1 >= args.length) {
          return CliParseResult.err('Missing value for $arg');
        }
        envLastVc = args[i + 1];
        i++;
      case '--update-baseline':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        final parsed = int.tryParse(v);
        if (parsed == null || parsed <= 0) {
          return CliParseResult.err('Invalid integer for $arg: $v');
        }
        updateBaselineVersionCode = parsed;
        i++;
      case '--baseline-tag':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        baselineTag = v;
        i++;
      case '--baseline-file':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        baselineFilePath = v;
        i++;
      case '--aapt2':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        aapt2Path = v;
        i++;
      case '--apksigner':
        final v = takeValue(i, arg);
        if (v == null) return CliParseResult.err('Missing value for $arg');
        apksignerPath = v;
        i++;
      default:
        return CliParseResult.err('Unknown argument: $arg');
    }
  }

  return CliParseResult.ok(
    CliOptions(
      checkProject: checkProject,
      apkDirs: apkDirs,
      apkFiles: apkFiles,
      ipaFiles: ipaFiles,
      checksumsPath: checksumsPath,
      verifyChecksums: verifyChecksums,
      expectPackage: expectPackage,
      expectVersion: expectVersion,
      minVersionCode: minVersionCode,
      expectVersionCode: expectVersionCode,
      previousVersionCode: previousVersionCode,
      requireCertPin: requireCertPin,
      expectCertSha256: expectCertSha256,
      disallowDebugSigning: disallowDebugSigning,
      expectIosBundleId: expectIosBundleId,
      expectIosAppGroup: expectIosAppGroup,
      ipaSigningMode: ipaSigningMode,
      iosProjectRoot: iosProjectRoot,
      resolvePreviousVc: resolvePreviousVc,
      envLastVc: envLastVc,
      updateBaselineVersionCode: updateBaselineVersionCode,
      baselineTag: baselineTag,
      baselineFilePath: baselineFilePath,
      aapt2Path: aapt2Path,
      apksignerPath: apksignerPath,
    ),
  );
}

String? normalizeSha256(String raw) {
  final cleaned = raw.replaceAll(':', '').replaceAll(' ', '').trim().toLowerCase();
  if (RegExp(r'^[0-9a-f]{64}$').hasMatch(cleaned)) return cleaned;
  return null;
}

/// Strictly resolves `PREVIOUS_VERSION_CODE` from baseline JSON and optional repo variable.
/// Non-integer or non-positive values fail loudly (no silent fallback).
({int? value, String? error}) resolvePreviousVersionCode({
  required int baselineVersionCode,
  String? envLastReleaseVersionCode,
}) {
  if (baselineVersionCode <= 0) {
    return (
      value: null,
      error: 'Baseline versionCode must be a positive integer, got: $baselineVersionCode',
    );
  }
  if (envLastReleaseVersionCode == null || envLastReleaseVersionCode.isEmpty) {
    return (value: baselineVersionCode, error: null);
  }
  if (!RegExp(r'^[1-9][0-9]*$').hasMatch(envLastReleaseVersionCode)) {
    return (
      value: null,
      error:
          'ANDROID_LAST_RELEASE_VERSION_CODE must be a positive integer, got: "$envLastReleaseVersionCode"',
    );
  }
  final parsedEnv = int.parse(envLastReleaseVersionCode);
  return (
    value: parsedEnv > baselineVersionCode ? parsedEnv : baselineVersionCode,
    error: null,
  );
}

/// Strictly updates `release_baseline.json` only when [newVersionCode] exceeds the existing max.
String? updateReleaseBaselineFile({
  required File baselineFile,
  required int newVersionCode,
  required String releaseTag,
}) {
  if (!baselineFile.existsSync()) {
    return 'Release baseline file not found: ${baselineFile.path}';
  }
  if (newVersionCode <= 0) {
    return 'New versionCode must be a positive integer, got: $newVersionCode';
  }
  final Map<String, dynamic> data;
  try {
    final decoded = jsonDecode(baselineFile.readAsStringSync());
    if (decoded is! Map) {
      return '${baselineFile.path} must contain a JSON object';
    }
    data = Map<String, dynamic>.from(decoded);
  } catch (e) {
    return 'Invalid JSON in ${baselineFile.path}: $e';
  }
  final currentRaw = data['lastPublishedMaxVersionCode'];
  if (currentRaw is! int || currentRaw <= 0) {
    return '${baselineFile.path} missing positive integer lastPublishedMaxVersionCode';
  }
  if (newVersionCode <= currentRaw) {
    return 'New versionCode ($newVersionCode) must be strictly greater than current baseline ($currentRaw)';
  }
  data['lastPublishedReleaseTag'] = releaseTag;
  data['lastPublishedMaxVersionCode'] = newVersionCode;
  final encoded = const JsonEncoder.withIndent('  ').convert(data);
  baselineFile.writeAsStringSync('$encoded\n');
  return null;
}

void verifyProjectFiles(Directory root, List<String> errors) {
  File rel(String p) => File('${root.path}${Platform.pathSeparator}$p');

  final baselineFile = rel('tools/release_baseline.json');
  int? baselineMaxVc;
  if (!baselineFile.existsSync()) {
    errors.add('tools/release_baseline.json not found');
  } else {
    try {
      final decoded = jsonDecode(baselineFile.readAsStringSync());
      if (decoded is Map && decoded['lastPublishedMaxVersionCode'] is num) {
        baselineMaxVc =
            (decoded['lastPublishedMaxVersionCode'] as num).toInt();
      } else {
        errors.add(
          'tools/release_baseline.json missing numeric lastPublishedMaxVersionCode',
        );
      }
    } catch (e) {
      errors.add('tools/release_baseline.json invalid JSON: $e');
    }
  }

  final pubspecFile = rel('pubspec.yaml');
  if (!pubspecFile.existsSync()) {
    errors.add('pubspec.yaml not found');
    return;
  }
  final pubspec = pubspecFile.readAsStringSync();
  final verMatch = RegExp(
    r'^version:\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)\+(\d+)\s*$',
    multiLine: true,
  ).firstMatch(pubspec);
  if (verMatch == null) {
    errors.add('pubspec.yaml version must follow SemVer+buildNumber format');
  } else {
    final buildNumber = int.parse(verMatch.group(2)!);
    if (buildNumber < 2002) {
      errors.add(
        'pubspec.yaml buildNumber ($buildNumber) must be >= 2002 for monotonic upgrade',
      );
    }
    if (baselineMaxVc != null && buildNumber <= baselineMaxVc) {
      errors.add(
        'pubspec.yaml buildNumber ($buildNumber) must be strictly greater than release_baseline.json lastPublishedMaxVersionCode ($baselineMaxVc)',
      );
    }
  }

  final gradleFile = rel('android/app/build.gradle.kts');
  if (!gradleFile.existsSync()) {
    errors.add('android/app/build.gradle.kts not found');
  } else {
    final gradle = gradleFile.readAsStringSync();
    for (final token in ['requireReleaseSigning', 'versionCodeOverride']) {
      if (!gradle.contains(token)) {
        errors.add('android/app/build.gradle.kts missing "$token"');
      }
    }
  }

  final releaseYml = rel('.github/workflows/release.yml');
  if (!releaseYml.existsSync()) {
    errors.add('.github/workflows/release.yml not found');
  } else {
    final wf = releaseYml.readAsStringSync();
    for (final token in [
      'check_release_artifacts.dart',
      'setup_widget_extension.rb',
      'SHA256SUMS.txt',
      '--expect-version-code',
      '--previous-version-code',
      '--resolve-previous-vc',
      '--require-cert-pin',
      '--ipa-signing-mode',
      '--verify-checksums',
    ]) {
      if (!wf.contains(token)) {
        errors.add('.github/workflows/release.yml missing "$token"');
      }
    }
    if (wf.contains('2>/dev/null')) {
      errors.add(
        '.github/workflows/release.yml must not silence integer comparison errors with 2>/dev/null',
      );
    }
    if (wf.contains('--split-per-abi')) {
      errors.add(
        '.github/workflows/release.yml must not use --split-per-abi (adds +2000 ABI versionCode offset)',
      );
    }
    if (RegExp(r'check_release_artifacts\.dart.*\|\|\s*true').hasMatch(wf)) {
      errors.add(
        '.github/workflows/release.yml must not swallow check_release_artifacts.dart errors with || true',
      );
    }
  }

  final infoPlist = rel('ios/Runner/Info.plist');
  if (!infoPlist.existsSync()) {
    errors.add('ios/Runner/Info.plist not found');
  } else {
    final plist = infoPlist.readAsStringSync();
    if (!plist.contains('dev.sqdevs.substracker.refresh')) {
      errors.add(
        'ios/Runner/Info.plist missing BGTask identifier dev.sqdevs.substracker.refresh',
      );
    }
    if (!plist.contains('<string>substracker</string>')) {
      errors.add('ios/Runner/Info.plist missing substracker URL scheme');
    }
  }

  verifyUnsignedIosBuildAppGroupConfig(
    fileName: 'project',
    iosProjectRoot: root,
    expectedAppGroup: 'group.dev.sqdevs.substracker',
    errors: errors,
  );
}

class ApkMetadata {
  const ApkMetadata({
    required this.packageName,
    required this.versionCode,
    required this.versionName,
    required this.nativeAbis,
    this.flutterAbis = const {},
  });

  final String packageName;
  final int versionCode;
  final String versionName;
  final Set<String> nativeAbis;
  final Set<String> flutterAbis;

  /// ABIs containing Flutter's compiled runtime (`libapp.so` / `libflutter.so`).
  /// Falls back to [nativeAbis] only when no Flutter runtime entries were inspected.
  Set<String> get effectiveAbis => flutterAbis.isNotEmpty ? flutterAbis : nativeAbis;
}

ApkMetadata? parseAapt2BadgingAndList({
  required String badgingOutput,
  required String listOutput,
}) {
  final pkgMatch = RegExp(
    r"package:\s+name='([^']+)'\s+versionCode='(\d+)'\s+versionName='([^']*)'",
  ).firstMatch(badgingOutput);
  if (pkgMatch == null) return null;

  final abis = <String>{};
  final flutterAbis = <String>{};
  final nativeLine =
      RegExp(r"native-code:\s*(.+)", multiLine: true).firstMatch(badgingOutput);
  if (nativeLine != null) {
    for (final m in RegExp(r"'([^']+)'").allMatches(nativeLine.group(1)!)) {
      abis.add(m.group(1)!);
    }
  }
  for (final line in listOutput.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    final m = RegExp(r'^lib/([^/]+)/([^/]+)$').firstMatch(trimmed);
    if (m != null) {
      final abi = m.group(1)!;
      final soName = m.group(2)!;
      abis.add(abi);
      if (soName == 'libapp.so' || soName == 'libflutter.so') {
        flutterAbis.add(abi);
      }
    }
  }

  return ApkMetadata(
    packageName: pkgMatch.group(1)!,
    versionCode: int.parse(pkgMatch.group(2)!),
    versionName: pkgMatch.group(3)!,
    nativeAbis: abis,
    flutterAbis: flutterAbis,
  );
}

class ApkCertInfo {
  const ApkCertInfo({
    required this.sha256,
    required this.dn,
  });

  final String sha256;
  final String dn;
}

ApkCertInfo? parseApksignerCertOutput(String output) {
  final shaMatch = RegExp(
    r'certificate SHA-256 digest:\s*([0-9a-fA-F:]+)',
    caseSensitive: false,
  ).firstMatch(output);
  if (shaMatch == null) return null;
  final normalized = normalizeSha256(shaMatch.group(1)!);
  if (normalized == null) return null;
  final dnMatch = RegExp(
    r'certificate DN:\s*(.+)',
    caseSensitive: false,
  ).firstMatch(output);
  return ApkCertInfo(
    sha256: normalized,
    dn: dnMatch?.group(1)?.trim() ?? '',
  );
}

String? _discoverBuildTool(String baseName, {String? explicit}) {
  if (explicit != null && explicit.isNotEmpty) {
    final f = File(explicit);
    return f.existsSync() ? f.path : null;
  }
  final candidates = Platform.isWindows
      ? ['$baseName.exe', '$baseName.bat', baseName]
      : [baseName];

  final sdkRoots = <String>[
    if (Platform.environment['ANDROID_HOME']?.isNotEmpty == true)
      Platform.environment['ANDROID_HOME']!,
    if (Platform.environment['ANDROID_SDK_ROOT']?.isNotEmpty == true)
      Platform.environment['ANDROID_SDK_ROOT']!,
    if (Platform.isWindows) r'D:\dev\Android\Sdk',
    if (Platform.isWindows && Platform.environment['LOCALAPPDATA'] != null)
      '${Platform.environment['LOCALAPPDATA']}\\Android\\Sdk',
  ];

  for (final root in sdkRoots) {
    final btDir = Directory('$root${Platform.pathSeparator}build-tools');
    if (!btDir.existsSync()) continue;
    final versions = btDir.listSync().whereType<Directory>().toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final vDir in versions) {
      for (final name in candidates) {
        final f = File('${vDir.path}${Platform.pathSeparator}$name');
        if (f.existsSync()) return f.path;
      }
    }
  }

  final pathEnv = Platform.environment['PATH'] ?? '';
  final sep = Platform.isWindows ? ';' : ':';
  for (final p in pathEnv.split(sep)) {
    if (p.trim().isEmpty) continue;
    for (final name in candidates) {
      final f = File('$p${Platform.pathSeparator}$name');
      if (f.existsSync()) return f.path;
    }
  }
  return null;
}

Future<void> verifyApks(
  List<File> apkFiles, {
  required CliOptions options,
  required List<String> errors,
}) async {
  final aapt2 = _discoverBuildTool('aapt2', explicit: options.aapt2Path);
  if (aapt2 == null) {
    errors.add('Required tool "aapt2" not found (cannot verify APK metadata)');
    return;
  }
  final apksigner =
      _discoverBuildTool('apksigner', explicit: options.apksignerPath);
  if (apksigner == null) {
    errors.add(
      'Required tool "apksigner" not found (cannot verify APK signature)',
    );
    return;
  }

  if (options.requireCertPin && options.expectCertSha256 == null) {
    errors.add(
      'Formal release requires --expect-cert-sha256 trusted certificate fingerprint',
    );
  }

  final seenCerts = <String, String>{};
  for (final apk in apkFiles) {
    if (!apk.existsSync()) {
      errors.add('APK file does not exist: ${apk.path}');
      continue;
    }
    final name = apk.uri.pathSegments.last;

    final badgingRes = await Process.run(aapt2, ['dump', 'badging', apk.path]);
    if (badgingRes.exitCode != 0) {
      errors.add('aapt2 dump badging failed for $name: ${badgingRes.stderr}');
      continue;
    }
    final apkBytes = await apk.readAsBytes();
    final fileSha256 = sha256.convert(apkBytes).toString();
    final zipEntries = listZipEntryNames(apkBytes);
    if (zipEntries == null) {
      errors.add('Could not read APK ZIP central directory for $name');
      continue;
    }
    final meta = parseAapt2BadgingAndList(
      badgingOutput: badgingRes.stdout.toString(),
      listOutput: zipEntries.join('\n'),
    );
    if (meta == null) {
      errors.add('Could not parse package metadata from aapt2 output for $name');
      continue;
    }

    validateApkMetadata(name, meta, options, errors);

    final signRes = await Process.run(
      apksigner,
      ['verify', '--print-certs', apk.path],
      runInShell: Platform.isWindows && apksigner.toLowerCase().endsWith('.bat'),
    );
    if (signRes.exitCode != 0) {
      errors.add(
        'apksigner verification failed for $name: ${signRes.stderr} ${signRes.stdout}',
      );
      continue;
    }
    final cert = parseApksignerCertOutput(
      '${signRes.stdout}\n${signRes.stderr}',
    );
    if (cert == null) {
      errors.add('Could not parse signing certificate SHA-256 for $name');
      continue;
    }

    validateApkCertificate(name, cert, options, seenCerts, errors);
    final sortedAbis = meta.effectiveAbis.toList()..sort();
    stdout.writeln(
      'APK_VERIFIED file=$name bytes=${apkBytes.length} sha256=$fileSha256 '
      'package=${meta.packageName} versionName=${meta.versionName} '
      'versionCode=${meta.versionCode} flutterAbis=${sortedAbis.join(",")} '
      'certSha256=${cert.sha256} certDn="${cert.dn}"',
    );
  }
}

void validateApkMetadata(
  String fileName,
  ApkMetadata meta,
  CliOptions options,
  List<String> errors,
) {
  if (meta.packageName != options.expectPackage) {
    errors.add(
      '$fileName package "${meta.packageName}" != expected "${options.expectPackage}"',
    );
  }
  if (options.expectVersion != null &&
      meta.versionName != options.expectVersion) {
    errors.add(
      '$fileName versionName "${meta.versionName}" != expected "${options.expectVersion}"',
    );
  }
  if (options.previousVersionCode != null &&
      meta.versionCode <= options.previousVersionCode!) {
    errors.add(
      '$fileName versionCode ${meta.versionCode} must be strictly greater than previous release ${options.previousVersionCode}',
    );
  }
  if (options.minVersionCode != null &&
      meta.versionCode < options.minVersionCode!) {
    errors.add(
      '$fileName versionCode ${meta.versionCode} < min ${options.minVersionCode}',
    );
  }
  if (options.expectVersionCode != null &&
      meta.versionCode != options.expectVersionCode) {
    errors.add(
      '$fileName versionCode ${meta.versionCode} != expected ${options.expectVersionCode}',
    );
  }

  final abis = meta.effectiveAbis;
  final lower = fileName.toLowerCase();
  if (lower.contains('arm64-v8a')) {
    if (!abis.contains('arm64-v8a')) {
      errors.add('$fileName missing required arm64-v8a native libs');
    }
    final extraAbis = abis.where((a) => a != 'arm64-v8a').toList()..sort();
    if (extraAbis.isNotEmpty) {
      errors.add(
        '$fileName should contain only arm64-v8a, found extra ABIs: $extraAbis',
      );
    }
  } else if (lower.contains('universal')) {
    if (!abis.contains('arm64-v8a') || !abis.contains('armeabi-v7a')) {
      errors.add(
        '$fileName must contain both arm64-v8a and armeabi-v7a, found: $abis',
      );
    }
  }
}

void validateApkCertificate(
  String fileName,
  ApkCertInfo cert,
  CliOptions options,
  Map<String, String> seenCerts,
  List<String> errors,
) {
  if (options.disallowDebugSigning &&
      cert.dn.toLowerCase().contains('cn=android debug')) {
    errors.add('$fileName is signed with Android Debug certificate (${cert.dn})');
  }
  if (options.expectCertSha256 != null &&
      cert.sha256 != options.expectCertSha256) {
    errors.add(
      '$fileName cert SHA-256 ${cert.sha256} != expected ${options.expectCertSha256}',
    );
  }
  if (seenCerts.isNotEmpty) {
    final firstEntry = seenCerts.entries.first;
    if (firstEntry.value != cert.sha256) {
      errors.add(
        '$fileName cert SHA-256 (${cert.sha256}) does not match ${firstEntry.key} (${firstEntry.value})',
      );
    }
  }
  seenCerts[fileName] = cert.sha256;
}

class IosEntitlementEvidence {
  const IosEntitlementEvidence({
    required this.mainGroups,
    required this.widgetGroups,
    required this.source,
  });

  final List<String>? mainGroups;
  final List<String>? widgetGroups;
  final String source;
}

List<String>? extractApplicationGroupsFromEntitlementsPlist(
  Map<String, dynamic> plist,
) {
  final raw = plist['com.apple.security.application-groups'];
  if (raw is! List) return null;
  return raw
      .map((e) => e.toString().trim())
      .where((e) => e.isNotEmpty)
      .toList();
}

void validateSignedAppGroupEntitlements({
  required String fileName,
  required IosEntitlementEvidence evidence,
  required String expectedAppGroup,
  required List<String> errors,
}) {
  final mainGroups = evidence.mainGroups;
  final widgetGroups = evidence.widgetGroups;
  if (mainGroups == null || mainGroups.isEmpty) {
    errors.add(
      '$fileName missing com.apple.security.application-groups entitlement evidence in main app (${evidence.source})',
    );
  }
  if (widgetGroups == null || widgetGroups.isEmpty) {
    errors.add(
      '$fileName missing com.apple.security.application-groups entitlement evidence in widget extension (${evidence.source})',
    );
  }
  if (mainGroups == null ||
      mainGroups.isEmpty ||
      widgetGroups == null ||
      widgetGroups.isEmpty) {
    return;
  }
  final mainSet = mainGroups.toSet();
  final widgetSet = widgetGroups.toSet();
  if (mainSet.length != widgetSet.length || !mainSet.containsAll(widgetSet)) {
    errors.add(
      '$fileName App Group mismatch between main app ($mainSet) and widget extension ($widgetSet) (${evidence.source})',
    );
  }
  if (!mainSet.contains(expectedAppGroup)) {
    errors.add(
      '$fileName main app App Groups ($mainSet) does not contain expected App Group "$expectedAppGroup" (${evidence.source})',
    );
  }
  if (!widgetSet.contains(expectedAppGroup)) {
    errors.add(
      '$fileName widget extension App Groups ($widgetSet) does not contain expected App Group "$expectedAppGroup" (${evidence.source})',
    );
  }
}

void verifyUnsignedIosBuildAppGroupConfig({
  required String fileName,
  required Directory iosProjectRoot,
  required String expectedAppGroup,
  required List<String> errors,
}) {
  File rel(String p) =>
      File('${iosProjectRoot.path}${Platform.pathSeparator}$p');
  final runnerEntFile = rel('ios/Runner/Runner.entitlements');
  final widgetEntFile =
      rel('ios/SubsTrackerWidget/SubsTrackerWidget.entitlements');
  final widgetSwiftFile = rel('ios/SubsTrackerWidget/SubsTrackerWidget.swift');

  List<String>? mainGroups;
  List<String>? widgetGroups;

  if (!runnerEntFile.existsSync()) {
    errors.add('$fileName missing ios/Runner/Runner.entitlements');
  } else {
    final parsed = parseXmlPlist(runnerEntFile.readAsStringSync());
    if (parsed == null) {
      errors.add('$fileName failed to parse ios/Runner/Runner.entitlements');
    } else {
      mainGroups = extractApplicationGroupsFromEntitlementsPlist(parsed);
    }
  }

  if (!widgetEntFile.existsSync()) {
    errors.add(
      '$fileName missing ios/SubsTrackerWidget/SubsTrackerWidget.entitlements',
    );
  } else {
    final parsed = parseXmlPlist(widgetEntFile.readAsStringSync());
    if (parsed == null) {
      errors.add(
        '$fileName failed to parse ios/SubsTrackerWidget/SubsTrackerWidget.entitlements',
      );
    } else {
      widgetGroups = extractApplicationGroupsFromEntitlementsPlist(parsed);
    }
  }

  validateSignedAppGroupEntitlements(
    fileName: fileName,
    evidence: IosEntitlementEvidence(
      mainGroups: mainGroups,
      widgetGroups: widgetGroups,
      source: 'ios/*.entitlements build config',
    ),
    expectedAppGroup: expectedAppGroup,
    errors: errors,
  );

  if (!widgetSwiftFile.existsSync()) {
    errors.add(
      '$fileName missing ios/SubsTrackerWidget/SubsTrackerWidget.swift',
    );
  } else {
    final swift = widgetSwiftFile.readAsStringSync();
    final match =
        RegExp(r'kAppGroupId\s*=\s*"([^"]+)"').firstMatch(swift);
    if (match == null) {
      errors.add(
        '$fileName SubsTrackerWidget.swift missing kAppGroupId constant',
      );
    } else if (match.group(1) != expectedAppGroup) {
      errors.add(
        '$fileName SubsTrackerWidget.swift kAppGroupId "${match.group(1)}" != expected "$expectedAppGroup"',
      );
    }
  }
}

Future<IosEntitlementEvidence?> _readCodesignAppGroupEvidence(
  String fileName,
  Map<String, Uint8List> entries,
  List<String> errors,
) async {
  if (!Platform.isMacOS) {
    errors.add(
      '$fileName is configured for signed IPA verification, but codesign is unavailable on ${Platform.operatingSystem} to verify com.apple.security.application-groups',
    );
    return null;
  }

  final tmpDir =
      Directory.systemTemp.createTempSync('check_ipa_codesign_');
  try {
    String? appRel;
    String? widgetRel;
    for (final entry in entries.entries) {
      final path = entry.key;
      if (!path.startsWith('Payload/')) continue;
      if (path.contains('..')) continue;
      final outFile = File(
        '${tmpDir.path}${Platform.pathSeparator}${path.replaceAll('/', Platform.pathSeparator)}',
      );
      outFile.parent.createSync(recursive: true);
      outFile.writeAsBytesSync(entry.value);
      final appMatch = RegExp(r'^(Payload/[^/]+\.app)/').firstMatch(path);
      if (appMatch != null) appRel ??= appMatch.group(1);
      final wMatch = RegExp(
        r'^(Payload/[^/]+\.app/PlugIns/SubsTrackerWidgetExtension\.appex)/',
      ).firstMatch(path);
      if (wMatch != null) widgetRel ??= wMatch.group(1);
    }
    if (appRel == null || widgetRel == null) {
      errors.add('$fileName failed to locate .app/.appex bundles for codesign');
      return null;
    }

    Future<List<String>?> readGroups(String relPath, String label) async {
      final target =
          '${tmpDir.path}${Platform.pathSeparator}${relPath.replaceAll('/', Platform.pathSeparator)}';
      final res = await Process.run(
        'codesign',
        ['-d', '--entitlements', ':-', target],
      );
      if (res.exitCode != 0) {
        errors.add(
          '$fileName codesign failed for $label: ${res.stderr} ${res.stdout}',
        );
        return null;
      }
      final parsed = parseXmlPlist(res.stdout.toString());
      if (parsed == null) {
        errors.add('$fileName could not parse entitlements plist from $label');
        return null;
      }
      return extractApplicationGroupsFromEntitlementsPlist(parsed);
    }

    final mainGroups = await readGroups(appRel, 'main app');
    final widgetGroups = await readGroups(widgetRel, 'widget extension');
    return IosEntitlementEvidence(
      mainGroups: mainGroups,
      widgetGroups: widgetGroups,
      source: 'codesign entitlements',
    );
  } finally {
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  }
}

Future<void> verifyIpas(
  List<File> ipaFiles, {
  required CliOptions options,
  required List<String> errors,
}) async {
  for (final ipa in ipaFiles) {
    if (!ipa.existsSync()) {
      errors.add('IPA file does not exist: ${ipa.path}');
      continue;
    }
    final name = ipa.uri.pathSegments.last;
    final bytes = await ipa.readAsBytes();
    final entries = readZipEntries(bytes);
    if (entries == null || entries.isEmpty) {
      errors.add('$name is not a valid readable ZIP/IPA archive');
      continue;
    }

    final mainEntryName = entries.keys.cast<String?>().firstWhere(
          (k) => RegExp(r'^Payload/[^/]+\.app/Info\.plist$').hasMatch(k!),
          orElse: () => null,
        );
    final widgetEntryName = entries.keys.cast<String?>().firstWhere(
          (k) => RegExp(
            r'^Payload/[^/]+\.app/PlugIns/SubsTrackerWidgetExtension\.appex/Info\.plist$',
          ).hasMatch(k!),
          orElse: () => null,
        );

    if (mainEntryName == null) {
      errors.add('$name missing Payload/*.app/Info.plist');
      continue;
    }
    if (widgetEntryName == null) {
      errors.add(
        '$name missing Payload/*.app/PlugIns/SubsTrackerWidgetExtension.appex/Info.plist',
      );
      continue;
    }

    final mainPlist = await _decodePlistBytes(entries[mainEntryName]!, '$name:$mainEntryName', errors);
    final widgetPlist =
        await _decodePlistBytes(entries[widgetEntryName]!, '$name:$widgetEntryName', errors);
    if (mainPlist == null || widgetPlist == null) continue;

    validateIpaPlists(name, mainPlist, widgetPlist, options, errors);

    final hasSignature = entries.keys.any(
      (k) => RegExp(
        r'^Payload/[^/]+\.app/(_CodeSignature/CodeResources|embedded\.mobileprovision)$',
      ).hasMatch(k),
    );
    final effectiveMode = switch (options.ipaSigningMode) {
      'signed' => 'signed',
      'unsigned' => 'unsigned',
      _ => hasSignature ? 'signed' : 'unsigned',
    };

    if (effectiveMode == 'signed') {
      final evidence = await _readCodesignAppGroupEvidence(name, entries, errors);
      if (evidence != null) {
        validateSignedAppGroupEntitlements(
          fileName: name,
          evidence: evidence,
          expectedAppGroup: options.expectIosAppGroup,
          errors: errors,
        );
      }
    } else {
      final rootDir = Directory(options.iosProjectRoot ?? Directory.current.path);
      verifyUnsignedIosBuildAppGroupConfig(
        fileName: name,
        iosProjectRoot: rootDir,
        expectedAppGroup: options.expectIosAppGroup,
        errors: errors,
      );
      stdout.writeln(
        'NOTE: $name is unsigned — verified build-injected App Group config '
        '(${options.expectIosAppGroup}), code-signed entitlements UNVERIFIED.',
      );
    }
  }
}

void validateIpaPlists(
  String fileName,
  Map<String, dynamic> mainPlist,
  Map<String, dynamic> widgetPlist,
  CliOptions options,
  List<String> errors,
) {
  final mainId = mainPlist['CFBundleIdentifier']?.toString() ?? '';
  final widgetId = widgetPlist['CFBundleIdentifier']?.toString() ?? '';
  final mainVer = mainPlist['CFBundleShortVersionString']?.toString() ?? '';
  final widgetVer = widgetPlist['CFBundleShortVersionString']?.toString() ?? '';
  final mainBuild = mainPlist['CFBundleVersion']?.toString() ?? '';
  final widgetBuild = widgetPlist['CFBundleVersion']?.toString() ?? '';

  if (mainId != options.expectIosBundleId) {
    errors.add(
      '$fileName main CFBundleIdentifier "$mainId" != expected "${options.expectIosBundleId}"',
    );
  }
  final expectedWidgetId = '${options.expectIosBundleId}.widget';
  if (widgetId != expectedWidgetId) {
    errors.add(
      '$fileName widget CFBundleIdentifier "$widgetId" != expected "$expectedWidgetId"',
    );
  }
  if (mainVer.isEmpty || widgetVer.isEmpty || mainVer != widgetVer) {
    errors.add(
      '$fileName version mismatch: main "$mainVer" vs widget "$widgetVer"',
    );
  }
  if (mainBuild.isEmpty || widgetBuild.isEmpty || mainBuild != widgetBuild) {
    errors.add(
      '$fileName build mismatch: main "$mainBuild" vs widget "$widgetBuild"',
    );
  }
  if (options.expectVersion != null && mainVer != options.expectVersion) {
    errors.add(
      '$fileName CFBundleShortVersionString "$mainVer" != expected "${options.expectVersion}"',
    );
  }
  if (options.minVersionCode != null) {
    final parsedBuild = int.tryParse(mainBuild);
    if (parsedBuild == null || parsedBuild < options.minVersionCode!) {
      errors.add(
        '$fileName CFBundleVersion "$mainBuild" < min ${options.minVersionCode}',
      );
    }
  }
  if (options.expectVersionCode != null) {
    final parsedBuild = int.tryParse(mainBuild);
    if (parsedBuild == null || parsedBuild != options.expectVersionCode) {
      errors.add(
        '$fileName CFBundleVersion "$mainBuild" != expected ${options.expectVersionCode}',
      );
    }
  }

  final urlTypes = mainPlist['CFBundleURLTypes'];
  var hasScheme = false;
  if (urlTypes is List) {
    for (final entry in urlTypes) {
      if (entry is Map) {
        final schemes = entry['CFBundleURLSchemes'];
        if (schemes is List && schemes.contains('substracker')) {
          hasScheme = true;
        }
      }
    }
  }
  if (!hasScheme) {
    errors.add('$fileName main Info.plist missing substracker URL scheme');
  }

  final bgIds = mainPlist['BGTaskSchedulerPermittedIdentifiers'];
  final expectedBg = '${options.expectIosBundleId}.refresh';
  if (bgIds is! List ||
      (!bgIds.contains(expectedBg) &&
          !bgIds.contains('dev.sqdevs.substracker.refresh'))) {
    errors.add(
      '$fileName main Info.plist missing BGTaskSchedulerPermittedIdentifiers "$expectedBg"',
    );
  }
}

Future<Map<String, dynamic>?> _decodePlistBytes(
  Uint8List raw,
  String label,
  List<String> errors,
) async {
  final header = raw.length >= 6 ? ascii.decode(raw.sublist(0, 6), allowInvalid: true) : '';
  String xml;
  if (header == 'bplist') {
    if (!Platform.isMacOS) {
      errors.add('$label is binary plist and plutil is unavailable on ${Platform.operatingSystem}');
      return null;
    }
    final tmp = File('${Directory.systemTemp.path}/check_plist_${DateTime.now().microsecondsSinceEpoch}.plist');
    await tmp.writeAsBytes(raw);
    try {
      final res = await Process.run('plutil', ['-convert', 'xml1', '-o', '-', tmp.path]);
      if (res.exitCode != 0) {
        errors.add('plutil failed on $label: ${res.stderr}');
        return null;
      }
      xml = res.stdout.toString();
    } finally {
      if (tmp.existsSync()) tmp.deleteSync();
    }
  } else {
    xml = utf8.decode(raw, allowMalformed: true);
  }
  final parsed = parseXmlPlist(xml);
  if (parsed == null) {
    errors.add('Failed to parse XML plist: $label');
  }
  return parsed;
}

/// Minimal strict XML plist parser supporting dict/key/string/integer/bool/array.
Map<String, dynamic>? parseXmlPlist(String xml) {
  final dictStart = xml.indexOf('<dict');
  if (dictStart < 0) return null;
  final startTagEnd = xml.indexOf('>', dictStart);
  if (startTagEnd < 0) return null;
  final pos = _PlistCursor(xml, startTagEnd + 1);
  final result = _parsePlistDict(pos);
  return result;
}

class _PlistCursor {
  _PlistCursor(this.src, this.i);
  final String src;
  int i;
  void skipWs() {
    while (i < src.length) {
      final c = src.codeUnitAt(i);
      if (c == 32 || c == 9 || c == 10 || c == 13) {
        i++;
      } else {
        break;
      }
    }
  }
}

Map<String, dynamic>? _parsePlistDict(_PlistCursor c) {
  final map = <String, dynamic>{};
  while (true) {
    c.skipWs();
    if (c.src.startsWith('</dict>', c.i)) {
      c.i += 7;
      return map;
    }
    if (!c.src.startsWith('<key>', c.i)) return null;
    c.i += 5;
    final keyEnd = c.src.indexOf('</key>', c.i);
    if (keyEnd < 0) return null;
    final key = c.src.substring(c.i, keyEnd).trim();
    c.i = keyEnd + 6;
    c.skipWs();
    map[key] = _parsePlistValue(c);
  }
}

dynamic _parsePlistValue(_PlistCursor c) {
  c.skipWs();
  if (c.src.startsWith('<string>', c.i)) {
    c.i += 8;
    final end = c.src.indexOf('</string>', c.i);
    if (end < 0) return '';
    final val = c.src.substring(c.i, end);
    c.i = end + 9;
    return val;
  }
  if (c.src.startsWith('<string/>', c.i)) {
    c.i += 9;
    return '';
  }
  if (c.src.startsWith('<integer>', c.i)) {
    c.i += 9;
    final end = c.src.indexOf('</integer>', c.i);
    if (end < 0) return 0;
    final val = int.tryParse(c.src.substring(c.i, end).trim()) ?? 0;
    c.i = end + 10;
    return val;
  }
  if (c.src.startsWith('<true/>', c.i)) {
    c.i += 7;
    return true;
  }
  if (c.src.startsWith('<false/>', c.i)) {
    c.i += 8;
    return false;
  }
  if (c.src.startsWith('<dict>', c.i)) {
    c.i += 6;
    return _parsePlistDict(c);
  }
  if (c.src.startsWith('<dict/>', c.i)) {
    c.i += 7;
    return <String, dynamic>{};
  }
  if (c.src.startsWith('<array>', c.i)) {
    c.i += 7;
    final list = <dynamic>[];
    while (true) {
      c.skipWs();
      if (c.src.startsWith('</array>', c.i)) {
        c.i += 8;
        return list;
      }
      if (c.i >= c.src.length) return list;
      list.add(_parsePlistValue(c));
    }
  }
  if (c.src.startsWith('<array/>', c.i)) {
    c.i += 8;
    return <dynamic>[];
  }
  final nextClose = c.src.indexOf('>', c.i);
  if (nextClose >= 0) c.i = nextClose + 1;
  return null;
}

/// Fast pure-Dart ZIP central-directory listing (no decompression).
List<String>? listZipEntryNames(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  var eocd = -1;
  final minOff = (bytes.length - 65557).clamp(0, bytes.length);
  for (var i = bytes.length - 22; i >= minOff; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) return null;

  final totalEntries = bd.getUint16(eocd + 10, Endian.little);
  final cdOffset = bd.getUint32(eocd + 16, Endian.little);
  var pos = cdOffset;
  final names = <String>[];

  for (var n = 0; n < totalEntries; n++) {
    if (pos + 46 > bytes.length || bd.getUint32(pos, Endian.little) != 0x02014b50) {
      return null;
    }
    final nameLen = bd.getUint16(pos + 28, Endian.little);
    final extraLen = bd.getUint16(pos + 30, Endian.little);
    final commentLen = bd.getUint16(pos + 32, Endian.little);
    if (pos + 46 + nameLen > bytes.length) return null;
    names.add(utf8.decode(bytes.sublist(pos + 46, pos + 46 + nameLen)));
    pos += 46 + nameLen + extraLen + commentLen;
  }
  return names;
}

/// Pure-Dart ZIP reader supporting stored (0) and deflated (8) entries.
Map<String, Uint8List>? readZipEntries(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  var eocd = -1;
  final minOff = (bytes.length - 65557).clamp(0, bytes.length);
  for (var i = bytes.length - 22; i >= minOff; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) return null;

  final totalEntries = bd.getUint16(eocd + 10, Endian.little);
  final cdOffset = bd.getUint32(eocd + 16, Endian.little);
  var pos = cdOffset;
  final out = <String, Uint8List>{};

  for (var n = 0; n < totalEntries; n++) {
    if (pos + 46 > bytes.length || bd.getUint32(pos, Endian.little) != 0x02014b50) {
      return null;
    }
    final method = bd.getUint16(pos + 10, Endian.little);
    final compressedSize = bd.getUint32(pos + 20, Endian.little);
    final nameLen = bd.getUint16(pos + 28, Endian.little);
    final extraLen = bd.getUint16(pos + 30, Endian.little);
    final commentLen = bd.getUint16(pos + 32, Endian.little);
    final localHeaderOffset = bd.getUint32(pos + 42, Endian.little);
    final name = utf8.decode(bytes.sublist(pos + 46, pos + 46 + nameLen));
    pos += 46 + nameLen + extraLen + commentLen;

    if (name.endsWith('/')) continue;
    if (localHeaderOffset + 30 > bytes.length ||
        bd.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) {
      return null;
    }
    final localNameLen = bd.getUint16(localHeaderOffset + 26, Endian.little);
    final localExtraLen = bd.getUint16(localHeaderOffset + 28, Endian.little);
    final dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
    if (dataStart + compressedSize > bytes.length) return null;
    final comp = bytes.sublist(dataStart, dataStart + compressedSize);
    if (method == 0) {
      out[name] = comp;
    } else if (method == 8) {
      out[name] = Uint8List.fromList(ZLibDecoder(raw: true).convert(comp));
    }
  }
  return out;
}

Future<void> verifyChecksumsFile({
  required CliOptions options,
  required List<File> targetApks,
  required List<File> targetIpas,
  required List<String> errors,
}) async {
  File? sumsFile;
  if (options.checksumsPath != null) {
    sumsFile = File(options.checksumsPath!);
  } else if (options.apkDirs.isNotEmpty) {
    sumsFile = File('${options.apkDirs.first}${Platform.pathSeparator}SHA256SUMS.txt');
  } else if (targetApks.isNotEmpty) {
    sumsFile = File('${targetApks.first.parent.path}${Platform.pathSeparator}SHA256SUMS.txt');
  } else if (targetIpas.isNotEmpty) {
    sumsFile = File('${targetIpas.first.parent.path}${Platform.pathSeparator}SHA256SUMS.txt');
  }

  if (sumsFile == null || !sumsFile.existsSync()) {
    errors.add('SHA256SUMS.txt not found: ${sumsFile?.path ?? '<unspecified>'}');
    return;
  }

  final expected = <String, String>{};
  for (final line in sumsFile.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final m = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(trimmed);
    if (m == null) {
      errors.add('Malformed line in ${sumsFile.path}: $trimmed');
      continue;
    }
    final name = m.group(2)!.trim().split(RegExp(r'[/\\]')).last;
    expected[name.toLowerCase()] = m.group(1)!.toLowerCase();
  }

  if (expected.isEmpty) {
    errors.add('SHA256SUMS.txt is empty: ${sumsFile.path}');
    return;
  }

  final baseDir = sumsFile.parent;
  final filesToCheck = <String, File>{};
  for (final f in [...targetApks, ...targetIpas]) {
    filesToCheck[f.uri.pathSegments.last.toLowerCase()] = f;
  }
  for (final entry in expected.entries) {
    if (!filesToCheck.containsKey(entry.key)) {
      filesToCheck[entry.key] = File('${baseDir.path}${Platform.pathSeparator}${entry.key}');
    }
  }

  for (final f in filesToCheck.values) {
    final name = f.uri.pathSegments.last;
    final want = expected[name.toLowerCase()];
    if (want == null) {
      errors.add('Missing SHA256SUMS.txt entry for $name');
      continue;
    }
    if (!f.existsSync()) {
      errors.add('Checksum entry references missing file: $name');
      continue;
    }
    final actual = (await sha256.bind(f.openRead()).first).toString();
    if (actual.toLowerCase() != want) {
      errors.add('SHA-256 mismatch for $name: actual $actual != expected $want');
    }
  }
}
