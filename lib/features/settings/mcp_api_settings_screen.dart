import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/schedule_preview.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/collapsing_header.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/safe_config.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';

/// 子路径安全地拼接 MCP 端点 URL，避免双斜杠或丢子路径。
String buildMcpEndpointUrl(String baseUrl) {
  final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  if (trimmed.isEmpty) return '/mcp';
  if (trimmed.endsWith('/mcp')) return trimmed;
  return '$trimmed/mcp';
}

/// 构造 MCP 客户端 JSON 配置示例；默认使用占位令牌。
String buildMcpConfigSnippet({
  required String baseUrl,
  String? explicitNewToken,
}) {
  final token =
      (explicitNewToken != null && explicitNewToken.trim().isNotEmpty)
          ? explicitNewToken.trim()
          : '<YOUR_MCP_TOKEN>';
  return const JsonEncoder.withIndent('  ').convert({
    'mcpServers': {
      'substracker': {
        'type': 'streamable-http',
        'url': buildMcpEndpointUrl(baseUrl),
        'headers': {'Authorization': 'Bearer $token'},
      },
    },
  });
}

class McpApiSettingsScreen extends ConsumerStatefulWidget {
  const McpApiSettingsScreen({super.key});

  @override
  ConsumerState<McpApiSettingsScreen> createState() =>
      _McpApiSettingsScreenState();
}

class _McpApiSettingsScreenState extends ConsumerState<McpApiSettingsScreen> {
  final TextEditingController _mcpTokenCtrl = TextEditingController();
  final TextEditingController _thirdPartyCtrl = TextEditingController();
  bool _mcpEnabled = false;
  bool _initialized = false;
  bool _savingMcp = false;
  bool _savingThirdParty = false;
  SessionStamp? _boundStamp;

  @override
  void dispose() {
    _mcpTokenCtrl.dispose();
    _thirdPartyCtrl.dispose();
    super.dispose();
  }

  void _syncSession(SessionStamp? currentStamp, SafeConfig cfg) {
    if (_boundStamp != currentStamp) {
      _boundStamp = currentStamp;
      _mcpTokenCtrl.clear();
      _thirdPartyCtrl.clear();
      _initialized = false;
    }
    if (!_initialized) {
      _mcpEnabled = cfg.mcpEnabled;
      _initialized = true;
    }
  }

  Future<bool> _updateConfig({
    required Map<String, dynamic> payload,
    required String okMsg,
    required bool isThirdParty,
  }) async {
    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return false;
    setState(() {
      if (isThirdParty) {
        _savingThirdParty = true;
      } else {
        _savingMcp = true;
      }
    });
    try {
      await repo.updateConfig(payload);
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) {
        return false;
      }
      HapticFeedback.mediumImpact();
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(okMsg)));
      }
      return true;
    } catch (_) {
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('操作失败，请检查网络连接后重试')),
        );
      }
      return false;
    } finally {
      if (mounted) {
        setState(() {
          if (isThirdParty) {
            _savingThirdParty = false;
          } else {
            _savingMcp = false;
          }
        });
      }
    }
  }

  Future<void> _copySnippet({required bool includeNewToken}) async {
    final baseUrl =
        ref.read(authControllerProvider).activeProfile?.baseUrl ?? '';
    final newToken = _mcpTokenCtrl.text.trim();
    if (includeNewToken && newToken.isNotEmpty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('复制含明文令牌的配置'),
          content: const Text(
            '剪贴板将被其他应用读取。确定要复制包含当前尚未保存明文令牌的 JSON 配置吗？',
          ),
          actions: [
            TextButton(
              autofocus: true,
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('确认复制'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final snippet = buildMcpConfigSnippet(
      baseUrl: baseUrl,
      explicitNewToken: includeNewToken ? newToken : null,
    );
    await Clipboard.setData(ClipboardData(text: snippet));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            includeNewToken ? '已复制含新令牌的 MCP JSON 配置' : '已复制占位模板 MCP JSON 配置',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final stamp = ref.watch(activeSessionStampProvider);
    final cfg = ref.watch(bootstrapControllerProvider).data?.config ??
        const SafeConfig({});
    final baseUrl =
        ref.watch(authControllerProvider).activeProfile?.baseUrl ?? '';
    _syncSession(stamp, cfg);
    final semantic = context.semantic;
    final hasNewMcpToken = _mcpTokenCtrl.text.trim().isNotEmpty;
    final templateJson = buildMcpConfigSnippet(baseUrl: baseUrl);
    final normalizedBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

    final mcpControlGroup = SectionGroup(
      title: '原生 /mcp 服务',
      children: [
        SwitchListTile(
          key: const Key('mcp_enabled_switch'),
          title: const Text(
            '启用原生 /mcp 服务',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '${cfg.isSecretConfigured('MCP_API_TOKEN') ? '后台令牌已配置' : '后台令牌未配置'}'
            ' · ${cfg.mcpEnvTokenConfigured ? 'Worker Secret 已配置' : '未配置环境变量'}',
            style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
          ),
          value: _mcpEnabled,
          onChanged: _savingMcp
              ? null
              : (val) async {
                  final prev = _mcpEnabled;
                  setState(() => _mcpEnabled = val);
                  final ok = await _updateConfig(
                    payload: {'MCP_ENABLED': val},
                    okMsg: val ? '已启用 MCP 服务' : '已关闭 MCP 服务',
                    isThirdParty: false,
                  );
                  if (!ok && mounted) {
                    setState(() => _mcpEnabled = prev);
                  }
                },
        ),
        if (cfg.mcpEnvTokenConfigured)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: Text(
              '提示：服务端存在环境变量 MCP_API_TOKEN。清除后台令牌仅移除后台保存值，不会撤销环境变量密钥。',
              style: TextStyle(fontSize: 12, color: semantic.amber),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('mcp_token_field'),
                controller: _mcpTokenCtrl,
                obscureText: true,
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
                      setState(() => _mcpTokenCtrl.text = generateSecureToken());
                    },
                    icon: const Icon(Icons.key_rounded, size: 16),
                    label: const Text('随机生成'),
                  ),
                  FilledButton(
                    onPressed: _savingMcp || !hasNewMcpToken
                        ? null
                        : () async {
                            final t = _mcpTokenCtrl.text.trim();
                            final ok = await _updateConfig(
                              payload: {'MCP_API_TOKEN': t, 'MCP_ENABLED': true},
                              okMsg: 'MCP 令牌已保存',
                              isThirdParty: false,
                            );
                            if (ok && mounted) {
                              setState(() {
                                _mcpEnabled = true;
                                _mcpTokenCtrl.clear();
                              });
                            }
                          },
                    child: const Text('保存令牌'),
                  ),
                  if (cfg.isSecretConfigured('MCP_API_TOKEN'))
                    TextButton(
                      key: const Key('clear_mcp_token_button'),
                      style: TextButton.styleFrom(
                        foregroundColor: semantic.danger,
                      ),
                      onPressed: _savingMcp
                          ? null
                          : () => _updateConfig(
                                payload: {
                                  'CLEAR_SECRET_FIELDS': ['MCP_API_TOKEN'],
                                },
                                okMsg: '已清除后台 MCP 令牌',
                                isThirdParty: false,
                              ),
                      child: const Text('清除'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final snippetGroup = SectionGroup(
      title: 'MCP 客户端配置示例',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    key: const Key('copy_mcp_template_button'),
                    onPressed: () => _copySnippet(includeNewToken: false),
                    icon: const Icon(Icons.copy_rounded, size: 15),
                    label: const Text('复制占位模板'),
                  ),
                  if (hasNewMcpToken)
                    TextButton.icon(
                      key: const Key('copy_mcp_with_token_button'),
                      onPressed: () => _copySnippet(includeNewToken: true),
                      icon: const Icon(Icons.warning_amber_rounded, size: 15),
                      label: const Text('复制含新令牌'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: semantic.fill1,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: semantic.border),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SelectableText(
                    templateJson,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final thirdPartyGroup = SectionGroup(
      title: '第三方通知 API（/api/notify）',
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'POST $normalizedBase/api/notify/<token>',
                style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('third_party_token_field'),
                controller: _thirdPartyCtrl,
                obscureText: true,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: 'THIRD_PARTY_API_TOKEN',
                  hintText: cfg.isSecretConfigured('THIRD_PARTY_API_TOKEN')
                      ? '已保存（留空保持不变）'
                      : '点击生成令牌',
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
                        () => _thirdPartyCtrl.text =
                            generateSecureToken(byteLength: 24),
                      );
                    },
                    icon: const Icon(Icons.key_rounded, size: 16),
                    label: const Text('随机生成'),
                  ),
                  FilledButton(
                    onPressed:
                        _savingThirdParty || _thirdPartyCtrl.text.trim().isEmpty
                            ? null
                            : () async {
                                final t = _thirdPartyCtrl.text.trim();
                                final ok = await _updateConfig(
                                  payload: {'THIRD_PARTY_API_TOKEN': t},
                                  okMsg: '第三方 API 令牌已保存',
                                  isThirdParty: true,
                                );
                                if (ok && mounted) {
                                  _thirdPartyCtrl.clear();
                                }
                              },
                    child: const Text('保存令牌'),
                  ),
                  if (cfg.isSecretConfigured('THIRD_PARTY_API_TOKEN'))
                    TextButton(
                      key: const Key('clear_third_party_token_button'),
                      style: TextButton.styleFrom(
                        foregroundColor: semantic.danger,
                      ),
                      onPressed: _savingThirdParty
                          ? null
                          : () => _updateConfig(
                                payload: {
                                  'CLEAR_SECRET_FIELDS': [
                                    'THIRD_PARTY_API_TOKEN',
                                  ],
                                },
                                okMsg: '已清除第三方 API 令牌',
                                isThirdParty: true,
                              ),
                      child: const Text('清除'),
                    ),
                ],
              ),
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
            title: 'MCP 与第三方 API',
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
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: mcpControlGroup),
                              const SizedBox(width: 16),
                              Expanded(child: snippetGroup),
                            ],
                          ),
                          const SizedBox(height: 18),
                          thirdPartyGroup,
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 36),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        mcpControlGroup,
                        const SizedBox(height: 16),
                        snippetGroup,
                        const SizedBox(height: 16),
                        thirdPartyGroup,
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
