import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_controller.dart';
import '../../auth/auth_controller.dart';
import '../../auth/session_scope.dart';

/// X14：外观与主题面板（含实时预览卡片、3 模式、5 预设、液态玻璃与服务端农历同步）。
class AppearancePanel extends ConsumerStatefulWidget {
  const AppearancePanel({
    super.key,
    required this.showLunar,
    required this.configLoaded,
  });

  final bool showLunar;
  final bool configLoaded;

  @override
  ConsumerState<AppearancePanel> createState() => _AppearancePanelState();
}

class _AppearancePanelState extends ConsumerState<AppearancePanel> {
  bool _updatingLunar = false;
  bool? _optimisticLunar;

  Future<void> _toggleShowLunar(bool value) async {
    final repo = ref.read(configRepositoryProvider);
    final stamp = ref.read(activeSessionStampProvider);
    if (repo == null || stamp == null || _updatingLunar) return;

    final previous = _optimisticLunar ?? widget.showLunar;
    setState(() {
      _updatingLunar = true;
      _optimisticLunar = value;
    });
    try {
      await repo.updateConfig({'SHOW_LUNAR': value});
      if (!mounted) return;
      if (ref.read(activeSessionStampProvider) != stamp) return;
      await ref.read(bootstrapControllerProvider.notifier).refresh();
    } catch (e) {
      if (!mounted) return;
      if (ref.read(activeSessionStampProvider) == stamp) {
        setState(() => _optimisticLunar = previous);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('更新农历显示失败，已回滚：$e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _updatingLunar = false;
          _optimisticLunar = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeSettings = ref.watch(themeControllerProvider);
    final semantic = context.semantic;
    final effectiveLunar = _optimisticLunar ?? widget.showLunar;
    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final glassSubtitle = isIos
        ? 'iOS 原生液态玻璃（悬浮栏与抽屉使用系统材质）'
        : 'Android 折射/磨砂玻璃（开启减少动态效果时自动回退实底）';

    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AppearancePreview(
            preset: themeSettings.preset,
            showLunar: effectiveLunar,
            glassEnabled: themeSettings.glassEnabled,
          ),
          const SizedBox(height: 14),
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
                  backgroundColor: preset.accentFor(Theme.of(context).brightness),
                  radius: 8,
                ),
                label: Text(preset.label),
                selected: selected,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  ref.read(themeControllerProvider.notifier).setPreset(preset);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('液态玻璃效果'),
            subtitle: Text(glassSubtitle),
            value: themeSettings.glassEnabled,
            onChanged: (val) {
              HapticFeedback.selectionClick();
              ref.read(themeControllerProvider.notifier).setGlassEnabled(val);
            },
          ),
          SwitchListTile(
            key: const Key('show_lunar_switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('列表默认显示农历'),
            subtitle: Text(
              widget.configLoaded
                  ? '同步至当前服务端 SHOW_LUNAR 设置'
                  : '等待加载实例配置…',
            ),
            value: effectiveLunar,
            onChanged:
                (!widget.configLoaded || _updatingLunar) ? null : _toggleShowLunar,
          ),
        ],
      ),
    );
  }
}

class _AppearancePreview extends StatelessWidget {
  const _AppearancePreview({
    required this.preset,
    required this.showLunar,
    required this.glassEnabled,
  });

  final AppThemePreset preset;
  final bool showLunar;
  final bool glassEnabled;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final accent = preset.accentFor(brightness);
    final semantic = context.semantic;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: semantic.fill1,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: semantic.border),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.palette_outlined, color: accent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${preset.label} · 预览条目',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  showLunar
                      ? '2026-12-30 · 冬月廿二 · ${glassEnabled ? '玻璃' : '实底'}'
                      : '2026-12-30 · ${glassEnabled ? '玻璃' : '实底'}',
                  style: TextStyle(
                    fontSize: 12,
                    color: semantic.tertiaryText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '剩 3 天',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
