import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../auth/app_lock_controller.dart';
import '../auth/auth_controller.dart';
import '../notifications/local_notification_service.dart';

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final themeSettings = ref.watch(themeControllerProvider);
    final bootstrap = ref.watch(bootstrapControllerProvider).data;
    final lockEnabled = ref.watch(appLockControllerProvider);
    final localNotifyEnabled = ref.watch(localNotificationsEnabledProvider);
    final semantic = context.semantic;
    final active = auth.activeProfile;
    final cfg = bootstrap?.config;
    final enabledCount = cfg?.enabledNotifiers.length ?? 0;
    final showLunar = cfg?.showLunar ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
        children: [
          _SectionTitle('服务器与安全'),
          Card(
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
          ),
          const SizedBox(height: 20),
          _SectionTitle('调度、通知渠道与数据'),
          Card(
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
          ),
          const SizedBox(height: 20),
          _SectionTitle('外观与主题'),
          Card(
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
                    title: const Text('毛玻璃底栏'),
                    subtitle: const Text('开启后底部导航栏使用高斯模糊'),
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
          ),
          const SizedBox(height: 20),
          _SectionTitle('关于'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('SubsTracker App'),
              subtitle: Text(
                '客户端 v1.0.0 · 服务端 v${bootstrap?.version.isNotEmpty == true ? bootstrap!.version : '-'}',
              ),
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: semantic.danger,
              side: BorderSide(color: semantic.danger.withValues(alpha: 0.4)),
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              HapticFeedback.lightImpact();
              ref.read(authControllerProvider.notifier).logout();
            },
            icon: const Icon(Icons.logout_rounded),
            label: const Text('退出当前实例'),
          ),
        ],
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
