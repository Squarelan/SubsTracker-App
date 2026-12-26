import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/schedule_preview.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/safe_config.dart';
import '../auth/auth_controller.dart';

class McpApiSettingsScreen extends ConsumerStatefulWidget {
  const McpApiSettingsScreen({super.key});

  @override
  ConsumerState<McpApiSettingsScreen> createState() =>
      _McpApiSettingsScreenState();
}

class _McpApiSettingsScreenState extends ConsumerState<McpApiSettingsScreen> {
  final TextEditingController _mcpTokenCtrl = TextEditingController();
  final TextEditingController _thirdPartyCtrl = TextEditingController();
  late bool _mcpEnabled;
  bool _initialized = false;
  bool _saving = false;

  @override
  void dispose() {
    _mcpTokenCtrl.dispose();
    _thirdPartyCtrl.dispose();
    super.dispose();
  }

  void _init(SafeConfig cfg) {
    if (_initialized) return;
    _mcpEnabled = cfg.mcpEnabled;
    _initialized = true;
  }

  Future<void> _update(Map<String, dynamic> payload, String okMsg) async {
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      await repo.updateConfig(payload);
      HapticFeedback.mediumImpact();
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(okMsg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(bootstrapControllerProvider).data?.config ??
        const SafeConfig({});
    final baseUrl =
        ref.watch(authControllerProvider).activeProfile?.baseUrl ?? '';
    _init(cfg);
    final semantic = context.semantic;

    final mcpTokenPreview = _mcpTokenCtrl.text.trim().isNotEmpty
        ? _mcpTokenCtrl.text.trim()
        : '<YOUR_MCP_API_TOKEN>';
    final mcpJson = const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        'substracker': {
          'type': 'streamable-http',
          'url': '$baseUrl/mcp',
          'headers': {'Authorization': 'Bearer $mcpTokenPreview'},
        },
      },
    });

    return Scaffold(
      appBar: AppBar(title: const Text('MCP 与第三方 API')),
      body: AdaptiveContentFrame(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
          children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '启用原生 /mcp 服务',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${cfg.isSecretConfigured('MCP_API_TOKEN') ? '后台令牌已配置' : '后台令牌未配置'}'
                      ' · ${cfg.mcpEnvTokenConfigured ? 'Worker Secret 已配置' : '未配置环境变量'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: semantic.tertiaryText,
                      ),
                    ),
                    value: _mcpEnabled,
                    onChanged: _saving
                        ? null
                        : (val) async {
                            setState(() => _mcpEnabled = val);
                            await _update(
                              {'MCP_ENABLED': val},
                              val ? '已启用 MCP 服务' : '已关闭 MCP 服务',
                            );
                          },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _mcpTokenCtrl,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'MCP API Token',
                      hintText: cfg.isSecretConfigured('MCP_API_TOKEN')
                          ? '已保存（留空保持不变）'
                          : '点击下方生成高熵令牌',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(
                            () => _mcpTokenCtrl.text = generateSecureToken(),
                          );
                        },
                        icon: const Icon(Icons.key_rounded, size: 16),
                        label: const Text('随机生成'),
                      ),
                      FilledButton(
                        onPressed: _saving
                            ? null
                            : () async {
                                final t = _mcpTokenCtrl.text.trim();
                                if (t.isEmpty) return;
                                await _update(
                                  {'MCP_API_TOKEN': t, 'MCP_ENABLED': true},
                                  'MCP 令牌已保存',
                                );
                              },
                        child: const Text('保存令牌'),
                      ),
                      if (cfg.isSecretConfigured('MCP_API_TOKEN'))
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: semantic.danger,
                          ),
                          onPressed: _saving
                              ? null
                              : () => _update(
                                    {'CLEAR_SECRET_FIELDS': ['MCP_API_TOKEN']},
                                    '已清除后台 MCP 令牌',
                                  ),
                          child: const Text('清除'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        'MCP 客户端配置预览',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: semantic.secondaryText,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: mcpJson));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已复制 MCP JSON 配置')),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('复制'),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: semantic.fill1,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: semantic.border),
                    ),
                    child: SelectableText(
                      mcpJson,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '第三方通知 API（/api/notify）',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'POST $baseUrl/api/notify/<token>',
                    style: TextStyle(
                      fontSize: 12,
                      color: semantic.tertiaryText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _thirdPartyCtrl,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'THIRD_PARTY_API_TOKEN',
                      hintText: cfg.isSecretConfigured('THIRD_PARTY_API_TOKEN')
                          ? '已保存（留空保持不变）'
                          : '点击生成令牌',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _thirdPartyCtrl.text =
                              generateSecureToken(byteLength: 24));
                        },
                        icon: const Icon(Icons.key_rounded, size: 16),
                        label: const Text('随机生成'),
                      ),
                      FilledButton(
                        onPressed: _saving
                            ? null
                            : () async {
                                final t = _thirdPartyCtrl.text.trim();
                                if (t.isEmpty) return;
                                await _update(
                                  {'THIRD_PARTY_API_TOKEN': t},
                                  '第三方 API 令牌已保存',
                                );
                              },
                        child: const Text('保存令牌'),
                      ),
                      if (cfg.isSecretConfigured('THIRD_PARTY_API_TOKEN'))
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: semantic.danger,
                          ),
                          onPressed: _saving
                              ? null
                              : () => _update(
                                    {
                                      'CLEAR_SECRET_FIELDS': [
                                        'THIRD_PARTY_API_TOKEN',
                                      ],
                                    },
                                    '已清除第三方 API 令牌',
                                  ),
                          child: const Text('清除'),
                        ),
                    ],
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
