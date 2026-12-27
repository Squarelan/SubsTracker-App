import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../channel_descriptors.dart';

/// 校验 Webhook 请求头 JSON 语法；仅报告错误位置/偏移，绝不回显密钥内容。
String? validateWebhookHeadersJson(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) {
      return '请求头必须是 JSON 对象（例如 {"Authorization": "Bearer ..."}）';
    }
    return null;
  } on FormatException catch (e) {
    final offset = e.offset;
    if (offset != null) {
      return '请求头 JSON 语法错误（位置第 ${offset + 1} 个字符）';
    }
    return '请求头 JSON 语法错误，请检查括号与引号';
  }
}

/// 统一的声明式渠道字段渲染组件（严格保留 `field_<KEY>` / `clear_<KEY>` 约定）。
class ChannelFieldWidget extends StatelessWidget {
  const ChannelFieldWidget({
    super.key,
    required this.descriptor,
    required this.configured,
    required this.markedClear,
    this.textController,
    this.boolValue = false,
    this.selectValue,
    this.errorText,
    this.onBoolChanged,
    this.onSelectChanged,
    this.onSecretTextChanged,
    this.onToggleClearSecret,
  });

  final ChannelFieldDescriptor descriptor;
  final bool configured;
  final bool markedClear;
  final TextEditingController? textController;
  final bool boolValue;
  final String? selectValue;
  final String? errorText;
  final ValueChanged<bool>? onBoolChanged;
  final ValueChanged<String>? onSelectChanged;
  final ValueChanged<String>? onSecretTextChanged;
  final VoidCallback? onToggleClearSecret;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final f = descriptor;

    if (f.kind == ChannelFieldKind.boolSwitch) {
      return SwitchListTile(
        key: Key('field_${f.key}'),
        contentPadding: EdgeInsets.zero,
        title: Text(f.label),
        subtitle: f.hint.isNotEmpty
            ? Text(
                f.hint,
                style: TextStyle(fontSize: 12, color: semantic.tertiaryText),
              )
            : null,
        value: boolValue,
        onChanged: (v) {
          HapticFeedback.selectionClick();
          onBoolChanged?.call(v);
        },
      );
    }

    if (f.kind == ChannelFieldKind.select) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: Key('field_${f.key}'),
          initialValue: selectValue ?? f.defaultValue,
          decoration: InputDecoration(labelText: f.label),
          items: f.options
              .map((o) => DropdownMenuItem(value: o, child: Text(o)))
              .toList(),
          onChanged: (v) {
            if (v != null) onSelectChanged?.call(v);
          },
        ),
      );
    }

    if (f.isSecret) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: Key('field_${f.key}'),
              controller: textController,
              enabled: !markedClear,
              obscureText: true,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: f.label,
                hintText: markedClear
                    ? '保存时将清除此密钥'
                    : (configured ? '已保存（留空保持不变）' : f.hint),
                errorText: errorText,
              ),
              onChanged: onSecretTextChanged,
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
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
                        onToggleClearSecret?.call();
                      },
                      child: Text(markedClear ? '撤销清除' : '清除此密钥'),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: Key('field_${f.key}'),
        controller: textController,
        maxLines: f.kind == ChannelFieldKind.multiline ? 4 : 1,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: f.label,
          hintText: f.hint,
          errorText: errorText,
        ),
      ),
    );
  }
}
