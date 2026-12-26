import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../data/models/safe_config.dart';
import '../auth/auth_controller.dart';
import 'channel_descriptors.dart';

class ChannelDetailScreen extends ConsumerStatefulWidget {
  const ChannelDetailScreen({super.key, required this.channelId});

  final String channelId;

  @override
  ConsumerState<ChannelDetailScreen> createState() =>
      _ChannelDetailScreenState();
}

class _ChannelDetailScreenState extends ConsumerState<ChannelDetailScreen> {
  final Map<String, TextEditingController> _textCtrls = {};
  final Map<String, bool> _boolValues = {};
  final Map<String, String> _selectValues = {};
  final Set<String> _clearedSecrets = {};
  bool _initialized = false;
  bool _saving = false;
  bool _testing = false;

  ChannelDescriptor? get _descriptor => findChannelDescriptor(widget.channelId);

  @override
  void dispose() {
    for (final c in _textCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _initFromConfig(SafeConfig cfg) {
    if (_initialized) return;
    final desc = _descriptor;
    if (desc == null) return;
    for (final f in desc.fields) {
      switch (f.kind) {
        case ChannelFieldKind.boolSwitch:
          final rawVal = cfg.raw[f.key];
          _boolValues[f.key] = rawVal == true || rawVal == 'true';
        case ChannelFieldKind.select:
          final rawVal = cfg.raw[f.key]?.toString().trim() ?? '';
          _selectValues[f.key] = f.options.contains(rawVal)
              ? rawVal
              : (f.defaultValue.isNotEmpty ? f.defaultValue : f.options.first);
        case ChannelFieldKind.secret:
          // 脱敏字段永远不预填真实值；留空代表保持服务端现有密钥。
          _textCtrls[f.key] = TextEditingController();
        case ChannelFieldKind.text:
        case ChannelFieldKind.multiline:
          final rawVal = cfg.raw[f.key]?.toString() ?? '';
          _textCtrls[f.key] = TextEditingController(
            text: rawVal.isNotEmpty ? rawVal : f.defaultValue,
          );
      }
    }
    _initialized = true;
  }

  Map<String, dynamic> _buildSavePayload() {
    final desc = _descriptor!;
    final payload = <String, dynamic>{};
    for (final f in desc.fields) {
      switch (f.kind) {
        case ChannelFieldKind.boolSwitch:
          payload[f.key] = _boolValues[f.key] ?? f.boolDefault;
        case ChannelFieldKind.select:
          payload[f.key] = _selectValues[f.key] ?? f.defaultValue;
        case ChannelFieldKind.secret:
          final text = _textCtrls[f.key]?.text.trim() ?? '';
          if (text.isNotEmpty) {
            payload[f.key] = text;
          }
        case ChannelFieldKind.text:
        case ChannelFieldKind.multiline:
          payload[f.key] = _textCtrls[f.key]?.text.trim() ?? '';
      }
    }
    if (_clearedSecrets.isNotEmpty) {
      payload['CLEAR_SECRET_FIELDS'] = _clearedSecrets.toList();
    }
    return payload;
  }

  Map<String, dynamic> _buildTestOverrides() {
    final desc = _descriptor!;
    final payload = <String, dynamic>{};
    for (final f in desc.fields) {
      switch (f.kind) {
        case ChannelFieldKind.boolSwitch:
          payload[f.key] = _boolValues[f.key] ?? f.boolDefault;
        case ChannelFieldKind.select:
          payload[f.key] = _selectValues[f.key] ?? f.defaultValue;
        case ChannelFieldKind.secret:
          final text = _textCtrls[f.key]?.text.trim() ?? '';
          if (text.isNotEmpty) {
            payload[f.key] = text;
          }
        case ChannelFieldKind.text:
        case ChannelFieldKind.multiline:
          payload[f.key] = _textCtrls[f.key]?.text.trim() ?? '';
      }
    }
    return payload;
  }

  Future<void> _save() async {
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      await repo.updateConfig(_buildSavePayload());
      HapticFeedback.mediumImpact();
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (!mounted) return;
      setState(() {
        _clearedSecrets.clear();
        for (final f in _descriptor!.fields) {
          if (f.isSecret) _textCtrls[f.key]?.clear();
        }
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('渠道配置已保存')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    final repo = ref.read(configRepositoryProvider);
    if (repo == null) return;
    setState(() => _testing = true);
    try {
      final msg = await repo.testChannel(widget.channelId, _buildTestOverrides());
      HapticFeedback.lightImpact();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('测试失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final desc = _descriptor;
    if (desc == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('未知渠道')),
        body: const Center(child: Text('不支持的通知渠道')),
      );
    }
    final cfg = ref.watch(bootstrapControllerProvider).data?.config ??
        const SafeConfig({});
    _initFromConfig(cfg);
    final semantic = context.semantic;

    return Scaffold(
      appBar: AppBar(title: Text(desc.label)),
      body: AdaptiveContentFrame(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
          children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 12),
            child: Text(
              desc.description,
              style: TextStyle(fontSize: 13, color: semantic.tertiaryText),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: desc.fields.map((f) {
                  if (f.kind == ChannelFieldKind.boolSwitch) {
                    return SwitchListTile(
                      key: Key('field_${f.key}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(f.label),
                      subtitle: f.hint.isNotEmpty
                          ? Text(
                              f.hint,
                              style: TextStyle(
                                fontSize: 12,
                                color: semantic.tertiaryText,
                              ),
                            )
                          : null,
                      value: _boolValues[f.key] ?? f.boolDefault,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        setState(() => _boolValues[f.key] = v);
                      },
                    );
                  }
                  if (f.kind == ChannelFieldKind.select) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: DropdownButtonFormField<String>(
                        key: Key('field_${f.key}'),
                        initialValue: _selectValues[f.key] ?? f.defaultValue,
                        decoration: InputDecoration(labelText: f.label),
                        items: f.options
                            .map((o) => DropdownMenuItem(value: o, child: Text(o)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _selectValues[f.key] = v);
                        },
                      ),
                    );
                  }
                  if (f.isSecret) {
                    final configured = cfg.isSecretConfigured(f.key);
                    final markedClear = _clearedSecrets.contains(f.key);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            key: Key('field_${f.key}'),
                            controller: _textCtrls[f.key],
                            obscureText: true,
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: f.label,
                              hintText: configured
                                  ? '已保存（留空保持不变）'
                                  : f.hint,
                            ),
                            onChanged: (v) {
                              if (v.trim().isNotEmpty && markedClear) {
                                setState(() => _clearedSecrets.remove(f.key));
                              }
                            },
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: markedClear
                                      ? semantic.dangerSoft
                                      : configured
                                          ? semantic.onlineSoft
                                          : semantic.fill2,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  markedClear
                                      ? '保存时将清除此密钥'
                                      : configured
                                          ? '已保存（留空保持不变）'
                                          : '未配置',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: markedClear
                                        ? semantic.danger
                                        : configured
                                            ? semantic.online
                                            : semantic.tertiaryText,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              if (configured)
                                TextButton(
                                  key: Key('clear_${f.key}'),
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    foregroundColor: markedClear
                                        ? semantic.secondaryText
                                        : semantic.danger,
                                  ),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      if (markedClear) {
                                        _clearedSecrets.remove(f.key);
                                      } else {
                                        _clearedSecrets.add(f.key);
                                        _textCtrls[f.key]?.clear();
                                      }
                                    });
                                  },
                                  child: Text(markedClear ? '撤销清除' : '清除此密钥'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      key: Key('field_${f.key}'),
                      controller: _textCtrls[f.key],
                      maxLines: f.kind == ChannelFieldKind.multiline ? 4 : 1,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: f.label,
                        hintText: f.hint,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: LiquidGlassSurface(
                borderRadius: null,
                interactive: true,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _testing ? null : _test,
                        icon: _testing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.send_outlined, size: 18),
                        label: const Text('测试通知'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const Key('channel_save_button'),
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('保存配置'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
