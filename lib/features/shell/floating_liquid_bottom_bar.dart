import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/glass_spec.dart';
import '../../core/theme/navigation_preferences.dart';
import '../../core/theme/surface_policy.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/glass_action.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../core/widgets/responsive_layout.dart';
import 'dock_geometry.dart';
import 'dock_scroll_controller.dart';
import 'navigation_items.dart';

export 'dock_geometry.dart';
export 'dock_scroll_controller.dart';
export 'navigation_items.dart';

/// Shared customizable liquid-glass bottom dock renderer (used by both MainShell and DockPreview).
///
/// - Routes strictly by [DockId] (never mutates or assumes visual array index equals GoRouter branch).
/// - Supports floating capsule & docked bar, 3 label modes, inline/detached search action,
///   scroll compact/hide visual states, drag preview/cancel, single haptic per slot, and optical fallback.
class FloatingLiquidBottomBar extends ConsumerStatefulWidget {
  const FloatingLiquidBottomBar({
    super.key,
    required this.items,
    this.selectedId,
    this.onSelectedId,
    this.selectedIndex,
    this.onSelected,
    this.prefsOverride,
    this.visualState = DockScrollVisualState.expanded,
    this.onSearchTap,
    this.isPreview = false,
  });

  final List<FloatingDockItem> items;

  /// Preferred ID-based selection (`null` when viewing a hidden branch so no wrong tab highlights).
  final DockId? selectedId;
  final ValueChanged<DockId>? onSelectedId;

  /// Legacy index-based compatibility API for standalone widget tests.
  final int? selectedIndex;
  final ValueChanged<int>? onSelected;

  /// Optional draft preferences when rendered inside [DockPreview].
  final NavigationPreferences? prefsOverride;

  /// Current scroll visual state (ignored when fixed or preview forces expanded).
  final DockScrollVisualState visualState;

  /// Callback for inline or detached search action button.
  final VoidCallback? onSearchTap;

  final bool isPreview;

  @override
  ConsumerState<FloatingLiquidBottomBar> createState() =>
      _FloatingLiquidBottomBarState();
}

class _FloatingLiquidBottomBarState
    extends ConsumerState<FloatingLiquidBottomBar>
    with TickerProviderStateMixin {
  late final AnimationController _posCtrl;
  late final AnimationController _pressCtrl;
  late final AnimationController _dragOffsetCtrl;

  double _tabWidth = 0;
  double _totalWidth = 0;
  bool _isDragging = false;
  bool _dragSuppressed = false;
  int _lastHapticSlot = -1;
  Offset? _touchNormalized;

  static const _springStandard = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 26.0,
  );
  static const _springBouncy = SpringDescription(
    mass: 1.0,
    stiffness: 340.0,
    damping: 19.0,
  );
  static const _springRelease = SpringDescription(
    mass: 1.0,
    stiffness: 300.0,
    damping: 18.0,
  );

  int? get _selectedSlot {
    if (widget.selectedId != null) {
      final idx = widget.items.indexWhere((e) => e.id == widget.selectedId);
      return idx >= 0 ? idx : null;
    }
    final legacy = widget.selectedIndex;
    if (legacy != null && legacy >= 0 && legacy < widget.items.length) {
      return legacy;
    }
    return null;
  }

  NavigationPreferences get _prefs =>
      widget.prefsOverride ?? ref.read(navigationPreferencesProvider);

  @override
  void initState() {
    super.initState();
    final slot = _selectedSlot ?? 0;
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: slot.toDouble(),
    );
    _pressCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 0.0,
    );
    _dragOffsetCtrl = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    );
    _lastHapticSlot = slot;
  }

  @override
  void didUpdateWidget(covariant FloatingLiquidBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final itemsChanged = oldWidget.items.length != widget.items.length ||
        !_sameIds(oldWidget.items, widget.items);
    final prefsChanged = oldWidget.prefsOverride != widget.prefsOverride;

    // Cancel any active drag cleanly if configuration/items mutated mid-gesture.
    if (_isDragging && (itemsChanged || prefsChanged)) {
      _cancelActiveDrag(snapToCurrent: true);
    }

    final slot = _selectedSlot;
    if (!_isDragging && slot != null) {
      final oldSlot = _slotFor(oldWidget);
      if (slot != oldSlot || itemsChanged) {
        _animatePositionTo(slot.toDouble());
        _lastHapticSlot = slot;
      }
    }
  }

  static bool _sameIds(List<FloatingDockItem> a, List<FloatingDockItem> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].isSearchAction != b[i].isSearchAction) {
        return false;
      }
    }
    return true;
  }

  int? _slotFor(FloatingLiquidBottomBar w) {
    if (w.selectedId != null) {
      final idx = w.items.indexWhere((e) => e.id == w.selectedId);
      return idx >= 0 ? idx : null;
    }
    if (w.selectedIndex != null &&
        w.selectedIndex! >= 0 &&
        w.selectedIndex! < w.items.length) {
      return w.selectedIndex;
    }
    return null;
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _pressCtrl.dispose();
    _dragOffsetCtrl.dispose();
    super.dispose();
  }

  bool _allowMotion(BuildContext context, NavigationPreferences prefs) {
    return SurfacePolicy.allowMotionWith(context, prefs.motion);
  }

  void _animatePositionTo(double target) {
    final prefs = _prefs;
    if (!mounted || !_allowMotion(context, prefs)) {
      _posCtrl.value = target;
      return;
    }
    final spring = prefs.motion == DockMotion.bouncy
        ? _springBouncy
        : _springStandard;
    _posCtrl.animateWith(
      SpringSimulation(spring, _posCtrl.value, target, _posCtrl.velocity),
    );
  }

  void _emitHaptic(NavigationPreferences prefs) {
    if (prefs.haptics) {
      HapticFeedback.selectionClick();
    }
  }

  void _selectSlot(int index, {bool emitHaptic = true}) {
    if (index < 0 || index >= widget.items.length) return;
    final item = widget.items[index];
    if (item.isSearchAction) {
      if (emitHaptic) _emitHaptic(_prefs);
      widget.onSearchTap?.call();
      return;
    }
    if (emitHaptic) _emitHaptic(_prefs);
    _lastHapticSlot = index;
    _animatePositionTo(index.toDouble());
    if (widget.onSelectedId != null) {
      widget.onSelectedId!(item.id);
    } else if (widget.onSelected != null) {
      widget.onSelected!(index);
    }
  }

  void _cancelActiveDrag({bool snapToCurrent = false}) {
    _isDragging = false;
    _dragSuppressed = false;
    _touchNormalized = null;
    final slot = _selectedSlot;
    if (slot != null) {
      if (snapToCurrent) {
        _posCtrl.value = slot.toDouble();
      } else {
        _animatePositionTo(slot.toDouble());
      }
      _lastHapticSlot = slot;
    }
    _pressCtrl.animateTo(0.0, curve: Curves.easeOutCubic);
    _dragOffsetCtrl.animateWith(
      SpringSimulation(_springRelease, _dragOffsetCtrl.value, 0.0, 0.0),
    );
  }

  void _onDragStart(
    DragStartDetails details,
    NavigationPreferences prefs,
    DockResolvedLayout layout,
    int navSlotCount,
  ) {
    if (!prefs.drag || navSlotCount <= 1) {
      _dragSuppressed = true;
      return;
    }
    // Avoid competing with system edge-back gestures when docked full-width.
    if (!layout.floating) {
      final lx = details.localPosition.dx;
      if (lx < 20.0 || (_totalWidth > 0 && lx > _totalWidth - 20.0)) {
        _dragSuppressed = true;
        return;
      }
    }
    _dragSuppressed = false;
    _isDragging = true;
    _lastHapticSlot = _selectedSlot ?? _posCtrl.value.round().clamp(0, navSlotCount - 1);
    _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
    if (_totalWidth > 1) {
      _touchNormalized = Offset(
        ((details.localPosition.dx / _totalWidth) * 2.0 - 1.0).clamp(-1.0, 1.0),
        0.0,
      );
    }
  }

  void _onDragUpdate(
    DragUpdateDetails details,
    NavigationPreferences prefs,
    int navSlotCount,
  ) {
    if (_dragSuppressed || !_isDragging || _tabWidth <= 0 || navSlotCount <= 1) {
      return;
    }
    final maxIdx = (navSlotCount - 1).toDouble();
    final nextPos =
        (_posCtrl.value + details.delta.dx / _tabWidth).clamp(0.0, maxIdx);
    _posCtrl.value = nextPos;
    _dragOffsetCtrl.value += details.delta.dx;
    if (_totalWidth > 1) {
      _touchNormalized = Offset(
        ((details.localPosition.dx / _totalWidth) * 2.0 - 1.0).clamp(-1.0, 1.0),
        0.0,
      );
    }

    final nearest = nextPos.round().clamp(0, navSlotCount - 1);
    if (nearest != _lastHapticSlot) {
      _lastHapticSlot = nearest;
      _emitHaptic(prefs);
    }
  }

  void _onDragEnd(
    DragEndDetails details,
    NavigationPreferences prefs,
    int navSlotCount,
  ) {
    if (_dragSuppressed || !_isDragging) {
      _dragSuppressed = false;
      return;
    }
    _isDragging = false;
    _touchNormalized = null;
    final maxIdx = math.max(0, navSlotCount - 1);
    final target = _posCtrl.value.round().clamp(0, maxIdx);
    final currentSlot = _selectedSlot;
    _animatePositionTo(target.toDouble());
    _pressCtrl.animateTo(0.0, curve: Curves.easeOutCubic);
    _dragOffsetCtrl.animateWith(
      SpringSimulation(
        _springRelease,
        _dragOffsetCtrl.value,
        0.0,
        details.velocity.pixelsPerSecond.dx / 20.0,
      ),
    );
    if (target != currentSlot) {
      // Haptic already fired when crossing into target slot; commit ONCE.
      _selectSlot(target, emitHaptic: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final NavigationPreferences prefs =
        widget.prefsOverride ?? ref.watch(navigationPreferencesProvider);
    final globalGlass =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final allowMotion = SurfacePolicy.allowMotionWith(context, prefs.motion);
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final safePad = widget.isPreview ? EdgeInsets.zero : MediaQuery.paddingOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(14.0) / 14.0;
    final isCompactLand = !widget.isPreview && context.isCompactLandscape;

    final baseSpec = GlassSpecResolver.resolve(
      role: GlassSurfaceRole.dockBase,
      isDark: isDark,
      prefs: prefs,
      globalGlassEnabled: globalGlass,
      disableAnimations: disableAnim,
    );

    final isHidden = widget.visualState == DockScrollVisualState.hidden &&
        prefs.effectiveScroll == DockScroll.hide;
    final isCompactVisual =
        widget.visualState == DockScrollVisualState.compact &&
            prefs.effectiveScroll == DockScroll.compact;

    return LayoutBuilder(
      builder: (context, constraints) {
        final parentW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final layout = DockGeometry.resolve(
          prefs: prefs,
          parentWidth: parentW,
          safePadding: safePad,
          isCompactLandscape: isCompactLand,
          textScale: textScale,
          visibleNavCount: widget.items.length,
          showBottomBar: true,
        );

        final effLabels = isCompactVisual ? DockLabels.icons : layout.effectiveLabels;
        final showInlineSearch = layout.effectiveSearch == DockSearch.inline;
        final showDetachedSearch = layout.effectiveSearch == DockSearch.detached;

        final displayItems = <FloatingDockItem>[
          ...widget.items,
          if (showInlineSearch)
            const FloatingDockItem(
              id: DockId.subscriptions,
              icon: Icons.search_rounded,
              selectedIcon: Icons.search_rounded,
              label: '搜索',
              isSearchAction: true,
            ),
        ];

        final navSlotCount = widget.items.length;
        final totalSlots = displayItems.length;
        final barWidth = layout.barWidth.clamp(120.0, parentW);
        final visualBarHeight = isCompactVisual
            ? math.max(48.0, layout.barHeight - 10.0)
            : layout.barHeight;
        final visualIndicatorHeight = math.max(40.0, visualBarHeight - 8.0);
        final barRadius = layout.floating ? null : 0.0;

        _totalWidth = barWidth;
        _tabWidth = ((barWidth - 8.0) / math.max(1, totalSlots))
            .clamp(1.0, double.infinity);

        final currentSlot = _selectedSlot;

        final dockBar = SizedBox(
          width: barWidth,
          height: visualBarHeight,
          child: AnimatedBuilder(
            animation: Listenable.merge([_posCtrl, _pressCtrl, _dragOffsetCtrl]),
            builder: (context, _) {
              final p = allowMotion ? _pressCtrl.value.clamp(0.0, 1.0) : 0.0;
              final maxNavIdx = math.max(0, navSlotCount - 1).toDouble();
              final pos = _posCtrl.value.clamp(0.0, maxNavIdx);
              final rawFrac = allowMotion && _totalWidth > 0
                  ? (_dragOffsetCtrl.value / _totalWidth).clamp(-1.0, 1.0)
                  : 0.0;
              final rubberBand = allowMotion && layout.floating
                  ? 4.0 * rawFrac.sign * Curves.easeOut.transform(rawFrac.abs())
                  : 0.0;
              final panelScale = allowMotion && layout.floating
                  ? lerpDouble(
                      1.0,
                      1.0 + 12.0 / (_totalWidth > 1 ? _totalWidth : 1),
                      p,
                    )!
                  : 1.0;

              final velocityFactor = allowMotion ? (_posCtrl.velocity / 10.0) : 0.0;
              final baseDropletScale =
                  allowMotion ? lerpDouble(1.0, 1.24, p)! : 1.0;
              final dropletScaleX = allowMotion
                  ? baseDropletScale /
                      (1.0 - (velocityFactor * 0.72).clamp(-0.18, 0.18))
                  : 1.0;
              final dropletScaleY = allowMotion
                  ? baseDropletScale *
                      (1.0 - (velocityFactor * 0.24).clamp(-0.18, 0.18))
                  : 1.0;

              final dropletLeft = 4.0 + pos * _tabWidth + rubberBand;
              final activeNearest = currentSlot == null && !_isDragging
                  ? -1
                  : pos.round().clamp(0, math.max(0, navSlotCount - 1));

              final indicatorSpec = GlassSpecResolver.resolve(
                role: GlassSurfaceRole.dockIndicator,
                isDark: isDark,
                prefs: prefs,
                globalGlassEnabled: globalGlass,
                disableAnimations: disableAnim,
                isPressed: p > 0.05,
                dragProgress: p,
              );

              return Transform.translate(
                offset: Offset(rubberBand, 0),
                child: Transform.scale(
                  scale: panelScale,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: (d) =>
                        _onDragStart(d, prefs, layout, navSlotCount),
                    onHorizontalDragUpdate: (d) =>
                        _onDragUpdate(d, prefs, navSlotCount),
                    onHorizontalDragEnd: (d) =>
                        _onDragEnd(d, prefs, navSlotCount),
                    onHorizontalDragCancel: () =>
                        _cancelActiveDrag(snapToCurrent: false),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // 1) Base lens layer
                        Positioned.fill(
                          child: LiquidGlassSurface(
                            borderRadius: barRadius,
                            forceSolid: baseSpec.forceSolid,
                            interactive: true,
                            showShadow: layout.floating,
                            refractionHeightDp: baseSpec.refractionHeightDp,
                            refractionAmountDp: baseSpec.refractionAmountDp,
                            blurRadiusDp: baseSpec.blurRadiusDp,
                            vibrancy: baseSpec.vibrancy,
                            highlightAlpha: baseSpec.highlightAlpha,
                            readabilityScrimAlpha: baseSpec.readabilityScrimAlpha,
                            tintColor: semantic.cardSurface,
                            tintAlpha: baseSpec.tintAlpha,
                            touchOffsetNormalized: _isDragging ? _touchNormalized : null,
                            child: const SizedBox.expand(),
                          ),
                        ),

                        // 2) Active elastic droplet indicator (hidden when visiting a hidden branch)
                        if (activeNearest >= 0)
                          Positioned(
                            left: dropletLeft,
                            top: 4,
                            width: _tabWidth,
                            height: visualIndicatorHeight,
                            child: IgnorePointer(
                              child: Transform.scale(
                                scaleX: dropletScaleX,
                                scaleY: dropletScaleY,
                                // Live refractive BackdropFilter on the indicator only while dragging/pressing
                                // to eliminate nested double-BackdropFilter GPU passes during list scrolling.
                                child: !indicatorSpec.forceSolid && (_isDragging || p >= 0.02)
                                    ? LiquidGlassSurface(
                                        borderRadius: null,
                                        clearStyle: true,
                                        interactive: true,
                                        showShadow: p > 0.05,
                                        refractionHeightDp:
                                            indicatorSpec.refractionHeightDp,
                                        refractionAmountDp:
                                            indicatorSpec.refractionAmountDp,
                                        depthEffect: true,
                                        chromaticAberration:
                                            indicatorSpec.chromaticAberration,
                                        blurRadiusDp: indicatorSpec.blurRadiusDp,
                                        vibrancy: indicatorSpec.vibrancy,
                                        highlightAlpha:
                                            indicatorSpec.highlightAlpha,
                                        innerShadowAlpha:
                                            indicatorSpec.innerShadowAlpha,
                                        tintColor: isDark
                                            ? Colors.white
                                            : accent,
                                        tintAlpha: isDark
                                            ? lerpDouble(0.14, 0.05, p)!
                                            : lerpDouble(0.12, 0.04, p)!,
                                        child: const SizedBox.expand(),
                                      )
                                    : DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(999),
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: indicatorSpec.forceSolid
                                                ? [
                                                    accent.withValues(alpha: 0.16),
                                                    accent.withValues(alpha: 0.16),
                                                  ]
                                                : (isDark
                                                    ? [
                                                        Colors.white.withValues(alpha: 0.18),
                                                        Colors.white.withValues(alpha: 0.09),
                                                      ]
                                                    : [
                                                        accent.withValues(alpha: 0.16),
                                                        accent.withValues(alpha: 0.08),
                                                      ]),
                                          ),
                                          border: indicatorSpec.forceSolid
                                              ? null
                                              : Border.all(
                                                  color: Colors.white.withValues(
                                                    alpha: (isDark ? 0.22 : 0.65) *
                                                        indicatorSpec.highlightAlpha.clamp(0.4, 1.2),
                                                  ),
                                                  width: 0.85,
                                                ),
                                        ),
                                      ),
                              ),
                            ),
                          ),

                        // 3) Crisp labels/icons/badges strictly above filters
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              children: [
                                for (var i = 0; i < totalSlots; i++)
                                  Expanded(
                                    child: _DockTabButton(
                                      item: displayItems[i],
                                      labelMode: effLabels,
                                      selected: !displayItems[i].isSearchAction &&
                                          i == activeNearest,
                                      accent: accent,
                                      inactiveColor: semantic.secondaryText,
                                      isDark: isDark,
                                      scale: lerpDouble(
                                        1.0,
                                        1.08,
                                        (!displayItems[i].isSearchAction &&
                                                i == activeNearest)
                                            ? p
                                            : 0.0,
                                      )!,
                                      onTap: () => _selectSlot(i),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        );

        final Widget rowContent;
        if (showDetachedSearch) {
          final btnSize = visualBarHeight;
          rowContent = Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(child: dockBar),
              SizedBox(width: layout.detachedGap),
              GlassIconButton(
                key: const Key('dock_detached_search_button'),
                icon: Icons.search_rounded,
                tooltip: '搜索订阅',
                diameter: btnSize,
                iconSize: 23,
                tone: GlassActionTone.neutral,
                onPressed: widget.onSearchTap ?? () {},
              ),
            ],
          );
        } else {
          rowContent = dockBar;
        }

        final animDur = allowMotion
            ? const Duration(milliseconds: 220)
            : Duration.zero;

        return ExcludeSemantics(
          excluding: isHidden,
          child: IgnorePointer(
            ignoring: isHidden,
            child: AnimatedSlide(
              duration: animDur,
              curve: Curves.easeOutCubic,
              offset: isHidden ? const Offset(0, 1.35) : Offset.zero,
              child: AnimatedOpacity(
                duration: animDur,
                opacity: isHidden ? 0.0 : 1.0,
                child: rowContent,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DockTabButton extends StatelessWidget {
  const _DockTabButton({
    required this.item,
    required this.labelMode,
    required this.selected,
    required this.accent,
    required this.inactiveColor,
    required this.isDark,
    required this.scale,
    required this.onTap,
  });

  final FloatingDockItem item;
  final DockLabels labelMode;
  final bool selected;
  final Color accent;
  final Color inactiveColor;
  final bool isDark;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? accent : inactiveColor;
    final parts = <String>[item.label];
    if (item.semanticPurpose != null) {
      parts.add('原用途：${item.semanticPurpose}');
    }
    if (item.showBadge && item.badgeSemanticHint != null) {
      parts.add(item.badgeSemanticHint!);
    }
    final semanticLabel = item.isSearchAction ? '搜索订阅' : parts.join('，');

    final showIcon = labelMode != DockLabels.text;
    final showText = labelMode != DockLabels.icons;

    final iconStack = Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(
          selected ? item.selectedIcon : item.icon,
          size: labelMode == DockLabels.icons ? 24 : 22,
          color: fg,
        ),
        if (item.showBadge)
          Positioned(
            right: -3,
            top: -2,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: context.semantic.danger,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark ? Colors.black : Colors.white,
                  width: 1.2,
                ),
              ),
            ),
          ),
      ],
    );

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Transform.scale(
            scale: scale,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showIcon) iconStack,
                  if (showIcon && showText) const SizedBox(height: 2),
                  if (showText)
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: labelMode == DockLabels.text ? 13.0 : 10.5,
                            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                            color: fg,
                          ),
                        ),
                        if (!showIcon && item.showBadge)
                          Positioned(
                            right: -7,
                            top: -2,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: context.semantic.danger,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
