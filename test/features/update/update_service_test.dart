import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/features/update/update_service.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _handler(options);
}

void main() {
  test('UpdateService detects available update from GitHub latest release API', () async {
    final dio = Dio()
      ..httpClientAdapter = _MockAdapter((options) async {
        expect(options.path, kLatestReleaseApiUrl);
        return ResponseBody.fromString(
          jsonEncode({
            'tag_name': 'v1.2.0',
            'name': 'v1.2.0',
            'body': 'Notes',
            'html_url': 'https://github.com/Squarelan/SubsTracker-App/releases/tag/v1.2.0',
            'assets': [],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

    final service = UpdateService(
      dio: dio,
      currentVersionLoader: () async => '1.0.0',
    );
    final info = await service.checkLatest();
    expect(info.hasUpdate, isTrue);
    expect(info.latestVersion, '1.2.0');
  });

  test('UpdateService reports up-to-date when installed version matches latest', () async {
    final dio = Dio()
      ..httpClientAdapter = _MockAdapter((_) async {
        return ResponseBody.fromString(
          jsonEncode({'tag_name': 'v1.0.0', 'name': 'v1.0.0', 'assets': []}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

    final service = UpdateService(
      dio: dio,
      currentVersionLoader: () async => '1.0.0',
    );
    final info = await service.checkLatest();
    expect(info.hasUpdate, isFalse);
  });

  test('UpdateService propagates network/HTTP errors cleanly', () async {
    final dio = Dio()
      ..httpClientAdapter = _MockAdapter((_) async {
        return ResponseBody.fromString('rate limited', 403);
      });

    final service = UpdateService(
      dio: dio,
      currentVersionLoader: () async => '1.0.0',
    );
    await expectLater(service.checkLatest(), throwsA(isA<DioException>()));
  });
}
