import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/glass_spec.dart';
import '../theme/navigation_preferences.dart';
import '../theme/theme_controller.dart';
import 'glass_action.dart';
import 'ios_native_glass_controls.dart';
import 'liquid_glass.dart';

@immutable
class GlassMenuAction {
  const GlassMenuAction({
    required this.id,
    required this.label,
    required this.icon,
    required this.onSelected,
    this.isDanger = false,
    this.badgeText,
  });

  final String id;
  final String label;
  final IconData icon;
  final VoidCallback onSelected;
  final bool isDanger;
  final String? badgeText;
}

/// Anchored horizontal three-dot overflow trigger with a single frosted liquid-glass menu container.
/// - Maintains pressed highlight while menu is open.
/// - Flips automatically inside viewport safe edges.
/// - Restores keyboard/screen-reader focus back to the trigger on close.
class GlassActionMenuButton extends ConsumerStatefulWidget {
  const GlassActionMenuButton({
    super.key,
    required this.actions,
    this.tooltip = '更多操作',
    this.badgeCount = 0,
    this.showDot = false,
    this.loading = false,
  });

  final List<GlassMenuAction> actions;
  final String tooltip;
  final int badgeCount;
  final bool showDot;
  final bool loading;

  @override
  ConsumerState<GlassActionMenuButton> createState() =>
      _GlassActionMenuButtonState();
}

class _GlassActionMenuButtonState extends ConsumerState<GlassActionMenuButton> {
  final FocusNode _triggerFocus = FocusNode();
  bool _open = false;

  @override
  void dispose() {
    _triggerFocus.dispose();
    super.dispose();
  }

  Future<void> _openMenu() async {
    if (_open || widget.actions.isEmpty) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final topLeft = box.localToGlobal(Offset.zero);
    final anchorRect = topLeft & box.size;

    setState(() => _open = true);
    final selected = await Navigator.of(context).push<GlassMenuAction>(
      _AnchoredGlassMenuRoute(
        anchorRect: anchorRect,
        actions: widget.actions,
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (selected != null) {
      selected.onSelected();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _triggerFocus.canRequestFocus) {
          _triggerFocus.requestFocus();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final globalGlass =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final navPrefs = ref.watch(navigationPreferencesProvider);
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iosNativeSupported = !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        (ref.watch(iosNativeGlassControlsSupportedProvider).value ?? false);
    if (iosNativeSupported &&
        globalGlass &&
        navPrefs.glassButtons &&
        navPrefs.preset != GlassPreset.solid &&
        !disableAnim &&
        widget.badgeCount == 0 &&
        !widget.showDot) {
      return IosNativeGlassMenuButton(
        tooltip: widget.tooltip,
        isDark: isDark,
        loading: widget.loading,
        actions: [
          for (final a in widget.actions)
            IosNativeGlassMenuPayloadItem(
              id: a.id,
              label: a.label,
              icon: a.icon,
              isDanger: a.isDanger,
              badgeText: a.badgeText,
              onSelected: a.onSelected,
            ),
        ],
      );
    }
    return GlassIconButton(
      icon: Icons.more_horiz_rounded,
      tooltip: widget.tooltip,
      badgeCount: widget.badgeCount,
      showDot: widget.showDot,
      loading: widget.loading,
      pressedOverride: _open,
      focusNode: _triggerFocus,
      onPressed: widget.actions.isEmpty ? null : _openMenu,
    );
  }
}

class _AnchoredGlassMenuRoute extends PopupRoute<GlassMenuAction> {
  _AnchoredGlassMenuRoute({
    required this.anchorRect,
    required this.actions,
  });

  final Rect anchorRect;
  final List<GlassMenuAction> actions;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.08);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => '关闭菜单';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 160);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _AnchoredGlassMenuOverlay(
      anchorRect: anchorRect,
      actions: actions,
      animation: animation,
    );
  }
}

class _AnchoredGlassMenuOverlay extends ConsumerWidget {
  const _AnchoredGlassMenuOverlay({
    required this.anchorRect,
    required this.actions,
    required this.animation,
  });

  final Rect anchorRect;
  final List<GlassMenuAction> actions;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = MediaQuery.of(context);
    final safe = media.padding;
    final screen = media.size;
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final isDark = theme.brightness == Brightness.dark;
    final globalGlass =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final navPrefs = ref.watch(navigationPreferencesProvider);
    final spec = GlassSpecResolver.resolve(
      role: GlassSurfaceRole.menuContainer,
      isDark: isDark,
      prefs: navPrefs,
      globalGlassEnabled: globalGlass,
      disableAnimations: MediaQuery.disableAnimationsOf(context),
    );

    const double menuWidth = 224.0;
    final double estHeight = math.min(
      actions.length * 48.0 + 16.0,
      math.max(120.0, screen.height - safe.top - safe.bottom - 24.0),
    );

    final spaceBelow = screen.height - safe.bottom - anchorRect.bottom - 8.0;
    final showAbove = spaceBelow < estHeight && anchorRect.top - safe.top > spaceBelow;
    final double top = showAbove
        ? math.max(safe.top + 8.0, anchorRect.top - estHeight - 6.0)
        : math.min(
            screen.height - safe.bottom - estHeight - 8.0,
            anchorRect.bottom + 6.0,
          );

    final double rightAlignedLeft = anchorRect.right - menuWidth;
    final double left = rightAlignedLeft.clamp(
      safe.left + 8.0,
      math.max(safe.left + 8.0, screen.width - safe.right - menuWidth - 8.0),
    );

    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    final menuCard = LiquidGlassSurface(
      borderRadius: 18,
      forceSolid: spec.forceSolid,
      tintColor: semantic.cardSurface,
      tintAlpha: spec.tintAlpha,
      blurRadiusDp: spec.blurRadiusDp,
      refractionHeightDp: spec.refractionHeightDp,
      refractionAmountDp: spec.refractionAmountDp,
      vibrancy: spec.vibrancy,
      highlightAlpha: spec.highlightAlpha,
      readabilityScrimAlpha: spec.readabilityScrimAlpha,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.max(120.0, screen.height - safe.top - safe.bottom - 24.0),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0 && actions[i].isDanger && !actions[i - 1].isDanger)
                  Divider(height: 8, indent: 12, endIndent: 12, color: semantic.border),
                _MenuItemTile(
                  action: actions[i],
                  onTap: () => Navigator.of(context).pop(actions[i]),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: menuWidth,
          child: FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
              alignment: showAbove ? Alignment.bottomRight : Alignment.topRight,
              child: Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: semantic.borderHover, width: 0.8),
                  ),
                  child: menuCard,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuItemTile extends StatelessWidget {
  const _MenuItemTile({
    required this.action,
    required this.onTap,
  });

  final GlassMenuAction action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    final fg = action.isDanger
        ? semantic.danger
        : Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(action.icon, size: 19, color: fg),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
              if (action.badgeText != null && action.badgeText!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: semantic.fill2,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    action.badgeText!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: semantic.secondaryText,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
