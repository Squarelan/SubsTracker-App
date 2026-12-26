import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/app_update.dart';

void main() {
  test('AppVersion parses and compares semver and pre-release versions accurately', () {
    expect(AppVersion.parse('v1.0.0'), equals(AppVersion.parse('1.0.0+12')));
    expect(
      AppVersion.parse('1.0.0').compareTo(AppVersion.parse('1.0.0-rc.1')),
      greaterThan(0),
    );
    expect(
      AppVersion.parse('1.1.0').compareTo(AppVersion.parse('1.0.9')),
      greaterThan(0),
    );
    expect(
      AppVersion.parse('1.0.0-rc.2').compareTo(AppVersion.parse('1.0.0-rc.1')),
      greaterThan(0),
    );
    expect(
      AppVersion.parse('2.0.0-beta.1').compareTo(AppVersion.parse('1.9.9')),
      greaterThan(0),
    );
  });

  test('AppUpdateInfo parses GitHub release and selects recommended asset per platform', () {
    final json = <String, dynamic>{
      'tag_name': 'v1.1.0',
      'name': 'SubsTracker App v1.1.0',
      'body': 'Added Liquid Glass UI and update checker.',
      'html_url': 'https://github.com/Squarelan/SubsTracker-App/releases/tag/v1.1.0',
      'published_at': '2026-12-27T04:00:00Z',
      'assets': [
        {
          'name': 'SubsTracker-v1.1.0-universal.apk',
          'browser_download_url': 'https://example.com/universal.apk',
          'size': 38000000,
        },
        {
          'name': 'SubsTracker-v1.1.0-arm64-v8a.apk',
          'browser_download_url': 'https://example.com/arm64.apk',
          'size': 21000000,
        },
        {
          'name': 'SubsTracker-v1.1.0-unsigned.ipa',
          'browser_download_url': 'https://example.com/app.ipa',
          'size': 8400000,
        },
      ],
    };

    final info = AppUpdateInfo.fromGithubReleaseJson(
      json: json,
      currentVersion: '1.0.0',
    );
    expect(info.hasUpdate, isTrue);
    expect(info.latestVersion, '1.1.0');
    expect(info.currentVersion, '1.0.0');
    expect(
      info.recommendedAsset(TargetPlatform.android)?.name,
      'SubsTracker-v1.1.0-arm64-v8a.apk',
    );
    expect(
      info.recommendedAsset(TargetPlatform.iOS)?.name,
      'SubsTracker-v1.1.0-unsigned.ipa',
    );
    expect(info.recommendedAsset(TargetPlatform.windows), isNull);

    final same = AppUpdateInfo.fromGithubReleaseJson(
      json: json,
      currentVersion: '1.1.0',
    );
    expect(same.hasUpdate, isFalse);
  });
}
