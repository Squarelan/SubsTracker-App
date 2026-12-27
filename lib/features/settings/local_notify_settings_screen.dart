import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/date_utils.dart';
import '../../core/domain/local_reminder_scheduler.dart';
import '../../core/domain/widget_snapshot.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../auth/app_lock_controller.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import '../notifications/local_notification_service.dart';
import '../widgets/widget_privacy.dart';
import '../widgets/widget_sync_service.dart';

class LocalNotifySettingsScreen extends ConsumerStatefulWidget {
  const LocalNotifySettingsScreen({super.key});

  @override
  ConsumerState<LocalNotifySettingsScreen> createState() =>
      _LocalNotifySettingsScreenState();
}

class _LocalNotifySettingsScreenState
    extends ConsumerState<LocalNotifySettingsScreen> with WidgetsBindingObserver {
  DeviceNotificationHealth _health = const DeviceNotificationHealth();
  bool _checkingHealth = false;
  bool _syncing = false;
  bool _sendingTest = false;
  int? _lastScheduledCount;
  String? _lastStatusNote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(_refreshHealth);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshHealth();
    }
  }

  Future<void> _refreshHealth() async {
    if (!mounted) return;
    setState(() => _checkingHealth = true);
    final health =
        await ref.read(localNotificationServiceProvider).checkDeviceHealth();
    if (!mounted) return;
    setState(() {
      _health = health;
      _checkingHealth = false;
    });
  }

  Future<void> _toggleEnabled(bool value) async {
    HapticFeedback.selectionClick();
    final service = ref.read(localNotificationServiceProvider);
    final notifier = ref.read(localNotificationsEnabledProvider.notifier);

    if (value) {
      await service.requestPermissions();
      await notifier.setEnabled(true);
      await _resyncLocalReminders(showFeedback: true);
      await _refreshHealth();
    } else {
      await notifier.setEnabled(false);
      if (!mounted) return;
      setState(() {
        _lastScheduledCount = 0;
        _lastStatusNote = '已关闭本机提醒并撤销待发队列（不影响远端渠道）';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已关闭本地通知并清空待发队列')),
      );
    }
  }

  Future<void> _resyncLocalReminders({bool showFeedback = false}) async {
    if (!ref.read(localNotificationsEnabledProvider)) return;
    final bootstrap = ref.read(bootstrapControllerProvider).data;
    final stamp = ref.read(activeSessionStampProvider);
    if (bootstrap == null || stamp == null) return;
    final reconciler = ref.read(appScheduleReconcilerProvider);
    final result = await reconciler.reconcile(
      serverId: stamp.serverId,
      epoch: stamp.epoch,
      subscriptions: bootstrap.subscriptions,
      notificationHours: bootstrap.config.notificationHours,
      timezone: bootstrap.timezone,
      notifyEveryAllowedHour: bootstrap.config.notifyEveryAllowedHour,
    );
    if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
    setState(() {
      _lastScheduledCount = result.scheduledCount;
      _lastStatusNote = result.skipped
          ? '已跳过排程（原因：${result.reason ?? 'unknown'}）'
          : (result.failedCount > 0
              ? '已排 ${result.scheduledCount} 条，失败 ${result.failedCount} 条'
              : '已成功重排 ${result.scheduledCount} 条提醒');
    });
    if (showFeedback) {
      final service = ref.read(localNotificationServiceProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            !service.isMobilePlatform
                ? '当前平台仅支持预览提醒计划（共生成队列）'
                : (result.skipped
                    ? '未重排：${result.reason ?? '当前已关闭或会话变化'}'
                    : (result.failedCount > 0
                        ? '已排 ${result.scheduledCount} 条，失败 ${result.failedCount} 条'
                        : '已重排 ${result.scheduledCount} 条本地定时提醒')),
          ),
        ),
      );
    }
  }

  Future<void> _sendTest() async {
    setState(() => _sendingTest = true);
    try {
      final service = ref.read(localNotificationServiceProvider);
      await service.requestPermissions();
      await service.sendLocalTestNotification();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              service.isMobilePlatform
                  ? '已发送本地测试通知（点击可跳日志中心）'
                  : '当前非移动端环境，跳过系统弹窗',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('发送失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sendingTest = false);
    }
  }

  Future<void> _syncWidgets() async {
    final bootstrap = ref.read(bootstrapControllerProvider).data;
    if (bootstrap == null) return;
    final auth = ref.read(authControllerProvider);
    final lockEnabled = ref.read(appLockControllerProvider);
    setState(() => _syncing = true);
    try {
      final dashboard = ref.read(dashboardControllerProvider).stats;
      final snapshot = WidgetSnapshot.fromAppData(
        bootstrap: bootstrap,
        dashboard: dashboard,
        serverId: auth.activeProfile?.id,
        serverName: auth.activeProfile?.name,
        privacyPolicy: WidgetPrivacyPolicy(hideSensitiveDetails: lockEnabled),
      );
      final ok = await ref.read(widgetSyncServiceProvider).sync(snapshot);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ok ? '已刷新桌面小组件数据' : '当前平台无需同步小组件'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openSettings(String target) async {
    await ref.read(localNotificationServiceProvider).openSystemSettings(target);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(localNotificationsEnabledProvider);
    final bootstrap = ref.watch(bootstrapControllerProvider).data;
    final service = ref.watch(localNotificationServiceProvider);
    final reconciler = ref.watch(appScheduleReconcilerProvider);
    final semantic = context.semantic;
    final maxSlots = service.platformMaxSlots;
    final timezone = bootstrap?.timezone ?? 'Asia/Shanghai';
    final previewPlan = bootstrap == null
        ? const <ScheduledLocalReminder>[]
        : buildLocalReminderPlan(
            subscriptions: bootstrap.subscriptions,
            notificationHours: bootstrap.config.notificationHours,
            timezone: timezone,
            now: DateTime.now().toUtc(),
            maxSlots: maxSlots,
            notifyEveryAllowedHour: bootstrap.config.notifyEveryAllowedHour,
          );
    final syncCount = _lastScheduledCount ?? reconciler.lastScheduledCount;
    final lastSync = reconciler.lastSyncAt;
    final syncLabel = lastSync == null
        ? '尚未同步'
        : '${lastSync.month.toString().padLeft(2, '0')}-${lastSync.day.toString().padLeft(2, '0')} '
            '${lastSync.hour.toString().padLeft(2, '0')}:${lastSync.minute.toString().padLeft(2, '0')}';

    final hPad = context.contentHorizontalPadding;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          MiuixCollapsingHeaderSliver(
            title: '本地通知与小组件',
            horizontalPadding: hPad,
            forceCompact: context.isCompactLandscape,
            leading: GlassIconButton(
              tooltip: '返回',
              icon: Icons.arrow_back_rounded,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            actions: [
              GlassIconButton(
                tooltip: '刷新健康状态',
                icon: Icons.refresh_rounded,
                onPressed: _checkingHealth ? null : _refreshHealth,
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 860,
              child: Padding(
                padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
            SectionGroup(
              title: '提醒控制',
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: const Text('启用本机精准到期提醒'),
                  subtitle: Text(
                    service.isIOS
                        ? '滚动预排未来 60 条通知，并借助后台刷新补充'
                        : '使用系统精确闹钟，支持开机恢复（上限 120 条）',
                  ),
                  value: enabled,
                  onChanged: _toggleEnabled,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: Text(
                    '上次同步：$syncLabel · 已排数量：$syncCount 条'
                    '${_lastStatusNote != null ? '\n$_lastStatusNote' : ''}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: semantic.secondaryText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _sendingTest ? null : _sendTest,
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: const Text('发送本地测试通知'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('resync_local_reminders_button'),
                        onPressed: enabled
                            ? () => _resyncLocalReminders(showFeedback: true)
                            : null,
                        icon: const Icon(Icons.sync_rounded, size: 18),
                        label: Text(
                          _lastScheduledCount != null
                              ? '重排提醒（$_lastScheduledCount）'
                              : '立即重排提醒',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _syncing ? null : _syncWidgets,
                        icon: const Icon(Icons.widgets_outlined, size: 18),
                        label: const Text('同步桌面小组件'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SectionGroup(
              title: '设备权限与保活自检',
              children: [
                _HealthRow(
                  icon: Icons.mark_email_read_outlined,
                  title: '系统通知权限',
                  ok: _health.notificationsEnabled,
                  isUnknown: _health.isUnknown,
                  okText: '已允许',
                  failText: '未开启（点击去设置恢复）',
                  onFix: service.isMobilePlatform
                      ? () => _openSettings('notifications')
                      : null,
                ),
                if (service.isAndroid || _health.platform == 'android') ...[
                  _HealthRow(
                    icon: Icons.alarm_on_outlined,
                    title: '精确闹钟权限',
                    ok: _health.exactAlarmsAllowed,
                    isUnknown: _health.isUnknown,
                    okText: '已允许',
                    failText: '受限（已降级为近似闹钟，触发可能延迟）',
                    onFix: () => _openSettings('exact_alarm'),
                  ),
                  _HealthRow(
                    icon: Icons.battery_charging_full_outlined,
                    title: '忽略电池优化',
                    ok: _health.ignoringBatteryOptimizations,
                    isUnknown: _health.isUnknown,
                    okText: '已豁免',
                    failText: '建议设为无限制防杀后台',
                    onFix: () => _openSettings('battery'),
                  ),
                ],
                if (service.isIOS)
                  ListTile(
                    leading: Icon(
                      Icons.info_outline_rounded,
                      color: semantic.secondaryText,
                    ),
                    title: const Text('iOS 后台滚动续排说明'),
                    subtitle: const Text(
                      '系统限制单个 App 最多保留 60 条待发本地通知。每次打开 App 或触发系统后台刷新时会自动补充最新队列。',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            SectionGroup(
              title: '待触发提醒预览（前 10 条 / 共 ${previewPlan.length} 条）',
              children: [
                if (previewPlan.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '当前没有待触发的未来提醒',
                      style: TextStyle(color: semantic.secondaryText),
                    ),
                  )
                else
                  for (var i = 0; i < previewPlan.length && i < 10; i++)
                    _ReminderPreviewTile(
                      item: previewPlan[i],
                      timezone: timezone,
                    ),
              ],
            ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({
    required this.icon,
    required this.title,
    required this.ok,
    required this.isUnknown,
    required this.okText,
    required this.failText,
    this.onFix,
  });

  final IconData icon;
  final String title;
  final bool ok;
  final bool isUnknown;
  final String okText;
  final String failText;
  final VoidCallback? onFix;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final color = isUnknown
        ? semantic.secondaryText
        : (ok ? semantic.online : semantic.amber);
    final statusText = isUnknown ? '检测状态未知' : (ok ? okText : failText);
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(title),
      subtitle: Text(
        statusText,
        style: TextStyle(color: color, fontSize: 12.5),
      ),
      trailing: (!isUnknown && !ok && onFix != null)
          ? TextButton(
              onPressed: onFix,
              child: const Text('去设置'),
            )
          : Icon(
              isUnknown
                  ? Icons.help_outline_rounded
                  : (ok
                      ? Icons.check_circle_outline_rounded
                      : Icons.warning_amber_rounded),
              color: color,
              size: 20,
            ),
    );
  }
}

class _ReminderPreviewTile extends StatelessWidget {
  const _ReminderPreviewTile({
    required this.item,
    required this.timezone,
  });

  final ScheduledLocalReminder item;
  final String timezone;

  @override
  Widget build(BuildContext context) {
    final local = dateInTimezone(item.scheduledAtUtc, timezone);
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final dateStr = formatDateInTimezone(item.scheduledAtUtc, timezone);
    return ListTile(
      dense: true,
      leading: const Icon(Icons.schedule_rounded, size: 20),
      title: Text(
        item.body,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '$dateStr $hh:$mm ($timezone) · ${item.title}',
        style: TextStyle(
          fontSize: 12,
          color: context.semantic.tertiaryText,
        ),
      ),
    );
  }
}
