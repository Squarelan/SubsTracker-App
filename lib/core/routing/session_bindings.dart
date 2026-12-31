import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/request_ticket.dart';
import '../../features/auth/app_lock_controller.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/auth/session_effects.dart';
import '../../features/auth/session_scope.dart';
import '../../features/notifications/local_notification_service.dart';
import '../../features/subscriptions/icon_sync_store.dart';
import '../../features/subscriptions/unknown_write_tracker.dart';
import '../../features/widgets/widget_privacy.dart';
import '../../features/widgets/widget_sync_service.dart';
import '../domain/widget_snapshot.dart';
import 'app_router.dart';
import 'deep_link_controller.dart';

const MethodChannel _kBackgroundRefreshChannel =
    MethodChannel('dev.sqdevs.substracker/background_refresh');

/// 原生网络恢复事件通道（Android ConnectivityManager.NetworkCallback 触发）。
const MethodChannel kNetworkEventsChannel =
    MethodChannel('dev.sqdevs.substracker/network_events');

Future<void> _flushIconsFromWidgetRef(
  WidgetRef ref, {
  bool Function()? isMounted,
}) async {
  final authStatus = ref.read(authControllerProvider).status;
  final stamp = ref.read(activeSessionStampProvider);
  final bootstrap = ref.read(bootstrapControllerProvider).data;
  final repo = ref.read(subscriptionRepositoryProvider);
  if (authStatus != AuthStatus.authenticated ||
      stamp == null ||
      bootstrap == null ||
      !bootstrap.supportsSubscriptionIcons ||
      repo == null) {
    return;
  }
  final store = ref.read(iconSyncStoreProvider);
  if (store.listPending(stamp.serverId).isEmpty) return;
  final summary = await store.flushPending(
    stamp.serverId,
    repo,
    expectedStamp: stamp,
    readCurrentStamp: () => ref.read(activeSessionStampProvider),
  );
  if ((isMounted?.call() ?? true) &&
      !summary.skipped &&
      (summary.applied > 0 || summary.conflicts > 0)) {
    ref.read(iconRevisionTickProvider.notifier).bump();
  }
}

Future<void> _flushIconsIfEligible(Ref ref, SessionStamp stamp) async {
  final bootstrap = ref.read(bootstrapControllerProvider).data;
  if (bootstrap == null || !bootstrap.supportsSubscriptionIcons) return;
  final repo = ref.read(subscriptionRepositoryProvider);
  if (repo == null) return;
  final store = ref.read(iconSyncStoreProvider);
  if (store.listPending(stamp.serverId).isEmpty) return;
  final summary = await store.flushPending(
    stamp.serverId,
    repo,
    expectedStamp: stamp,
    readCurrentStamp: () => ref.read(activeSessionStampProvider),
  );
  if (!summary.skipped && (summary.applied > 0 || summary.conflicts > 0)) {
    ref.read(iconRevisionTickProvider.notifier).bump();
  }
}

/// 创建全局单一所有者的会话副作用处理器：
/// 统一协调 C 的提醒排程对账、N 的小组件隐私同步与清空，以及深链队列重置。
SessionEffectsCallback buildSessionEffectsHandler(Ref ref) {
  return (SessionEffectEvent event) {
    final reconciler = ref.read(appScheduleReconcilerProvider);
    final widgets = ref.read(widgetSyncServiceProvider);
    final deepLinks = ref.read(deepLinkControllerProvider.notifier);

    switch (event.kind) {
      case SessionEventKind.loggedIn:
        final stamp = event.stamp;
        if (stamp != null) {
          reconciler.setActiveSession(stamp.serverId, stamp.epoch);
          unawaited(_flushIconsIfEligible(ref, stamp));
        }
      case SessionEventKind.switched:
        deepLinks.clearPending(preserveConfirmedSwitch: true);
        final router = ref.read(appRouterProvider);
        if (router.routerDelegate.currentConfiguration.uri.path
            .startsWith('/subscriptions/')) {
          router.go('/subscriptions');
        }
        final prev = event.previousServerId;
        if (prev != null && prev.isNotEmpty) {
          ref.read(requestTicketAllocatorProvider).clearForServer(prev);
          ref.read(unknownWriteTrackerProvider).clearForServer(prev);
          unawaited(reconciler.clearForServer(prev));
        }
        final stamp = event.stamp;
        if (stamp != null) {
          reconciler.setActiveSession(stamp.serverId, stamp.epoch);
        }
        unawaited(widgets.clear());
      case SessionEventKind.loggedOut:
      case SessionEventKind.removed:
      case SessionEventKind.unauthorized:
        deepLinks.clearPending();
        ref.read(requestTicketAllocatorProvider).clear();
        if (event.previousServerId != null &&
            event.previousServerId!.isNotEmpty) {
          ref
              .read(unknownWriteTrackerProvider)
              .clearForServer(event.previousServerId!);
          if (event.kind == SessionEventKind.removed) {
            unawaited(
              ref
                  .read(iconSyncStoreProvider)
                  .clearForServer(event.previousServerId!),
            );
          }
        } else {
          ref.read(unknownWriteTrackerProvider).clearAll();
        }
        final logoutRouter = ref.read(appRouterProvider);
        if (logoutRouter.routerDelegate.currentConfiguration.uri.path
            .startsWith('/subscriptions/')) {
          logoutRouter.go('/subscriptions');
        }
        reconciler.setActiveSession(null, 0);
        if (event.previousServerId != null &&
            event.previousServerId!.isNotEmpty) {
          unawaited(reconciler.clearForServer(event.previousServerId!));
        } else {
          unawaited(reconciler.clearAll());
        }
        unawaited(widgets.clear());
      case SessionEventKind.refreshedBootstrap:
        final bootstrap = event.bootstrap;
        final stamp = event.stamp;
        if (bootstrap == null || stamp == null) return null;
        if (bootstrap.supportsSubscriptionIcons) {
          unawaited(_flushIconsIfEligible(ref, stamp));
        }
        final lockEnabled = ref.read(appLockControllerProvider);
        final profile = ref.read(authControllerProvider).activeProfile;
        final dashboard = ref.read(dashboardControllerProvider).stats;
        unawaited(
          widgets.sync(
            WidgetSnapshot.fromAppData(
              bootstrap: bootstrap,
              dashboard: dashboard,
              serverId: profile?.id,
              serverName: profile?.name,
              privacyPolicy:
                  WidgetPrivacyPolicy(hideSensitiveDetails: lockEnabled),
            ),
          ),
        );
        return reconciler.reconcile(
          serverId: stamp.serverId,
          epoch: stamp.epoch,
          subscriptions: bootstrap.subscriptions,
          notificationHours: bootstrap.config.notificationHours,
          timezone: bootstrap.timezone,
          notifyEveryAllowedHour: bootstrap.config.notifyEveryAllowedHour,
        );
      case SessionEventKind.refreshedDashboard:
        final bootstrap = ref.read(bootstrapControllerProvider).data;
        final dashboard = event.dashboard;
        if (bootstrap == null || dashboard == null) return null;
        final lockEnabled = ref.read(appLockControllerProvider);
        final profile = ref.read(authControllerProvider).activeProfile;
        unawaited(
          widgets.sync(
            WidgetSnapshot.fromAppData(
              bootstrap: bootstrap,
              dashboard: dashboard,
              serverId: profile?.id,
              serverName: profile?.name,
              privacyPolicy:
                  WidgetPrivacyPolicy(hideSensitiveDetails: lockEnabled),
            ),
          ),
        );
    }
    return null;
  };
}

/// 挂载于根部的生命周期与原生后台刷新监听器。
class SessionBindings extends ConsumerStatefulWidget {
  const SessionBindings({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SessionBindings> createState() => _SessionBindingsState();
}

class _SessionBindingsState extends ConsumerState<SessionBindings>
    with WidgetsBindingObserver {
  bool _channelAttached = false;
  bool _networkChannelAttached = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachNetworkEvents();
    Future.microtask(_attachIosBackgroundRefresh);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_flushIconsFromWidgetRef(ref, isMounted: () => mounted));
  }

  void _attachNetworkEvents() {
    if (_networkChannelAttached || kIsWeb) return;
    _networkChannelAttached = true;
    kNetworkEventsChannel.setMethodCallHandler((call) async {
      if (call.method == 'networkRegained') {
        await _flushIconsFromWidgetRef(ref, isMounted: () => mounted);
        return true;
      }
      return null;
    });
  }

  void _attachIosBackgroundRefresh() {
    if (_channelAttached ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    _channelAttached = true;
    _kBackgroundRefreshChannel.setMethodCallHandler((call) async {
      if (call.method == 'backgroundRefresh') {
        final status = ref.read(authControllerProvider).status;
        if (status != AuthStatus.authenticated) return false;
        await ref.read(bootstrapControllerProvider.notifier).refresh();
        return true;
      }
      return null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_networkChannelAttached) {
      kNetworkEventsChannel.setMethodCallHandler(null);
    }
    if (_channelAttached) {
      _kBackgroundRefreshChannel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 监听应用锁开关变更，立即同步桌面小组件脱敏策略。
    ref.listen<bool>(appLockControllerProvider, (_, lockEnabled) {
      final bootstrap = ref.read(bootstrapControllerProvider).data;
      if (bootstrap == null) return;
      final profile = ref.read(authControllerProvider).activeProfile;
      final dashboard = ref.read(dashboardControllerProvider).stats;
      unawaited(
        ref.read(widgetSyncServiceProvider).sync(
              WidgetSnapshot.fromAppData(
                bootstrap: bootstrap,
                dashboard: dashboard,
                serverId: profile?.id,
                serverName: profile?.name,
                privacyPolicy:
                    WidgetPrivacyPolicy(hideSensitiveDetails: lockEnabled),
              ),
            ),
      );
    });
    return widget.child;
  }
}
