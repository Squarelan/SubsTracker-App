import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/app_update.dart';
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

  test('downloadAsset reports progress, verifies SHA-256, and deletes on mismatch', () async {
    final tempDir = await Directory.systemTemp.createTemp('subs_update_test_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final payload = utf8.encode('fake-apk-binary-payload-123456');
    final validHash = sha256.convert(payload).toString();
    var sendBadHash = false;

    final dio = Dio()
      ..httpClientAdapter = _MockAdapter((options) async {
        if (options.path.endsWith('SHA256SUMS.txt')) {
          final hash = sendBadHash ? '0' * 64 : validHash;
          return ResponseBody.fromString(
            '$hash  test.apk\n$hash  bad.apk\n',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/plain'],
            },
          );
        }
        return ResponseBody.fromBytes(
          payload,
          200,
          headers: {
            Headers.contentLengthHeader: ['${payload.length}'],
          },
        );
      });

    final service = UpdateService(
      dio: dio,
      tempDirLoader: () async => tempDir,
    );

    final progressCalls = <int>[];
    final okResult = await service.downloadAsset(
      asset: const ReleaseAsset(
        name: 'test.apk',
        downloadUrl: 'https://example.com/test.apk',
        sizeBytes: 30,
      ),
      checksumAsset: const ReleaseAsset(
        name: 'SHA256SUMS.txt',
        downloadUrl: 'https://example.com/SHA256SUMS.txt',
        sizeBytes: 80,
      ),
      onProgress: (r, _) => progressCalls.add(r),
    );
    expect(okResult.sha256Verified, isTrue);
    expect(await File(okResult.filePath).exists(), isTrue);
    expect(progressCalls, isNotEmpty);

    sendBadHash = true;
    await expectLater(
      service.downloadAsset(
        asset: const ReleaseAsset(
          name: 'bad.apk',
          downloadUrl: 'https://example.com/bad.apk',
          sizeBytes: 30,
        ),
        checksumAsset: const ReleaseAsset(
          name: 'SHA256SUMS.txt',
          downloadUrl: 'https://example.com/SHA256SUMS.txt',
          sizeBytes: 80,
        ),
        onProgress: (_, _) {},
      ),
      throwsA(isA<StateError>()),
    );
    final badTarget = File(
      '${tempDir.path}${Platform.pathSeparator}updates${Platform.pathSeparator}bad.apk',
    );
    expect(await badTarget.exists(), isFalse);
    // 确保失败任务没有残留 .part 文件，也没有误删此前已通过校验的文件。
    final remaining = await Directory('${tempDir.path}${Platform.pathSeparator}updates').list().toList();
    expect(remaining.where((e) => e.path.endsWith('.part')), isEmpty);
    expect(await File(okResult.filePath).exists(), isTrue);
  });

  test('buildTrollStoreInstallUrl encodes IPA URL properly', () {
    expect(
      buildTrollStoreInstallUrl('https://example.com/app.ipa'),
      'apple-magnifier://install?url=https%3A%2F%2Fexample.com%2Fapp.ipa',
    );
  });
}
