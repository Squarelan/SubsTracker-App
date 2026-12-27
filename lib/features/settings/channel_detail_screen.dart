import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/page_state_view.dart';
import '../../core/widgets/responsive_layout.dart';
import '../../core/widgets/section_group.dart';
import '../../data/models/safe_config.dart';
import '../auth/auth_controller.dart';
import '../auth/session_scope.dart';
import 'channel_descriptors.dart';
import 'widgets/channel_field.dart';

/// 构造保存请求体：严格遵循三态密钥语义（留空省略、新值替换、显式清除传 CLEAR_SECRET_FIELDS）。
Map<String, dynamic> buildChannelSavePayload({
  required ChannelDescriptor descriptor,
  required Map<String, String> textValues,
  required Map<String, bool> boolValues,
  required Map<String, String> selectValues,
  required Set<String> clearedSecrets,
}) {
  final payload = <String, dynamic>{};
  final effectiveCleared = <String>[];
  for (final f in descriptor.fields) {
    switch (f.kind) {
      case ChannelFieldKind.boolSwitch:
        payload[f.key] = boolValues[f.key] ?? f.boolDefault;
      case ChannelFieldKind.select:
        payload[f.key] = selectValues[f.key] ?? f.defaultValue;
      case ChannelFieldKind.secret:
        final text = textValues[f.key]?.trim() ?? '';
        if (text.isNotEmpty) {
          payload[f.key] = text;
        } else if (clearedSecrets.contains(f.key)) {
          effectiveCleared.add(f.key);
        }
      case ChannelFieldKind.text:
      case ChannelFieldKind.multiline:
        payload[f.key] = textValues[f.key]?.trim() ?? '';
    }
  }
  if (effectiveCleared.isNotEmpty) {
    payload['CLEAR_SECRET_FIELDS'] = effectiveCleared;
  }
  return payload;
}

/// 构造测试请求草稿覆盖体：绝不包含 CLEAR_SECRET_FIELDS，也不会写入服务端配置。
Map<String, dynamic> buildChannelTestOverrides({
  required ChannelDescriptor descriptor,
  required Map<String, String> textValues,
  required Map<String, bool> boolValues,
  required Map<String, String> selectValues,
}) {
  final payload = <String, dynamic>{};
  for (final f in descriptor.fields) {
    switch (f.kind) {
      case ChannelFieldKind.boolSwitch:
        payload[f.key] = boolValues[f.key] ?? f.boolDefault;
      case ChannelFieldKind.select:
        payload[f.key] = selectValues[f.key] ?? f.defaultValue;
      case ChannelFieldKind.secret:
        final text = textValues[f.key]?.trim() ?? '';
        if (text.isNotEmpty) {
          payload[f.key] = text;
        }
      case ChannelFieldKind.text:
      case ChannelFieldKind.multiline:
        payload[f.key] = textValues[f.key]?.trim() ?? '';
    }
  }
  return payload;
}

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
  final Map<String, String> _initialTextValues = {};
  final Map<String, bool> _initialBoolValues = {};
  final Map<String, String> _initialSelectValues = {};
  final Map<String, String?> _fieldErrors = {};
  final Set<String> _clearedSecrets = {};
  bool _initialized = false;
  bool _saving = false;
  bool _testing = false;
  bool _allowPop = false;
  bool _wasDirty = false;

  ChannelDescriptor? get _descriptor => findChannelDescriptor(widget.channelId);

  bool get _isDirty {
    if (!_initialized) return false;
    if (_clearedSecrets.isNotEmpty) return true;
    for (final entry in _textCtrls.entries) {
      if (entry.value.text != (_initialTextValues[entry.key] ?? '')) {
        return true;
      }
    }
    for (final entry in _boolValues.entries) {
      if (entry.value != (_initialBoolValues[entry.key] ?? false)) {
        return true;
      }
    }
    for (final entry in _selectValues.entries) {
      if (entry.value != (_initialSelectValues[entry.key] ?? '')) {
        return true;
      }
    }
    return false;
  }

  void _onFieldMutated() {
    final dirty = _isDirty;
    if (dirty != _wasDirty && mounted) {
      setState(() => _wasDirty = dirty);
    }
  }

  void _captureBaseline() {
    _initialTextValues
      ..clear()
      ..addAll(_snapshotTextValues());
    _initialBoolValues
      ..clear()
      ..addAll(_boolValues);
    _initialSelectValues
      ..clear()
      ..addAll(_selectValues);
    _wasDirty = false;
  }

  @override
  void dispose() {
    for (final c in _textCtrls.values) {
      c.removeListener(_onFieldMutated);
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
          final ctrl = TextEditingController();
          ctrl.addListener(_onFieldMutated);
          _textCtrls[f.key] = ctrl;
        case ChannelFieldKind.text:
        case ChannelFieldKind.multiline:
          final rawVal = cfg.raw[f.key]?.toString() ?? '';
          final ctrl = TextEditingController(
            text: rawVal.isNotEmpty ? rawVal : f.defaultValue,
          );
          ctrl.addListener(_onFieldMutated);
          _textCtrls[f.key] = ctrl;
      }
    }
    _initialized = true;
    _captureBaseline();
  }

  Map<String, String> _snapshotTextValues() => {
        for (final entry in _textCtrls.entries) entry.key: entry.value.text,
      };

  Future<bool> _confirmDiscard() async {
    final semantic = context.semantic;
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('放弃未保存的更改？'),
        content: const Text('当前渠道配置有未保存的修改，离开后将丢失这些输入。'),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: semantic.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    return res == true;
  }

  bool _validateBeforeSubmit() {
    final desc = _descriptor!;
    var ok = true;
    final errors = <String, String?>{};
    for (final f in desc.fields) {
      if (f.key == 'WEBHOOK_HEADERS' && !_clearedSecrets.contains(f.key)) {
        final raw = _textCtrls[f.key]?.text ?? '';
        final err = validateWebhookHeadersJson(raw);
        if (err != null) {
          errors[f.key] = err;
          ok = false;
        }
      }
    }
    setState(() {
      _fieldErrors
        ..clear()
        ..addAll(errors);
    });
    return ok;
  }

  Future<void> _save() async {
    if (!_validateBeforeSubmit()) return;
    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      final payload = buildChannelSavePayload(
        descriptor: _descriptor!,
        textValues: _snapshotTextValues(),
        boolValues: _boolValues,
        selectValues: _selectValues,
        clearedSecrets: _clearedSecrets,
      );
      await repo.updateConfig(payload);
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      HapticFeedback.mediumImpact();
      await ref.read(bootstrapControllerProvider.notifier).refresh();
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      setState(() {
        _clearedSecrets.clear();
        for (final f in _descriptor!.fields) {
          if (f.isSecret) _textCtrls[f.key]?.clear();
        }
        _captureBaseline();
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('渠道配置已保存')));
    } catch (e) {
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败，已保留草稿：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    if (!_validateBeforeSubmit()) return;
    final desc = _descriptor!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发送测试通知'),
        content: Text(
          '将向「${desc.label}」发送一条测试消息（使用当前草稿值，不会保存或清除已存密钥）。是否继续？',
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('发送测试'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null) return;
    setState(() => _testing = true);
    try {
      final msg = await repo.testChannel(
        widget.channelId,
        buildChannelTestOverrides(
          descriptor: desc,
          textValues: _snapshotTextValues(),
          boolValues: _boolValues,
          selectValues: _selectValues,
        ),
      );
      if (!mounted || ref.read(activeSessionStampProvider) != stamp) return;
      HapticFeedback.lightImpact();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (mounted && ref.read(activeSessionStampProvider) == stamp) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('测试发送失败，请检查渠道参数与网络状态')));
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
        body: PageStateView(
          icon: Icons.error_outline_rounded,
          title: '不支持的通知渠道',
          description: '渠道 ID「${widget.channelId}」不存在或已下线。',
          actionLabel: '返回渠道列表',
          onAction: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/settings/channels');
            }
          },
        ),
      );
    }

    final cfg = ref.watch(bootstrapControllerProvider).data?.config ??
        const SafeConfig({});
    _initFromConfig(cfg);
    final isEnabled = cfg.enabledNotifiers.contains(desc.id);
    final semantic = context.semantic;
    final viewInsetBottom = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: _allowPop || !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard && context.mounted) {
          setState(() => _allowPop = true);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          title: Text(desc.label),
        ),
        body: AdaptiveContentFrame(
          maxWidth: 720,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              context.contentHorizontalPadding,
              8,
              context.contentHorizontalPadding,
              96,
            ),
            children: [
              SectionGroup(
                title: '渠道状态',
                children: [
                  ListTile(
                    title: Text(desc.label),
                    subtitle: Text(
                      desc.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: semantic.tertiaryText,
                      ),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isEnabled ? semantic.onlineSoft : semantic.fill2,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isEnabled ? '已启用' : '未启用',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isEnabled
                              ? semantic.online
                              : semantic.tertiaryText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SectionGroup(
                title: '渠道参数',
                children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final f in desc.fields)
                          ChannelFieldWidget(
                            descriptor: f,
                            configured:
                                f.isSecret && cfg.isSecretConfigured(f.key),
                            markedClear: _clearedSecrets.contains(f.key),
                            textController: _textCtrls[f.key],
                            boolValue: _boolValues[f.key] ?? f.boolDefault,
                            selectValue: _selectValues[f.key] ?? f.defaultValue,
                            errorText: _fieldErrors[f.key],
                            onBoolChanged: (v) {
                              setState(() {
                                _boolValues[f.key] = v;
                                _wasDirty = _isDirty;
                              });
                            },
                            onSelectChanged: (v) {
                              setState(() {
                                _selectValues[f.key] = v;
                                _wasDirty = _isDirty;
                              });
                            },
                            onSecretTextChanged: (v) {
                              setState(() {
                                if (v.trim().isNotEmpty &&
                                    _clearedSecrets.contains(f.key)) {
                                  _clearedSecrets.remove(f.key);
                                }
                                _fieldErrors.remove(f.key);
                                _wasDirty = _isDirty;
                              });
                            },
                            onToggleClearSecret: () {
                              setState(() {
                                if (_clearedSecrets.contains(f.key)) {
                                  _clearedSecrets.remove(f.key);
                                } else {
                                  _clearedSecrets.add(f.key);
                                  _textCtrls[f.key]?.clear();
                                  _fieldErrors.remove(f.key);
                                }
                                _wasDirty = _isDirty;
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        bottomNavigationBar: Padding(
          padding: EdgeInsets.only(bottom: viewInsetBottom),
          child: SafeArea(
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
                            key: const Key('channel_test_button'),
                            onPressed: _testing ? null : _test,
                            icon: _testing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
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
        ),
      ),
    );
  }
}
