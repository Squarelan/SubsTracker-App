import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/domain/schedule_preview.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../auth/auth_controller.dart';

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  ConsumerState<BackupRestoreScreen> createState() =>
      _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  bool _exportIncludeSecrets = false;
  bool _exporting = false;

  BackupValidationResult? _pendingBackup;
  String? _pickedFileName;
  String _importMode = 'merge';
  bool _importIncludeSecrets = false;
  bool _importing = false;

  Future<void> _export({bool copyOnly = false}) async {
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    setState(() => _exporting = true);
    try {
      final jsonStr =
          await repo.exportBackup(includeSecrets: _exportIncludeSecrets);
      if (copyOnly) {
        await Clipboard.setData(ClipboardData(text: jsonStr));
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('已复制备份 JSON 到剪贴板')));
        }
      } else {
        final dir = await getTemporaryDirectory();
        final dateStr = DateTime.now().toIso8601String().substring(0, 10);
        final file = File('${dir.path}/substracker-backup-$dateStr.json');
        await file.writeAsString(jsonStr);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path)],
            subject: 'SubsTracker Backup $dateStr',
          ),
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
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked.isEmpty) return;
      final file = picked.first;
      final path = file.path;
      if (path == null) return;
      final text = await File(path).readAsString();
      final result = validateBackupJson(text);
      if (!mounted) return;
      setState(() {
        _pickedFileName = file.name;
        _pendingBackup = result;
      });
      if (!result.ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('备份校验失败：${result.error}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('读取文件失败：$e')));
      }
    }
  }

  Future<void> _restore() async {
    final validated = _pendingBackup;
    if (validated == null || !validated.ok || validated.backup == null) return;

    if (_importMode == 'replace') {
      final semantic = context.semantic;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认覆盖恢复'),
          content: Text(
            '覆盖模式将先清空当前服务端全部订阅，再导入备份中的 ${validated.subscriptionCount} 条订阅。建议先导出当前数据，确定继续吗？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: semantic.danger),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('确认覆盖'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    setState(() => _importing = true);
    try {
      final res = await repo.importBackup(
        backup: validated.backup!,
        mode: _importMode,
        includeSecrets: _importIncludeSecrets,
      );
      HapticFeedback.mediumImpact();
      await Future.wait([
        ref.read(bootstrapControllerProvider.notifier).refresh(),
        ref.read(dashboardControllerProvider.notifier).refresh(),
      ]);
      if (!mounted) return;
      setState(() {
        _pendingBackup = null;
        _pickedFileName = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${res.message}（订阅 ${res.subscriptions} · 规则 ${res.reminderRules} · 分类 ${res.categories}）',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('恢复失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final pending = _pendingBackup;

    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: AdaptiveContentFrame(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
          children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '导出备份',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '包含系统配置、自定义规则模版、分类、订阅列表与多规则。默认不含渠道密钥与密码。',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: semantic.tertiaryText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('包含敏感配置（渠道密钥/令牌）'),
                    value: _exportIncludeSecrets,
                    onChanged: (v) => setState(() => _exportIncludeSecrets = v),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              _exporting ? null : () => _export(copyOnly: true),
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          label: const Text('复制 JSON'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed:
                              _exporting ? null : () => _export(copyOnly: false),
                          icon: _exporting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.share_outlined, size: 17),
                          label: const Text('导出文件'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '导入恢复',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _importing ? null : _pickBackupFile,
                    icon: const Icon(Icons.file_open_outlined, size: 18),
                    label: Text(_pickedFileName ?? '选择 JSON 备份文件（≤ 5MB）'),
                  ),
                  if (pending != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: pending.ok
                            ? semantic.onlineSoft
                            : semantic.dangerSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        pending.ok
                            ? '校验通过：${pending.subscriptionCount} 条订阅 · ${pending.ruleCount} 条规则 · ${pending.categoryCount} 个分类'
                            : '校验失败：${pending.error}',
                        style: TextStyle(
                          fontSize: 13,
                          color: pending.ok ? semantic.online : semantic.danger,
                        ),
                      ),
                    ),
                  ],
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
                    contentPadding: EdgeInsets.zero,
                    title: const Text('同时恢复敏感配置密钥'),
                    value: _importIncludeSecrets,
                    onChanged: (v) => setState(() => _importIncludeSecrets = v),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    style: _importMode == 'replace'
                        ? FilledButton.styleFrom(backgroundColor: semantic.danger)
                        : null,
                    onPressed:
                        (_importing || pending?.ok != true) ? null : _restore,
                    child: _importing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(_importMode == 'replace' ? '执行覆盖恢复' : '执行合并恢复'),
                  ),
                ],
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }
}
