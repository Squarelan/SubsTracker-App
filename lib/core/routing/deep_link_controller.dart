import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_controller.dart';
import 'app_router.dart';
import 'deep_link_parser.dart';

/// 统一管理 `substracker://` 深链与本地通知点击跳转。
class DeepLinkController extends Notifier<String?> {
  StreamSubscription<Uri>? _linkSub;
  bool _initialized = false;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  String? build() {
    ref.listen<AuthStatus>(
      authControllerProvider.select((s) => s.status),
      (_, next) {
        if (next == AuthStatus.authenticated && state != null) {
          final target = state!;
          state = null;
          Future.microtask(() => ref.read(appRouterProvider).go(target));
        }
      },
    );

    ref.onDispose(() {
      _linkSub?.cancel();
      _linkSub = null;
    });

    return null;
  }

  Future<void> initialize() async {
    if (_initialized || !_isMobilePlatform) return;
    _initialized = true;
    final appLinks = AppLinks();

    try {
      final initial = await appLinks.getInitialLink();
      if (initial != null) {
        handleUri(initial);
      }
    } catch (e) {
      debugPrint('DeepLinkController.getInitialLink error: $e');
    }

    _linkSub = appLinks.uriLinkStream.listen(
      handleUri,
      onError: (Object err) => debugPrint('DeepLinkController stream: $err'),
    );
  }

  void handleUri(Uri uri) {
    final route = parseSubstrackerDeepLink(uri);
    if (route != null) {
      _dispatchRoute(route);
    }
  }

  void handleRawPayload(String? raw) {
    final route = parseSubstrackerDeepLinkString(raw);
    if (route != null) {
      _dispatchRoute(route);
    }
  }

  void _dispatchRoute(String route) {
    final authStatus = ref.read(authControllerProvider).status;
    if (authStatus == AuthStatus.authenticated) {
      state = null;
      Future.microtask(() => ref.read(appRouterProvider).go(route));
    } else {
      state = route;
    }
  }
}

final deepLinkControllerProvider =
    NotifierProvider<DeepLinkController, String?>(DeepLinkController.new);
