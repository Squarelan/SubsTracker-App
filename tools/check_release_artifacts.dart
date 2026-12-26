import 'dart:io';

import 'package:crypto/crypto.dart';

/// 发布前工程与产物校验脚本：
/// - `--check-project`：检查 pubspec 版本与递增 buildNumber、Android 签名门禁、CI 校验与 iOS App Group/BGTask 一致性；
/// - `--apk-dir <dir>`：核对目录中的 `.apk` 与 `SHA256SUMS.txt`；
/// - `--ipa <path>`：核对指定 `.ipa` 存在性及 SHA-256（若同目录有 `SHA256SUMS.txt`）。
Future<void> main(List<String> args) async {
  final checkProject = args.contains('--check-project');
  final apkDir = _argValue(args, '--apk-dir');
  final ipaPath = _argValue(args, '--ipa');

  if (!checkProject && apkDir == null && ipaPath == null) {
    stderr.writeln(
      'Usage: dart run tools/check_release_artifacts.dart '
      '[--check-project] [--apk-dir <dir>] [--ipa <path>]',
    );
    exitCode = 2;
    return;
  }

  final errors = <String>[];

  if (checkProject) {
    _checkProjectFiles(errors);
  }
  if (apkDir != null) {
    await _checkApkDir(Directory(apkDir), errors);
  }
  if (ipaPath != null) {
    await _checkIpa(File(ipaPath), errors);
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

String? _argValue(List<String> args, String flag) {
  final idx = args.indexOf(flag);
  if (idx == -1 || idx + 1 >= args.length) return null;
  return args[idx + 1];
}

void _checkProjectFiles(List<String> errors) {
  final pubspecFile = File('pubspec.yaml');
  if (!pubspecFile.existsSync()) {
    errors.add('pubspec.yaml not found');
    return;
  }
  final pubspec = pubspecFile.readAsStringSync();
  final verMatch =
      RegExp(r'^version:\s*(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)\+(\d+)\s*$', multiLine: true)
          .firstMatch(pubspec);
  if (verMatch == null) {
    errors.add('pubspec.yaml version must follow SemVer+buildNumber format');
  } else {
    final buildNumber = int.parse(verMatch.group(2)!);
    if (buildNumber < 2002) {
      errors.add('pubspec.yaml buildNumber ($buildNumber) must be >= 2002 for monotonic upgrade');
    }
  }

  final gradleFile = File('android/app/build.gradle.kts');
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

  final releaseYml = File('.github/workflows/release.yml');
  if (!releaseYml.existsSync()) {
    errors.add('.github/workflows/release.yml not found');
  } else {
    final wf = releaseYml.readAsStringSync();
    for (final token in ['apksigner', 'setup_widget_extension.rb', 'SHA256SUMS.txt']) {
      if (!wf.contains(token)) {
        errors.add('.github/workflows/release.yml missing "$token"');
      }
    }
  }

  final infoPlist = File('ios/Runner/Info.plist');
  if (!infoPlist.existsSync()) {
    errors.add('ios/Runner/Info.plist not found');
  } else {
    final plist = infoPlist.readAsStringSync();
    if (!plist.contains('dev.sqdevs.substracker.refresh')) {
      errors.add('ios/Runner/Info.plist missing BGTask identifier dev.sqdevs.substracker.refresh');
    }
    if (!plist.contains('<string>substracker</string>')) {
      errors.add('ios/Runner/Info.plist missing substracker URL scheme');
    }
  }

  final widgetSwift = File('ios/SubsTrackerWidget/SubsTrackerWidget.swift');
  if (!widgetSwift.existsSync()) {
    errors.add('ios/SubsTrackerWidget/SubsTrackerWidget.swift not found');
  } else {
    final swift = widgetSwift.readAsStringSync();
    if (!swift.contains('group.dev.sqdevs.substracker')) {
      errors.add('SubsTrackerWidget.swift missing App Group group.dev.sqdevs.substracker');
    }
  }
}

Future<void> _checkApkDir(Directory dir, List<String> errors) async {
  if (!dir.existsSync()) {
    errors.add('APK directory does not exist: ${dir.path}');
    return;
  }
  final apks = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.apk'))
      .toList();
  if (apks.isEmpty) {
    errors.add('No APK files found in ${dir.path}');
    return;
  }
  final sumsFile = File('${dir.path}${Platform.pathSeparator}SHA256SUMS.txt');
  final expected = _parseChecksums(sumsFile);
  for (final apk in apks) {
    final name = apk.uri.pathSegments.last;
    final actual = (await sha256.bind(apk.openRead()).first).toString();
    final want = expected[name.toLowerCase()];
    if (want == null) {
      errors.add('Missing SHA256SUMS entry for $name');
    } else if (want != actual.toLowerCase()) {
      errors.add('SHA-256 mismatch for $name');
    }
  }
}

Future<void> _checkIpa(File file, List<String> errors) async {
  if (!file.existsSync()) {
    errors.add('IPA file does not exist: ${file.path}');
    return;
  }
  if (await file.length() == 0) {
    errors.add('IPA file is empty: ${file.path}');
    return;
  }
  final sumsFile =
      File('${file.parent.path}${Platform.pathSeparator}SHA256SUMS.txt');
  if (sumsFile.existsSync()) {
    final expected = _parseChecksums(sumsFile);
    final name = file.uri.pathSegments.last.toLowerCase();
    final want = expected[name];
    if (want != null) {
      final actual = (await sha256.bind(file.openRead()).first).toString();
      if (want != actual.toLowerCase()) {
        errors.add('SHA-256 mismatch for ${file.uri.pathSegments.last}');
      }
    }
  }
}

Map<String, String> _parseChecksums(File sumsFile) {
  if (!sumsFile.existsSync()) return const {};
  final map = <String, String>{};
  for (final line in sumsFile.readAsLinesSync()) {
    final m =
        RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line.trim());
    if (m != null) {
      final name = m.group(2)!.trim().split('/').last.toLowerCase();
      map[name] = m.group(1)!.toLowerCase();
    }
  }
  return map;
}
