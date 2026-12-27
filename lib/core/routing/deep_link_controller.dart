import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/app_lock_controller.dart';
import '../../features/auth/auth_controller.dart';
import 'app_router.dart';
import 'deep_link_parser.dart';

/// 统一管理 `substracker://` 深链与本地通知点击跳转：
/// - 冷启动深链去重；
/// - 必须等待 `AuthStatus.authenticated && !appLockLockedProvider` 后再消费导航；
/// - 若深链携带的 `serverId` 与当前实例不一致，弹窗确认是否切服或忽略。
class DeepLinkController extends Notifier<String?> {
  StreamSubscription<Uri>? _linkSub;
  bool _initialized = false;
  String? _lastInitialUri;
  ParsedDeepLink? _pending;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  String? build() {
    ref.listen<AuthStatus>(
      authControllerProvider.select((s) => s.status),
      (_, next) {
        if (next == AuthStatus.authenticated) {
          _tryConsumePending();
        }
      },
    );

    ref.listen<bool>(appLockLockedProvider, (_, locked) {
      if (!locked) {
        _tryConsumePending();
      }
    });

    ref.onDispose(() {
      _linkSub?.cancel();
      _linkSub = null;
    });

    return null;
  }

  /// 切服或退出时清空挂起的深链，避免旧实例通知跳进新实例。
  void clearPending() {
    _pending = null;
    state = null;
  }

  Future<void> initialize() async {
    if (_initialized || !_isMobilePlatform) return;
    _initialized = true;
    final appLinks = AppLinks();

    try {
      final initial = await appLinks.getInitialLink();
      if (initial != null) {
        final key = initial.toString();
        if (key != _lastInitialUri) {
          _lastInitialUri = key;
          handleUri(initial);
        }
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
    final parsed = parseSubstrackerDeepLinkDetails(uri);
    if (parsed != null) {
      _dispatch(parsed);
    }
  }

  void handleRawPayload(String? raw) {
    final parsed = parseSubstrackerDeepLinkDetailsString(raw);
    if (parsed != null) {
      _dispatch(parsed);
    }
  }

  void _dispatch(ParsedDeepLink parsed) {
    _pending = parsed;
    state = parsed.route;
    _tryConsumePending();
  }

  void _tryConsumePending() {
    final pending = _pending;
    if (pending == null) return;
    final auth = ref.read(authControllerProvider);
    final locked = ref.read(appLockLockedProvider);
    if (auth.status != AuthStatus.authenticated || locked) {
      return;
    }
    _pending = null;
    state = null;

    final targetServerId = pending.serverId;
    final activeServerId = auth.activeProfile?.id;
    if (targetServerId != null &&
        activeServerId != null &&
        targetServerId != activeServerId) {
      Future.microtask(
        () => _handleServerMismatch(pending, targetServerId),
      );
      return;
    }
    Future.microtask(() => ref.read(appRouterProvider).go(pending.route));
  }

  Future<void> _handleServerMismatch(
    ParsedDeepLink pending,
    String targetServerId,
  ) async {
    final auth = ref.read(authControllerProvider);
    final matched = auth.profiles
        .where((p) => p.id == targetServerId)
        .toList();
    final ctx = rootNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;

    if (matched.isEmpty) {
      ScaffoldMessenger.of(ctx).showSnackBar(
        const SnackBar(content: Text('该通知对应的服务器实例已不在本机列表中')),
      );
      return;
    }

    final targetProfile = matched.first;
    final switchConfirmed = await showDialog<bool>(
      context: ctx,
      builder: (dCtx) => AlertDialog(
        title: const Text('切换服务器实例'),
        content: Text(
          '此通知来自实例「${targetProfile.name}」，当前活动实例为「${auth.activeProfile?.name ?? '-'}」。是否切换并打开目标页面？',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(dCtx).pop(false),
            child: const Text('忽略'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dCtx).pop(true),
            child: const Text('切换并打开'),
          ),
        ],
      ),
    );
    if (switchConfirmed == true) {
      await ref.read(authControllerProvider.notifier).switchServer(targetProfile);
      ref.read(appRouterProvider).go(pending.route);
    }
  }
}

final deepLinkControllerProvider =
    NotifierProvider<DeepLinkController, String?>(DeepLinkController.new);
