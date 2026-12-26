import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/routing/deep_link_parser.dart';

void main() {
  test('parseSubstrackerDeepLink handles all supported hosts', () {
    expect(
      parseSubstrackerDeepLinkString('substracker://dashboard'),
      '/dashboard',
    );
    expect(
      parseSubstrackerDeepLinkString('substracker://logs'),
      '/logs',
    );
    expect(
      parseSubstrackerDeepLinkString('substracker://settings'),
      '/settings',
    );
    expect(
      parseSubstrackerDeepLinkString('substracker://settings/local-notify'),
      '/settings/local-notify',
    );
    expect(
      parseSubstrackerDeepLinkString('substracker://sub/abc-123'),
      '/subscriptions/abc-123',
    );
  });

  test('parseSubstrackerDeepLink avoids double-encoding IDs', () {
    expect(
      parseSubstrackerDeepLinkString('substracker://sub/id%20with%2Fslash'),
      '/subscriptions/id%20with%2Fslash',
    );
  });

  test('parseSubstrackerDeepLink rejects non-substracker schemes and falls back safely', () {
    expect(parseSubstrackerDeepLinkString('https://example.com'), isNull);
    expect(parseSubstrackerDeepLinkString(''), isNull);
    expect(parseSubstrackerDeepLinkString(null), isNull);
    expect(
      parseSubstrackerDeepLinkString('substracker://unknown/path'),
      '/subscriptions',
    );
    expect(
      parseSubstrackerDeepLinkString('substracker://sub'),
      '/subscriptions',
    );
  });
}
