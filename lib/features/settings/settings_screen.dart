import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/brand_icon.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../auth/app_lock_controller.dart';
import '../auth/auth_controller.dart';
import '../notifications/local_notification_service.dart';
import '../update/update_service.dart';
import '../update/update_sheet.dart';
import 'widgets/appearance_panel.dart';
import 'widgets/server_picker.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _toggleBiometric(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final err =
        await ref.read(appLockControllerProvider.notifier).setEnabled(value);
    if (err != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  Future<void> _checkUpdates(BuildContext context, WidgetRef ref) async {
    final info = await ref
        .read(updateControllerProvider.notifier)
        .checkForUpdates(silent: false);
    if (!context.mounted) return;
    final state = ref.read(updateControllerProvider);
    if (info != null) {
      if (info.hasUpdate) {
        await showAppUpdateSheet(context, ref, info);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('当前已是最新版本 (v${info.currentVersion})')),
        );
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('检查更新失败：${state.error ?? '网络异常'}'),
        action: SnackBarAction(
          label: '去 Releases',
          onPressed: () => openExternalUrl(context, kReleasesPageUrl),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final bootstrapState = ref.watch(bootstrapControllerProvider);
    final bootstrap = bootstrapState.data;
    final lockEnabled = ref.watch(appLockControllerProvider);
    final localNotifyEnabled = ref.watch(localNotificationsEnabledProvider);
    final updateState = ref.watch(updateControllerProvider);
    final appVersion = ref.watch(appVersionProvider).value ?? '1.0.0';
    final semantic = context.semantic;
    final primary = Theme.of(context).colorScheme.primary;
    final active = auth.activeProfile;
    final cfg = bootstrap?.config;
    final configLoaded = cfg != null;
    final enabledCount = cfg?.enabledNotifiers.length ?? 0;
    final hasUpdate = updateState.hasUnignoredUpdate;

    final accountGroup = SectionGroup(
      title: '账号与服务器',
      children: [
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: Text(active?.name ?? '未连接实例'),
          subtitle: Text(
            active == null
                ? '请登录'
                : '${active.baseUrl}\n账号：${active.username}'
                    '${bootstrap?.version.isNotEmpty == true ? ' · v${bootstrap!.version}' : ''}',
          ),
          isThreeLine: active != null,
          trailing: auth.profiles.length > 1
              ? TextButton.icon(
                  onPressed: () => showServerPickerSheet(
                    context: context,
                    profiles: auth.profiles,
                    activeProfile: active,
                    onSelect: (p) => ref
                        .read(authControllerProvider.notifier)
                        .switchServer(p),
                    onRemove: (p) => ref
                        .read(authControllerProvider.notifier)
                        .removeServer(p.id),
                    busy: auth.isSubmitting ||
                        auth.isSwitching ||
                        auth.isLoggingOut,
                  ),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text('切换'),
                )
              : (active == null
                  ? null
                  : IconButton(
                      tooltip: '移除实例',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: semantic.tertiaryText,
                      ),
                      onPressed: () async {
                        final ok = await confirmRemoveServerDialog(
                          context,
                          active,
                        );
                        if (ok) {
                          await ref
                              .read(authControllerProvider.notifier)
                              .removeServer(active.id);
                        }
                      },
                    )),
        ),
        ListTile(
          leading: const Icon(Icons.manage_accounts_outlined),
          title: const Text('管理员账号与密码'),
          subtitle: cfg?.isDefaultPassword == true
              ? Text(
                  '当前仍为默认密码，建议立即修改',
                  style: TextStyle(color: semantic.amber, fontSize: 12),
                )
              : Text(
                  configLoaded ? '修改后自动无感续签 Bearer 会话' : '正在加载配置…',
                ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/settings/account'),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fingerprint_rounded),
          title: const Text('Face ID / 指纹应用锁'),
          subtitle: const Text('冷启动及后台超过 5 秒重新解锁'),
          value: lockEnabled,
          onChanged: (v) => _toggleBiometric(context, ref, v),
        ),
      ],
    );

    final notifyGroup = SectionGroup(
      title: '通知与小组件',
      children: [
        ListTile(
          leading: const Icon(Icons.notifications_active_outlined),
          title: const Text('通知渠道'),
          subtitle: Text(
            configLoaded ? '已启用 $enabledCount / 11 个渠道' : '正在加载渠道状态…',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/settings/channels'),
        ),
        ListTile(
          leading: const Icon(Icons.phonelink_ring_outlined),
          title: const Text('本地通知与小组件'),
          subtitle: Text(
            localNotifyEnabled ? '本机提醒已启用 · 含健康自检' : '本机提醒未启用 · 点击配置',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/settings/local-notify'),
        ),
        ListTile(
          leading: const Icon(Icons.schedule_rounded),
          title: const Text('时区与分钟级发送时段'),
          subtitle: Text(configLoaded ? cfg.timezone : '正在加载时区…'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/settings/schedule'),
        ),
      ],
    );

    final appearanceGroup = SectionGroup(
      title: '外观',
      children: [
        AppearancePanel(
          showLunar: cfg?.showLunar ?? false,
          configLoaded: configLoaded,
        ),
      ],
    );

    final dataGroup = SectionGroup(
      title: '数据与集成',
      children: [
        ListTile(
          leading: const Icon(Icons.hub_outlined),
          title: const Text('MCP 与第三方 API'),
          subtitle: Text(
            !configLoaded
                ? '正在加载配置…'
                : (cfg.mcpEnabled ? 'MCP 已启用' : 'MCP 已关闭'),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/settings/mcp'),
        ),
        ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('备份与恢复'),
          subtitle: const Text('导出 / 导入 JSON 备份（合并或覆盖）'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/settings/backup'),
        ),
      ],
    );

    final aboutGroup = SectionGroup(
      title: '关于',
      children: [
        ListTile(
          leading: const BrandIcon(size: 32),
          title: const Text('SubsTracker App'),
          subtitle: Text(
            '客户端 v$appVersion · 服务端 v${bootstrap?.version.isNotEmpty == true ? bootstrap!.version : '-'}',
          ),
        ),
        ListTile(
          leading: Icon(
            hasUpdate
                ? Icons.new_releases_rounded
                : Icons.system_update_outlined,
            color: hasUpdate ? primary : null,
          ),
          title: const Text('检查更新'),
          subtitle: Text(
            updateState.isChecking
                ? '正在检查 GitHub 最新发行版...'
                : (hasUpdate
                    ? '发现新版本 v${updateState.info!.latestVersion}'
                    : '点击检查 GitHub 最新发行版'),
            style: hasUpdate
                ? TextStyle(color: primary, fontWeight: FontWeight.w600)
                : null,
          ),
          trailing: updateState.isChecking
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : (hasUpdate
                  ? Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '新版本',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: primary,
                        ),
                      ),
                    )
                  : const Icon(Icons.chevron_right_rounded)),
          onTap: updateState.isChecking
              ? null
              : () => _checkUpdates(context, ref),
        ),
      ],
    );

    final logoutButton = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: semantic.danger,
        side: BorderSide(color: semantic.danger.withValues(alpha: 0.4)),
        minimumSize: const Size(double.infinity, 48),
      ),
      onPressed: () {
        HapticFeedback.lightImpact();
        ref.read(authControllerProvider.notifier).logout();
      },
      icon: const Icon(Icons.logout_rounded),
      label: const Text('退出当前实例'),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: AdaptiveContentFrame(
        maxWidth: 1080,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hPad = context.contentHorizontalPadding;
            final isWide = constraints.maxWidth - hPad * 2 >= 820;

            if (isWide) {
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  8,
                  hPad,
                  context.contentBottomPadding,
                ),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            accountGroup,
                            const SizedBox(height: 18),
                            notifyGroup,
                            const SizedBox(height: 18),
                            dataGroup,
                          ],
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            appearanceGroup,
                            const SizedBox(height: 18),
                            aboutGroup,
                            const SizedBox(height: 18),
                            logoutButton,
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              );
            }

            return ListView(
              padding: EdgeInsets.fromLTRB(
                hPad,
                8,
                hPad,
                context.contentBottomPadding,
              ),
              children: [
                accountGroup,
                const SizedBox(height: 18),
                notifyGroup,
                const SizedBox(height: 18),
                appearanceGroup,
                const SizedBox(height: 18),
                dataGroup,
                const SizedBox(height: 18),
                aboutGroup,
                const SizedBox(height: 18),
                logoutButton,
              ],
            );
          },
        ),
      ),
    );
  }
}
