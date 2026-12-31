import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/navigation_preferences.dart';
import '../../shell/floating_liquid_bottom_bar.dart';

/// Live interactive dock preview powered by the exact same [FloatingLiquidBottomBar]
/// widget used in production shell. Changing preview tab never navigates or calls APIs.
class DockPreview extends StatelessWidget {
  const DockPreview({
    super.key,
    required this.draft,
    required this.previewId,
    required this.onPreviewSelect,
    required this.onPreviewSearch,
    required this.complexBackdrop,
    required this.onToggleBackdrop,
    required this.visualState,
    required this.onToggleCompact,
    this.compact = false,
    this.hasUpdate = false,
  });

  final NavigationPreferences draft;
  final DockId previewId;
  final ValueChanged<DockId> onPreviewSelect;
  final VoidCallback onPreviewSearch;
  final bool complexBackdrop;
  final ValueChanged<bool> onToggleBackdrop;
  final DockScrollVisualState visualState;
  final VoidCallback onToggleCompact;
  final bool compact;
  final bool hasUpdate;

  double heightFor(BuildContext context) {
    if (!compact) return 210;
    final gap = draft.floating ? draft.bottomGap : 0;
    final toolbar = 36 + MediaQuery.textScalerOf(context).scale(12);
    return (draft.height + gap + toolbar).clamp(124.0, 210.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final items = buildConfiguredNavigationItems(
      prefs: draft,
      hasUpdate: hasUpdate,
    );
    final effectiveSelected =
        draft.hidden.contains(previewId) ? null : previewId;

    return RepaintBoundary(
      child: Container(
        height: heightFor(context),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0E1218) : const Color(0xFFEAF0FA),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: semantic.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // Toggleable backdrop (solid vs colorful cards for testing refraction & contrast)
            if (complexBackdrop)
              Positioned.fill(
                child: RepaintBoundary(
                  child: _ComplexSampleBackdrop(
                    isDark: isDark,
                    primary: primary,
                    compact: compact,
                  ),
                ),
              )
            else
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: isDark
                        ? [const Color(0xFF10141B), const Color(0xFF181E29)]
                        : [const Color(0xFFF3F6FC), const Color(0xFFE5ECF8)],
                  ),
                ),
              ),
            ),

          // Top toolbar inside preview
          Positioned(
            top: 8,
            left: 10,
            right: 10,
            child: Row(
              children: [
                _PreviewPillToggle(
                  label: complexBackdrop ? '复杂背景' : '实色背景',
                  icon: complexBackdrop
                      ? Icons.gradient_rounded
                      : Icons.crop_square_rounded,
                  onTap: () => onToggleBackdrop(!complexBackdrop),
                ),
                const SizedBox(width: 6),
                if (draft.effectiveScroll != DockScroll.fixed)
                  _PreviewPillToggle(
                    label: visualState == DockScrollVisualState.expanded
                        ? '展开态'
                        : (visualState == DockScrollVisualState.compact
                            ? '紧凑态'
                            : '已隐藏'),
                    icon: Icons.height_rounded,
                    onTap: onToggleCompact,
                  ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.black : Colors.white)
                        .withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '预览 · ${draft.labelFor(previewId)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Real FloatingLiquidBottomBar anchored at the bottom
          Positioned(
            left: 0,
            right: 0,
            bottom: draft.floating ? draft.bottomGap.toDouble() : 0,
            child: Center(
              child: FloatingLiquidBottomBar(
                items: items,
                selectedId: effectiveSelected,
                onSelectedId: onPreviewSelect,
                prefsOverride: draft,
                visualState: visualState,
                onSearchTap: onPreviewSearch,
                isPreview: true,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _PreviewPillToggle extends StatelessWidget {
  const _PreviewPillToggle({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: (isDark ? Colors.black : Colors.white).withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComplexSampleBackdrop extends StatelessWidget {
  const _ComplexSampleBackdrop({
    required this.isDark,
    required this.primary,
    required this.compact,
  });

  final bool isDark;
  final Color primary;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        const Color(0xFF11223A),
                        const Color(0xFF281A3D),
                        const Color(0xFF123438),
                      ]
                    : [
                        const Color(0xFFD5E5FF),
                        const Color(0xFFE7D9FF),
                        const Color(0xFFCDEFE8),
                      ],
              ),
            ),
          ),
        ),
        Positioned(
          top: compact ? -10 : 28,
          left: 14,
          right: 14,
          child: Column(
            children: [
              _BackdropCard(
                color: primary.withValues(alpha: isDark ? 0.55 : 0.72),
                title: '示例卡片 · 云端存储',
                subtitle: '仅用于检验折射与对比度',
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _BackdropCard(
                      color: const Color(0xFFEC4899)
                          .withValues(alpha: isDark ? 0.42 : 0.62),
                      title: '流媒体',
                      subtitle: '¥28.00',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _BackdropCard(
                      color: const Color(0xFF14B8A6)
                          .withValues(alpha: isDark ? 0.42 : 0.62),
                      title: '云主机',
                      subtitle: '¥46.00',
                    ),
                  ),
                ],
              ),
              if (!compact) ...[
                const SizedBox(height: 8),
                _BackdropCard(
                  color: const Color(0xFFF59E0B)
                      .withValues(alpha: isDark ? 0.42 : 0.62),
                  title: '会员续费 · 今日到期',
                  subtitle: '复杂色块透过玻璃清晰分层',
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _BackdropCard extends StatelessWidget {
  const _BackdropCard({
    required this.color,
    required this.title,
    required this.subtitle,
  });

  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
