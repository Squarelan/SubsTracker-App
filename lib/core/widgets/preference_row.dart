import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'section_group.dart';

/// 统一设置行（V2 规范 C 批）：区分跳转、开关、单选与危险操作四种明确语义，
/// 不在行控件内部复制服务端业务状态。

/// 跳转型设置行：右侧统一箭头指示，最小触控高度 56dp。
class PreferenceNavigationRow extends StatelessWidget {
  const PreferenceNavigationRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return SectionRow(
      leading: leading,
      title: title,
      subtitle: subtitle,
      enabled: enabled,
      onTap: onTap,
      trailing: trailing ??
          Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: semantic.tertiaryText,
          ),
    );
  }
}

/// 开关型设置行：整行可切换，无箭头歧义，直接反射外部状态。
class PreferenceSwitchRow extends StatelessWidget {
  const PreferenceSwitchRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      enabled: enabled,
      child: SectionRow(
        leading: leading,
        title: title,
        subtitle: subtitle,
        enabled: enabled,
        onTap: enabled ? () => onChanged!(!value) : null,
        trailing: Switch(
          value: value,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// 选项型设置行：显示当前值并触发单选面板或下拉菜单。
class PreferenceOptionRow extends StatelessWidget {
  const PreferenceOptionRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    required this.valueLabel,
    this.onTap,
    this.enabled = true,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final String valueLabel;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return SectionRow(
      leading: leading,
      title: title,
      subtitle: subtitle,
      enabled: enabled,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            valueLabel,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: semantic.secondaryText,
            ),
          ),
          const SizedBox(width: 2),
          Icon(
            Icons.unfold_more_rounded,
            size: 18,
            color: semantic.tertiaryText,
          ),
        ],
      ),
    );
  }
}

/// 危险操作行：明确文字与语义色，避免仅靠颜色传达后果。
class PreferenceDangerRow extends StatelessWidget {
  const PreferenceDangerRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.onTap,
    this.enabled = true,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return SectionRow(
      leading: leading,
      title: title,
      subtitle: subtitle,
      titleColor: semantic.danger,
      enabled: enabled,
      onTap: onTap,
    );
  }
}
