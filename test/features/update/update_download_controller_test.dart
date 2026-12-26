import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:substracker_app/core/domain/app_update.dart';
import 'package:substracker_app/features/update/update_download_controller.dart';
import 'package:substracker_app/features/update/update_service.dart';

class _FakeUpdateService extends UpdateService {
  _FakeUpdateService({
    this.downloadHandler,
    this.verifyResult = const ApkVerificationResult(ok: true),
    this.installStatus = ApkInstallStatus.launched,
  });

  final Future<DownloadedUpdate> Function(
    ReleaseAsset asset,
    ReleaseAsset? checksumAsset,
    void Function(int, int) onProgress,
    void Function()? onVerifying,
    CancelToken? cancelToken,
  )? downloadHandler;
  ApkVerificationResult verifyResult;
  ApkInstallStatus installStatus;
  final List<String> abis = const ['arm64-v8a'];
  int installCalls = 0;
  int verifyCalls = 0;

  @override
  Future<DownloadedUpdate> downloadAsset({
    required ReleaseAsset asset,
    ReleaseAsset? checksumAsset,
    required void Function(int received, int total) onProgress,
    void Function()? onVerifying,
    CancelToken? cancelToken,
    bool requireChecksum = false,
  }) {
    if (downloadHandler != null) {
      return downloadHandler!(
        asset,
        checksumAsset,
        onProgress,
        onVerifying,
        cancelToken,
      );
    }
    return Future.value(
      const DownloadedUpdate(
        filePath: '/tmp/sample.apk',
        sha256Verified: true,
        checksumStatus: UpdateChecksumStatus.verified,
      ),
    );
  }

  @override
  Future<List<String>> getAndroidSupportedAbis() async => abis;

  @override
  Future<ApkVerificationResult> verifyAndroidApk(String filePath) async {
    verifyCalls++;
    return verifyResult;
  }

  @override
  Future<ApkInstallStatus> installDownloadedApk(String filePath) async {
    installCalls++;
    return installStatus;
  }
}

void main() {
  const pkg = ReleaseAsset(
    name: 'SubsTracker-v1.1.0-universal.apk',
    downloadUrl: 'https://example.invalid/universal.apk',
    sizeBytes: 100,
  );
  const sums = ReleaseAsset(
    name: 'SHA256SUMS.txt',
    downloadUrl: 'https://example.invalid/SHA256SUMS.txt',
    sizeBytes: 80,
  );

  test('valid Android download verifies and launches installer exactly once',
      () async {
    final svc = _FakeUpdateService();
    final container = ProviderContainer(
      overrides: [updateServiceProvider.overrideWithValue(svc)],
    );
    addTearDown(container.dispose);

    await container.read(updateDownloadControllerProvider.notifier).startDownload(
          asset: pkg,
          checksumAsset: sums,
          isAndroid: true,
        );
    final st = container.read(updateDownloadControllerProvider);
    expect(st.phase, UpdateDownloadPhase.launched);
    expect(svc.verifyCalls, 2); // post-download verify + pre-install verify
    expect(svc.installCalls, 1);
  });

  test('signature mismatch blocks installer invocation', () async {
    final svc = _FakeUpdateService(
      verifyResult: const ApkVerificationResult(
        ok: false,
        signatureMatches: false,
        reason: '签名证书不一致',
      ),
    );
    final container = ProviderContainer(
      overrides: [updateServiceProvider.overrideWithValue(svc)],
    );
    addTearDown(container.dispose);

    await container.read(updateDownloadControllerProvider.notifier).startDownload(
          asset: pkg,
          checksumAsset: sums,
          isAndroid: true,
        );
    final st = container.read(updateDownloadControllerProvider);
    expect(st.phase, UpdateDownloadPhase.failed);
    expect(st.signatureMismatch, isTrue);
    expect(svc.installCalls, 0);
  });

  test('cancel during checksum verification aborts without install or share',
      () async {
    final gate = Completer<DownloadedUpdate>();
    var sharedCalls = 0;
    final svc = _FakeUpdateService(
      downloadHandler: (_, _, _, onVerifying, token) async {
        onVerifying?.call();
        return gate.future;
      },
    );
    final container = ProviderContainer(
      overrides: [updateServiceProvider.overrideWithValue(svc)],
    );
    addTearDown(container.dispose);

    final fut =
        container.read(updateDownloadControllerProvider.notifier).startDownload(
              asset: pkg,
              checksumAsset: sums,
              isAndroid: true,
              onShare: (_, _) async => sharedCalls++,
            );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    container.read(updateDownloadControllerProvider.notifier).cancel();
    gate.complete(
      const DownloadedUpdate(
        filePath: '/tmp/stale.apk',
        sha256Verified: true,
        checksumStatus: UpdateChecksumStatus.verified,
      ),
    );
    await fut;

    final st = container.read(updateDownloadControllerProvider);
    expect(st.phase, UpdateDownloadPhase.cancelled);
    expect(svc.installCalls, 0);
    expect(sharedCalls, 0);
  });

  test('permission required transitions to launched on retry without re-download',
      () async {
    final svc = _FakeUpdateService(
      installStatus: ApkInstallStatus.permissionRequired,
    );
    final container = ProviderContainer(
      overrides: [updateServiceProvider.overrideWithValue(svc)],
    );
    addTearDown(container.dispose);

    await container.read(updateDownloadControllerProvider.notifier).startDownload(
          asset: pkg,
          checksumAsset: sums,
          isAndroid: true,
        );
    expect(
      container.read(updateDownloadControllerProvider).phase,
      UpdateDownloadPhase.permissionRequired,
    );

    svc.installStatus = ApkInstallStatus.launched;
    await container
        .read(updateDownloadControllerProvider.notifier)
        .invokeAndroidInstall();
    expect(
      container.read(updateDownloadControllerProvider).phase,
      UpdateDownloadPhase.launched,
    );
    expect(svc.installCalls, 2);
  });

  test('cancel during checksum HTTP request throws DioException.cancel and deletes part',
      () async {
    final dir = await Directory.systemTemp.createTemp('subs-cancel-');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final token = CancelToken();
    final dio = Dio()
      ..httpClientAdapter = _InlineAdapter((o) async {
        if (o.path.endsWith('txt')) {
          token.cancel('user_cancelled');
          throw token.cancelError!;
        }
        return ResponseBody.fromBytes(
          [1, 2, 3],
          200,
          headers: {
            Headers.contentLengthHeader: ['3'],
          },
        );
      });
    final svc = UpdateService(dio: dio, tempDirLoader: () async => dir);
    await expectLater(
      svc.downloadAsset(
        asset: pkg,
        checksumAsset: sums,
        onProgress: (_, _) {},
        cancelToken: token,
      ),
      throwsA(
        isA<DioException>().having(
          (e) => e.type,
          'type',
          DioExceptionType.cancel,
        ),
      ),
    );
    final updatesDir = Directory('${dir.path}${Platform.pathSeparator}updates');
    if (await updatesDir.exists()) {
      expect(await updatesDir.list().toList(), isEmpty);
    }
  });
}

class _InlineAdapter implements HttpClientAdapter {
  _InlineAdapter(this._fn);
  final Future<ResponseBody> Function(RequestOptions o) _fn;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      _fn(options);
}
