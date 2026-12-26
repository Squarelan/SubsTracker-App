import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/brand_icon.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/app_lock_controller.dart';
import '../auth/auth_controller.dart';
import '../notifications/local_notification_service.dart';
import '../update/update_service.dart';
import '../update/update_sheet.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _toggleShowLunar(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    try {
      await repo.updateConfig({'SHOW_LUNAR': value});
      await ref.read(bootstrapControllerProvider.notifier).refresh();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('更新失败：$e')));
      }
    }
  }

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

  Future<void> _confirmRemoveServer(
    BuildContext context,
    WidgetRef ref,
    String id,
    String name,
  ) async {
    final semantic = context.semantic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除服务器实例'),
        content: Text('确定从本地移除实例「$name」及其缓存凭证吗？（不会影响服务端数据）'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: semantic.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authControllerProvider.notifier).removeServer(id);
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
    final themeSettings = ref.watch(themeControllerProvider);
    final bootstrap = ref.watch(bootstrapControllerProvider).data;
    final lockEnabled = ref.watch(appLockControllerProvider);
    final localNotifyEnabled = ref.watch(localNotificationsEnabledProvider);
    final updateState = ref.watch(updateControllerProvider);
    final appVersion = ref.watch(appVersionProvider).value ?? '1.0.0';
    final semantic = context.semantic;
    final active = auth.activeProfile;
    final cfg = bootstrap?.config;
    final enabledCount = cfg?.enabledNotifiers.length ?? 0;
    final showLunar = cfg?.showLunar ?? false;
    final glassSubtitle = (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
        ? 'iOS 原生 Liquid Glass 材质（支持悬浮胶囊栏与抽屉）'
        : 'Android 专用 Impeller 折射着色器（自动回退磨砂模糊）';

    final serverCard = Card(
      child: Column(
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
            trailing: active == null
                ? null
                : IconButton(
                    tooltip: '移除实例',
                    icon: Icon(Icons.delete_outline_rounded,
                        size: 20, color: semantic.tertiaryText),
                    onPressed: () => _confirmRemoveServer(
                      context,
                      ref,
                      active.id,
                      active.name,
                    ),
                  ),
          ),
          if (auth.profiles.length > 1) ...[
            Divider(height: 1, color: semantic.border),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: auth.profiles.map((p) {
                  final isCurrent = p.id == active?.id;
                  return ChoiceChip(
                    label: Text(p.name),
                    selected: isCurrent,
                    onSelected: isCurrent
                        ? null
                        : (_) {
                            HapticFeedback.selectionClick();
                            ref
                                .read(authControllerProvider.notifier)
                                .switchServer(p);
                          },
                  );
                }).toList(),
              ),
            ),
          ],
          Divider(height: 1, color: semantic.border),
          ListTile(
            leading: const Icon(Icons.manage_accounts_outlined),
            title: const Text('管理员账号与密码'),
            subtitle: cfg?.isDefaultPassword == true
                ? Text(
                    '当前仍为默认密码，建议立即修改',
                    style: TextStyle(color: semantic.amber, fontSize: 12),
                  )
                : const Text('修改后自动无感续签 Bearer 会话'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/settings/account'),
          ),
          Divider(height: 1, color: semantic.border),
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint_rounded),
            title: const Text('Face ID / 指纹应用锁'),
            subtitle: const Text('冷启动及后台超过 5 秒重新解锁'),
            value: lockEnabled,
            onChanged: (v) => _toggleBiometric(context, ref, v),
          ),
        ],
      ),
    );

    final systemCard = Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('通知渠道（11）'),
            subtitle: Text('已启用 $enabledCount 个渠道'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/settings/channels'),
          ),
          Divider(height: 1, color: semantic.border),
          ListTile(
            leading: const Icon(Icons.phonelink_ring_outlined),
            title: const Text('本地通知与小组件'),
            subtitle: Text(
              localNotifyEnabled ? '本机提醒已启用 · 含健康自检' : '本机提醒未启用 · 点击配置',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/settings/local-notify'),
          ),
          Divider(height: 1, color: semantic.border),
          ListTile(
            leading: const Icon(Icons.schedule_rounded),
            title: const Text('时区与分钟级发送时段'),
            subtitle: Text(cfg?.timezone ?? 'Asia/Shanghai'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/settings/schedule'),
          ),
          Divider(height: 1, color: semantic.border),
          ListTile(
            leading: const Icon(Icons.hub_outlined),
            title: const Text('MCP 与第三方 API'),
            subtitle: Text(
              cfg?.mcpEnabled == false ? 'MCP 已关闭' : 'MCP 已启用',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/settings/mcp'),
          ),
          Divider(height: 1, color: semantic.border),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('备份与恢复'),
            subtitle: const Text('导出 / 导入 JSON 备份（合并或覆盖）'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/settings/backup'),
          ),
        ],
      ),
    );

    final appearanceCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.system,
                  label: Text('跟随系统'),
                  icon: Icon(Icons.brightness_auto_outlined, size: 16),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  label: Text('浅色'),
                  icon: Icon(Icons.light_mode_outlined, size: 16),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  label: Text('深色'),
                  icon: Icon(Icons.dark_mode_outlined, size: 16),
                ),
              ],
              selected: {themeSettings.themeMode},
              onSelectionChanged: (selection) {
                HapticFeedback.selectionClick();
                ref
                    .read(themeControllerProvider.notifier)
                    .setThemeMode(selection.first);
              },
            ),
            const SizedBox(height: 14),
            Text(
              '配色预设',
              style: TextStyle(
                fontSize: 12.5,
                color: semantic.secondaryText,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: AppThemePreset.values.map((preset) {
                final selected = themeSettings.preset == preset;
                return ChoiceChip(
                  avatar: CircleAvatar(
                    backgroundColor: preset.accent,
                    radius: 8,
                  ),
                  label: Text(preset.label),
                  selected: selected,
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    ref
                        .read(themeControllerProvider.notifier)
                        .setPreset(preset);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('液态玻璃效果'),
              subtitle: Text(glassSubtitle),
              value: themeSettings.glassEnabled,
              onChanged: (val) {
                HapticFeedback.selectionClick();
                ref
                    .read(themeControllerProvider.notifier)
                    .setGlassEnabled(val);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('列表默认显示农历'),
              subtitle: const Text('同步至服务端 SHOW_LUNAR 设置'),
              value: showLunar,
              onChanged: (val) => _toggleShowLunar(context, ref, val),
            ),
          ],
        ),
      ),
    );

    final aboutCard = Card(
      child: Column(
        children: [
          ListTile(
            leading: const BrandIcon(size: 32),
            title: const Text('SubsTracker App'),
            subtitle: Text(
              '客户端 v$appVersion · 服务端 v${bootstrap?.version.isNotEmpty == true ? bootstrap!.version : '-'}',
            ),
          ),
          Divider(height: 1, color: semantic.border),
          ListTile(
            leading: Icon(
              updateState.info?.hasUpdate == true
                  ? Icons.new_releases_rounded
                  : Icons.system_update_outlined,
              color: updateState.info?.hasUpdate == true
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            title: const Text('检查更新'),
            subtitle: Text(
              updateState.isChecking
                  ? '正在检查 GitHub 最新发行版...'
                  : (updateState.info?.hasUpdate == true
                      ? '发现新版本 v${updateState.info!.latestVersion}'
                      : '点击检查 GitHub 最新发行版'),
              style: updateState.info?.hasUpdate == true
                  ? TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
            trailing: updateState.isChecking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : (updateState.info?.hasUpdate == true
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '新版本',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      )
                    : const Icon(Icons.chevron_right_rounded)),
            onTap: updateState.isChecking
                ? null
                : () => _checkUpdates(context, ref),
          ),
        ],
      ),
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
                  4,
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
                            const _SectionTitle('服务器与安全'),
                            serverCard,
                            const SizedBox(height: 20),
                            const _SectionTitle('调度、通知渠道与数据'),
                            systemCard,
                          ],
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _SectionTitle('外观与主题'),
                            appearanceCard,
                            const SizedBox(height: 20),
                            const _SectionTitle('关于'),
                            aboutCard,
                            const SizedBox(height: 20),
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
                4,
                hPad,
                context.contentBottomPadding,
              ),
              children: [
                const _SectionTitle('服务器与安全'),
                serverCard,
                const SizedBox(height: 20),
                const _SectionTitle('调度、通知渠道与数据'),
                systemCard,
                const SizedBox(height: 20),
                const _SectionTitle('外观与主题'),
                appearanceCard,
                const SizedBox(height: 20),
                const _SectionTitle('关于'),
                aboutCard,
                const SizedBox(height: 20),
                logoutButton,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: context.semantic.tertiaryText,
        ),
      ),
    );
  }
}
