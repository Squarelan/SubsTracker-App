import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/navigation_preferences.dart';
import '../../core/widgets/adaptive_page_scaffold.dart';
import '../../core/widgets/brand_icon.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/preference_row.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../auth/app_lock_controller.dart';
import '../auth/auth_controller.dart';
import '../notifications/local_notification_service.dart';
import '../update/update_service.dart';
import '../update/update_sheet.dart';
import 'widgets/appearance_panel.dart';
import 'widgets/server_picker.dart';

/// P09 设置首页（Miuix V2）：
/// - 大标题与紧凑标题随滚动连续联动，进入子页再返回保持滚动位置；
/// - 重复点击底部/侧栏「设置」标签平滑回顶并展开标题；
/// - 五组摘要行严格按跳转、开关、危险语义统一交互；
/// - 底部留白统一消费 [ShellLayoutScope]。
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!_scrollCtrl.hasClients || _scrollCtrl.offset <= 0.5) return;
    _scrollCtrl.animateTo(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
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
  Widget build(BuildContext context) {
    ref.listen<int>(
      shellChromeProvider.select((s) => s.reselectCounts[3] ?? 0),
      (prev, next) {
        if (next > (prev ?? 0)) _scrollToTop();
      },
    );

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
    final hPad = context.contentHorizontalPadding;
    final bottomPad = ShellLayoutScope.maybeOf(context)?.contentBottomPadding ??
        context.contentBottomPadding;

    final accountGroup = SectionGroup(
      title: '账号与服务器',
      children: [
        SectionRow(
          leading: const SectionLeadingBadge(icon: Icons.dns_outlined),
          title: Text(active?.name ?? '未连接实例'),
          subtitle: Text(
            active == null
                ? '请登录'
                : '${active.baseUrl}\n账号：${active.username}'
                    '${bootstrap?.version.isNotEmpty == true ? ' · v${bootstrap!.version}' : ''}',
          ),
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
                    onEdit: ({
                      required original,
                      required alias,
                      required baseUrl,
                      required username,
                      required password,
                    }) =>
                        ref.read(authControllerProvider.notifier).editProfile(
                              original,
                              alias: alias,
                              baseUrl: baseUrl,
                              username: username,
                              password: password,
                            ),
                    busy: auth.isSubmitting ||
                        auth.isSwitching ||
                        auth.isLoggingOut,
                  ),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text('切换'),
                )
              : (active == null
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '编辑实例',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
                          ),
                          icon: Icon(
                            Icons.edit_outlined,
                            size: 19,
                            color: semantic.secondaryText,
                          ),
                          onPressed: () => showEditServerDialog(
                            context: context,
                            profile: active,
                            onSave: ({
                              required original,
                              required alias,
                              required baseUrl,
                              required username,
                              required password,
                            }) =>
                                ref
                                    .read(authControllerProvider.notifier)
                                    .editProfile(
                                      original,
                                      alias: alias,
                                      baseUrl: baseUrl,
                                      username: username,
                                      password: password,
                                    ),
                          ),
                        ),
                        IconButton(
                          tooltip: '移除实例',
                          constraints: const BoxConstraints(
                            minWidth: 44,
                            minHeight: 44,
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
                        ),
                      ],
                    )),
        ),
        PreferenceNavigationRow(
          leading:
              const SectionLeadingBadge(icon: Icons.manage_accounts_outlined),
          title: const Text('管理员账号与密码'),
          subtitle: cfg?.isDefaultPassword == true
              ? Text(
                  '当前仍为默认密码，建议立即修改',
                  style: TextStyle(color: semantic.amber, fontSize: 12.5),
                )
              : Text(
                  configLoaded ? '修改后自动无感续签 Bearer 会话' : '正在加载配置…',
                ),
          onTap: () => context.push('/settings/account'),
        ),
        PreferenceSwitchRow(
          leading: const SectionLeadingBadge(icon: Icons.fingerprint_rounded),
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
        PreferenceNavigationRow(
          leading: const SectionLeadingBadge(
            icon: Icons.notifications_active_outlined,
          ),
          title: const Text('通知渠道'),
          subtitle: Text(
            configLoaded ? '已启用 $enabledCount / 11 个渠道' : '正在加载渠道状态…',
          ),
          onTap: () => context.push('/settings/channels'),
        ),
        PreferenceNavigationRow(
          leading: const SectionLeadingBadge(
            icon: Icons.phonelink_ring_outlined,
          ),
          title: const Text('本地通知与小组件'),
          subtitle: Text(
            localNotifyEnabled ? '本机提醒已启用 · 含健康自检' : '本机提醒未启用 · 点击配置',
          ),
          onTap: () => context.push('/settings/local-notify'),
        ),
        PreferenceNavigationRow(
          leading: const SectionLeadingBadge(icon: Icons.schedule_rounded),
          title: const Text('时区与分钟级发送时段'),
          subtitle: Text(configLoaded ? cfg.timezone : '正在加载时区…'),
          onTap: () => context.push('/settings/schedule'),
        ),
      ],
    );

    final navPrefs = ref.watch(navigationPreferencesProvider);
    final presetText = switch (navPrefs.preset) {
      GlassPreset.clear => '通透',
      GlassPreset.frosted => '磨砂',
      GlassPreset.solid => '实色',
      GlassPreset.custom => '自定义',
    };
    final appearanceGroup = SectionGroup(
      title: '外观',
      children: [
        PreferenceNavigationRow(
          key: const Key('nav_glass_settings_entry'),
          leading: const SectionLeadingBadge(icon: Icons.auto_awesome_mosaic_outlined),
          title: const Text('底栏与液态玻璃'),
          subtitle: Text(
            '${navPrefs.floating ? '悬浮胶囊' : '贴底导航'} · $presetText · ${navPrefs.height}dp',
          ),
          onTap: () => context.push('/settings/navigation'),
        ),
        AppearancePanel(
          showLunar: cfg?.showLunar ?? false,
          configLoaded: configLoaded,
        ),
      ],
    );

    final dataGroup = SectionGroup(
      title: '数据与集成',
      children: [
        PreferenceNavigationRow(
          leading: const SectionLeadingBadge(icon: Icons.hub_outlined),
          title: const Text('MCP 与第三方 API'),
          subtitle: Text(
            !configLoaded
                ? '正在加载配置…'
                : (cfg.mcpEnabled ? 'MCP 已启用' : 'MCP 已关闭'),
          ),
          onTap: () => context.push('/settings/mcp'),
        ),
        PreferenceNavigationRow(
          key: const Key('settings_history_entry'),
          leading: const SectionLeadingBadge(icon: Icons.inventory_2_outlined),
          title: const Text('已归档与回收站'),
          subtitle: const Text('查看或恢复一次性过期订阅'),
          onTap: () => context.push('/subscriptions/history/archived'),
        ),
        PreferenceNavigationRow(
          leading: const SectionLeadingBadge(icon: Icons.backup_outlined),
          title: const Text('备份与恢复'),
          subtitle: const Text('导出 / 导入 JSON 备份（合并或覆盖）'),
          onTap: () => context.push('/settings/backup'),
        ),
      ],
    );

    final aboutGroup = SectionGroup(
      title: '关于',
      children: [
        SectionRow(
          leading: const BrandIcon(size: 32),
          title: const Text('SubsTracker App'),
          subtitle: Text(
            '客户端 v$appVersion · 服务端 v${bootstrap?.version.isNotEmpty == true ? bootstrap!.version : '-'}',
          ),
        ),
        PreferenceNavigationRow(
          leading: SectionLeadingBadge(
            icon: hasUpdate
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
                  : Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: semantic.tertiaryText,
                    )),
          onTap: updateState.isChecking
              ? null
              : () => _checkUpdates(context, ref),
        ),
      ],
    );

    final logoutGroup = SectionGroup(
      children: [
        PreferenceDangerRow(
          leading: SectionLeadingBadge(
            icon: Icons.logout_rounded,
            color: semantic.danger,
          ),
          title: const Text('退出当前实例'),
          subtitle: const Text('清除本机令牌与本地待发提醒，不影响远端数据'),
          onTap: () {
            HapticFeedback.lightImpact();
            ref.read(authControllerProvider.notifier).logout();
          },
        ),
      ],
    );

    return Scaffold(
      body: CustomScrollView(
        controller: _scrollCtrl,
        slivers: [
          MiuixCollapsingHeaderSliver(
            title: '设置',
            subtitle: active != null ? '当前实例：${active.name}' : null,
            horizontalPadding: hPad,
            forceCompact: context.isCompactLandscape,
          ),
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 1080,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth - hPad * 2 >= 820;

                  if (isWide) {
                    return Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
                      child: Row(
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
                                logoutGroup,
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, bottomPad),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                        logoutGroup,
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
