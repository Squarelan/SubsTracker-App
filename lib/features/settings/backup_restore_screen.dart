import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/repositories/config_repository.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'backup_preflight.dart';

typedef BackupPickedFile = ({String path, String name});

/// 文件选择器注入点（默认调用真实系统 `FilePicker`，测试可替换）。
final backupFilePickerProvider =
    Provider<Future<BackupPickedFile?> Function()>((ref) {
  return () async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: '选择备份文件',
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (picked.isEmpty || picked.first.path == null) return null;
    return (path: picked.first.path!, name: picked.first.name);
  };
});

/// 文件导出分享注入点（默认写入临时文件并调用系统 `SharePlus`，测试可替换）。
final backupFileSharerProvider = Provider<
    Future<void> Function({
      required String jsonStr,
      required String fileName,
      required String subject,
    })>((ref) {
  return ({
    required String jsonStr,
    required String fileName,
    required String subject,
  }) async {
    File? tempFile;
    try {
      final dir = await getTemporaryDirectory();
      tempFile = File('${dir.path}/$fileName');
      await tempFile.writeAsString(jsonStr);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(tempFile.path)],
          subject: subject,
        ),
      );
    } finally {
      if (tempFile != null) {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
      }
    }
  };
});

/// X18：覆盖恢复确认弹窗（默认聚焦取消，主危险按钮「覆盖并恢复」）。
Future<bool> confirmOverwriteRestoreDialog({
  required BuildContext context,
  required BackupPreflightResult preflight,
  required bool includeSecrets,
}) async {
  final semantic = context.semantic;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('确认覆盖恢复'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('目标实例：${preflight.serverName}'),
          Text('备份文件：${preflight.fileName}'),
          const SizedBox(height: 8),
          Text(
            '订阅 ${preflight.subscriptionCount} 条 · 规则 ${preflight.ruleCount} 条 · 分类 ${preflight.categoryCount} 个',
          ),
          Text('恢复敏感配置密钥：${includeSecrets ? '是（将覆盖目标实例密钥）' : '否'}'),
          const SizedBox(height: 10),
          Text(
            '覆盖模式将先清空目标实例全部现有订阅，建议先导出备份。此操作不可撤销。',
            style: TextStyle(fontSize: 12.5, color: semantic.danger),
          ),
        ],
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: semantic.danger),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('覆盖并恢复'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  ConsumerState<BackupRestoreScreen> createState() =>
      _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  bool _exportIncludeSecrets = false;
  bool _exporting = false;

  BackupPreflightResult? _preflight;
  String _importMode = 'merge';
  bool _importIncludeSecrets = false;
  bool _importing = false;
  RestoreResult? _lastRestoreResult;
  String? _unknownOutcomeNote;
  SessionStamp? _boundStamp;

  void _syncSession(SessionStamp? currentStamp) {
    if (_boundStamp != currentStamp) {
      _boundStamp = currentStamp;
      _preflight = null;
      _lastRestoreResult = null;
      _unknownOutcomeNote = null;
    }
  }

  Future<void> _export({bool copyOnly = false}) async {
    if (copyOnly && _exportIncludeSecrets) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('包含敏感配置时仅支持导出文件，请关闭开关后再复制')),
      );
      return;
    }
    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;
    setState(() => _exporting = true);
    try {
      final jsonStr =
          await repo.exportBackup(includeSecrets: _exportIncludeSecrets);
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      if (copyOnly) {
        await Clipboard.setData(ClipboardData(text: jsonStr));
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('已复制不含密钥的备份 JSON')));
        }
      } else {
        final dateStr = DateTime.now().toIso8601String().substring(0, 10);
        await ref.read(backupFileSharerProvider)(
          jsonStr: jsonStr,
          fileName:
              'substracker-backup-$dateStr-${DateTime.now().millisecondsSinceEpoch}.json',
          subject: 'SubsTracker 备份 $dateStr',
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _pickBackupFile() async {
    final active = ref.read(authControllerProvider).activeProfile;
    if (active == null) return;
    try {
      final file = await ref.read(backupFilePickerProvider)();
      if (file == null) return;
      final result = await preflightBackupFile(
        file: File(file.path),
        fileName: file.name,
        serverId: active.id,
        serverName: active.name,
      );
      if (!mounted) return;
      if (ref.read(authControllerProvider).activeProfile?.id != active.id) {
        return;
      }
      setState(() {
        _preflight = result;
        _lastRestoreResult = null;
        _unknownOutcomeNote = null;
      });
      if (!result.ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('备份校验失败：${result.error}')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _preflight = null);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('读取文件失败：$e')));
      }
    }
  }

  Future<void> _restore() async {
    final preflight = _preflight;
    final active = ref.read(authControllerProvider).activeProfile;
    final stamp = ref.read(activeSessionStampProvider);
    if (preflight == null || !preflight.isValidFor(active?.id)) {
      setState(() => _preflight = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('目标实例已变化或预检已失效，请重新选择备份文件')),
      );
      return;
    }

    if (_importMode == 'replace') {
      final confirmed = await confirmOverwriteRestoreDialog(
        context: context,
        preflight: preflight,
        includeSecrets: _importIncludeSecrets,
      );
      if (!confirmed || !mounted) return;
    }

    // 确认后再次复核当前实例与预检文件是否一致。
    final currentActive = ref.read(authControllerProvider).activeProfile;
    if (!preflight.isValidFor(currentActive?.id) ||
        ref.read(activeSessionStampProvider) != stamp) {
      setState(() => _preflight = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('确认前检测到实例已切换，已取消本次恢复请求')),
      );
      return;
    }

    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    setState(() {
      _importing = true;
      _unknownOutcomeNote = null;
    });
    try {
      final res = await repo.importBackup(
        backup: preflight.parsedBackup!,
        mode: _importMode,
        includeSecrets: _importIncludeSecrets,
      );
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      HapticFeedback.mediumImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      setState(() {
        _preflight = null;
        _lastRestoreResult = res;
      });
    } catch (e) {
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        setState(() {
          _unknownOutcomeNote = '恢复请求结果未确认（$e）。为避免重复写入，不会自动重试，请先刷新并核对服务端状态。';
        });
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stamp = ref.watch(activeSessionStampProvider);
    _syncSession(stamp);
    final active = ref.watch(authControllerProvider).activeProfile;
    final semantic = context.semantic;
    final preflight = _preflight;
    final preflightValid = preflight != null && preflight.isValidFor(active?.id);

    final exportGroup = SectionGroup(
      title: '导出备份',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '包含系统配置、规则模版、分类、订阅列表与多规则。敏感配置密钥开关默认关闭。',
                style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                key: const Key('export_include_secrets_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('导出包含敏感配置（渠道密钥/令牌）'),
                subtitle: _exportIncludeSecrets
                    ? Text(
                        '高风险：导出文件含明文密钥，请妥善保管；已禁用无提示复制',
                        style: TextStyle(fontSize: 12, color: semantic.amber),
                      )
                    : null,
                value: _exportIncludeSecrets,
                onChanged: (v) => setState(() => _exportIncludeSecrets = v),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('export_copy_json_button'),
                      onPressed: (_exporting || _exportIncludeSecrets)
                          ? null
                          : () => _export(copyOnly: true),
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: const Text('复制 JSON'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GlassCapsuleButton(
                      icon: Icons.share_outlined,
                      label: '导出文件',
                      tone: GlassActionTone.accent,
                      size: GlassCapsuleSize.primary,
                      expand: true,
                      loading: _exporting,
                      onPressed:
                          _exporting ? null : () => _export(copyOnly: false),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final importSelectGroup = SectionGroup(
      title: '导入恢复',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                key: const Key('pick_backup_button'),
                onPressed: _importing ? null : _pickBackupFile,
                icon: const Icon(Icons.file_open_outlined, size: 18),
                label: Text(
                  preflight?.fileName ?? '选择 JSON 备份文件（≤ 5MB）',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 14),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'merge', label: Text('合并导入')),
                  ButtonSegment(value: 'replace', label: Text('覆盖导入')),
                ],
                selected: {_importMode},
                onSelectionChanged: (s) =>
                    setState(() => _importMode = s.first),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                key: const Key('import_include_secrets_switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('同时恢复敏感配置密钥'),
                value: _importIncludeSecrets,
                onChanged: (v) => setState(() => _importIncludeSecrets = v),
              ),
              const SizedBox(height: 10),
              GlassCapsuleButton(
                key: const Key('restore_submit_button'),
                label: _importMode == 'replace' ? '执行覆盖恢复' : '执行合并恢复',
                tone: _importMode == 'replace'
                    ? GlassActionTone.danger
                    : GlassActionTone.accent,
                size: GlassCapsuleSize.primary,
                expand: true,
                loading: _importing,
                onPressed: (_importing || !preflightValid) ? null : _restore,
              ),
            ],
          ),
        ),
      ],
    );

    final preflightGroup = SectionGroup(
      title: '目标实例与预检结果',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.dns_outlined, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '目标实例：${active?.name ?? '未连接'}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (preflight == null)
                Text(
                  '请选择本地 JSON 备份文件以进行 5MB 体积与结构预检。',
                  style: TextStyle(fontSize: 12.5, color: semantic.tertiaryText),
                )
              else
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: preflight.ok
                        ? semantic.onlineSoft
                        : semantic.dangerSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    preflight.ok
                        ? '校验通过：${preflight.fileName}\n'
                            '订阅 ${preflight.subscriptionCount} · 规则 ${preflight.ruleCount} · 分类 ${preflight.categoryCount}'
                            '${preflight.iconCount > 0 ? ' · 图标 ${preflight.iconCount}' : ''}'
                            '${preflight.hasSecrets ? ' · 含敏感密钥标记' : ''}'
                        : '校验失败：${preflight.error}',
                    style: TextStyle(
                      fontSize: 13,
                      color: preflight.ok ? semantic.online : semantic.danger,
                    ),
                  ),
                ),
              if (_unknownOutcomeNote != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _unknownOutcomeNote!,
                    style: TextStyle(fontSize: 12.5, color: semantic.amber),
                  ),
                ),
              ],
              if (_lastRestoreResult != null) ...[
                const SizedBox(height: 10),
                Container(
                  key: const Key('restore_result_card'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: semantic.onlineSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${_lastRestoreResult!.message}\n'
                    '订阅：${_lastRestoreResult!.subscriptions} · '
                    '规则：${_lastRestoreResult!.reminderRules} · '
                    '分类：${_lastRestoreResult!.categories}\n'
                    '配置已恢复：${_lastRestoreResult!.configRestored ? '是' : '否'} · '
                    '密钥已应用：${_lastRestoreResult!.secretsApplied ? '是' : '否'}'
                    '${_lastRestoreResult!.icons != null ? '\n图标：应用 ${_lastRestoreResult!.icons!.applied} · 跳过 ${_lastRestoreResult!.icons!.skipped} · 冲突 ${_lastRestoreResult!.icons!.conflicts} · 失败 ${_lastRestoreResult!.icons!.failed}' : ''}',
                    style: TextStyle(fontSize: 12.5, color: semantic.online),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final hPad = context.contentHorizontalPadding;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          MiuixCollapsingHeaderSliver(
            title: '备份与恢复',
            horizontalPadding: hPad,
            forceCompact: context.isCompactLandscape,
            leading: GlassIconButton(
              tooltip: '返回',
              icon: Icons.arrow_back_rounded,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
          SliverToBoxAdapter(
            child: AdaptiveContentFrame(
              maxWidth: 1020,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth - hPad * 2 >= 780;
                  if (isWide) {
                    return Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          exportGroup,
                          const SizedBox(height: 16),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: importSelectGroup),
                              const SizedBox(width: 16),
                              Expanded(child: preflightGroup),
                            ],
                          ),
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        exportGroup,
                        const SizedBox(height: 16),
                        importSelectGroup,
                        const SizedBox(height: 16),
                        preflightGroup,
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
