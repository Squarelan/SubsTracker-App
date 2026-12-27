import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/glass_spec.dart';
import '../theme/navigation_preferences.dart';
import '../theme/surface_policy.dart';
import '../theme/theme_controller.dart';
import 'ios_native_glass_controls.dart';
import 'liquid_glass.dart';

enum GlassActionTone { neutral, accent, danger, subtleRow }

enum GlassCapsuleSize { toolbar, primary }

Offset _normalizeTouch(Offset local, Size size) {
  final w = size.width > 1 ? size.width : 1.0;
  final h = size.height > 1 ? size.height : 1.0;
  return Offset(
    ((local.dx / w) * 2.0 - 1.0).clamp(-1.0, 1.0),
    ((local.dy / h) * 2.0 - 1.0).clamp(-1.0, 1.0),
  );
}

/// Shared circular liquid-glass action button (V3 §2).
/// - Toolbar visual circle: 40×40 (icon 21), minimum hit area 48×48.
/// - Subtle row visual circle: 32×32 (icon 19), lightweight paint with ZERO BackdropFilter / PlatformView.
/// - Dragging outside the hit area cancels press highlight and suppresses action & haptic.
class GlassIconButton extends ConsumerStatefulWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.semanticLabel,
    this.tone = GlassActionTone.neutral,
    this.diameter = 40.0,
    this.iconSize = 21.0,
    this.badgeCount = 0,
    this.showDot = false,
    this.loading = false,
    this.pressedOverride = false,
    this.focusNode,
    this.foregroundColor,
  });

  /// Lightweight painted circle for high-density list/grid rows (ZERO blur sampling).
  const GlassIconButton.subtleRow({
    super.key,
    this.icon = Icons.more_horiz_rounded,
    required this.onPressed,
    this.tooltip,
    this.semanticLabel,
    this.diameter = 32.0,
    this.iconSize = 18.0,
    this.badgeCount = 0,
    this.showDot = false,
    this.loading = false,
    this.pressedOverride = false,
    this.focusNode,
    this.foregroundColor,
  }) : tone = GlassActionTone.subtleRow;

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final String? semanticLabel;
  final GlassActionTone tone;
  final double diameter;
  final double iconSize;
  final int badgeCount;
  final bool showDot;
  final bool loading;
  final bool pressedOverride;
  final FocusNode? focusNode;
  final Color? foregroundColor;

  @override
  ConsumerState<GlassIconButton> createState() => _GlassIconButtonState();
}

class _GlassIconButtonState extends ConsumerState<GlassIconButton> {
  final GlobalKey _hitKey = GlobalKey();
  int? _activePointer;
  bool _pressed = false;
  bool _dragCancelled = false;
  Offset? _touchNormalized;

  bool get _enabled => widget.onPressed != null && !widget.loading;
  bool get _visuallyPressed =>
      widget.pressedOverride || (_enabled && _pressed && !_dragCancelled);

  void _triggerHapticIfAllowed() {
    final prefs = ref.read(navigationPreferencesProvider);
    if (prefs.haptics) {
      HapticFeedback.selectionClick();
    }
  }

  void _activate() {
    if (!_enabled) return;
    _triggerHapticIfAllowed();
    widget.onPressed!();
  }

  void _onPointerDown(PointerDownEvent e) {
    if (!_enabled || _activePointer != null) return;
    final box = _hitKey.currentContext?.findRenderObject() as RenderBox?;
    setState(() {
      _activePointer = e.pointer;
      _pressed = true;
      _dragCancelled = false;
      _touchNormalized =
          box != null && box.hasSize ? _normalizeTouch(e.localPosition, box.size) : Offset.zero;
    });
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    final box = _hitKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final padded = Rect.fromLTWH(-4, -4, box.size.width + 8, box.size.height + 8);
    final inside = padded.contains(e.localPosition);
    if (!inside) {
      if (!_dragCancelled) {
        setState(() {
          _dragCancelled = true;
          _pressed = false;
          _touchNormalized = null;
        });
      }
      return;
    }
    setState(() {
      _dragCancelled = false;
      _pressed = true;
      _touchNormalized = _normalizeTouch(e.localPosition, box.size);
    });
  }

  void _onPointerUp(PointerUpEvent e) {
    if (e.pointer != _activePointer) return;
    final shouldFire = _enabled && !_dragCancelled;
    setState(() {
      _activePointer = null;
      _pressed = false;
      _dragCancelled = false;
      _touchNormalized = null;
    });
    if (shouldFire) _activate();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (e.pointer != _activePointer) return;
    setState(() {
      _activePointer = null;
      _pressed = false;
      _dragCancelled = false;
      _touchNormalized = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final isDark = theme.brightness == Brightness.dark;
    final globalGlass =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final navPrefs = ref.watch(navigationPreferencesProvider);
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final allowMotion = SurfacePolicy.allowMotionWith(context, navPrefs.motion);
    final isSubtle = widget.tone == GlassActionTone.subtleRow;

    final role = isSubtle
        ? GlassSurfaceRole.subtleRowButton
        : GlassSurfaceRole.iconButton;
    final spec = GlassSpecResolver.resolve(
      role: role,
      isDark: isDark,
      prefs: navPrefs,
      globalGlassEnabled: globalGlass,
      disableAnimations: disableAnim,
      isPressed: _visuallyPressed,
    );

    final Color baseTint = switch (widget.tone) {
      GlassActionTone.accent => theme.colorScheme.primary,
      GlassActionTone.danger => semantic.danger,
      GlassActionTone.subtleRow =>
        isDark ? const Color(0xFF272C36) : const Color(0xFFFFFFFF),
      GlassActionTone.neutral => semantic.cardSurface,
    };

    final Color effectiveBg = !_enabled
        ? semantic.fill2
        : Color.alphaBlend(
            baseTint.withValues(alpha: spec.tintAlpha),
            theme.scaffoldBackgroundColor,
          );

    final Color fg = !_enabled
        ? semantic.tertiaryText
        : widget.foregroundColor ??
            switch (widget.tone) {
              GlassActionTone.accent => readableForegroundFor(baseTint),
              GlassActionTone.danger => readableForegroundFor(baseTint),
              GlassActionTone.subtleRow => semantic.secondaryText,
              GlassActionTone.neutral =>
                readableForegroundFor(effectiveBg, darkColor: theme.colorScheme.onSurface),
            };

    final targetSize =
        widget.diameter < SurfacePolicy.minTouchTarget
            ? SurfacePolicy.minTouchTarget
            : widget.diameter;

    final iosNativeSupported = !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        (ref.watch(iosNativeGlassControlsSupportedProvider).value ?? false);
    if (iosNativeSupported &&
        !isSubtle &&
        globalGlass &&
        navPrefs.glassButtons &&
        !disableAnim &&
        iconDataToSfSymbol(widget.icon) != null &&
        widget.badgeCount == 0 &&
        !widget.showDot) {
      return Semantics(
        button: true,
        enabled: _enabled,
        label: widget.semanticLabel ?? widget.tooltip,
        excludeSemantics: true,
        child: SizedBox(
          width: targetSize,
          height: targetSize,
          child: Center(
            child: IosNativeGlassButton(
              isCircle: true,
              tone: widget.tone.name,
              isDark: isDark,
              tintColor: baseTint,
              enabled: _enabled,
              loading: widget.loading,
              icon: widget.icon,
              accessibilityLabel: widget.semanticLabel ?? widget.tooltip,
              width: widget.diameter,
              height: widget.diameter,
              onPressed: _enabled ? _activate : null,
            ),
          ),
        ),
      );
    }

    final Widget iconCore = widget.loading
        ? SizedBox(
            width: widget.iconSize - 3,
            height: widget.iconSize - 3,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: fg,
            ),
          )
        : Icon(widget.icon, size: widget.iconSize, color: fg);

    final opaqueHeader = GlassOpaqueBackdropScope.isOpaqueOf(context);
    Widget visualCircle;
    if (isSubtle || spec.forceSolid || !_enabled || opaqueHeader) {
      final highlightColor = isDark
          ? Colors.white.withValues(alpha: _visuallyPressed ? 0.28 : 0.14)
          : Colors.white.withValues(alpha: _visuallyPressed ? 0.90 : 0.72);
      final subtleBorder = isDark
          ? Colors.white.withValues(alpha: _visuallyPressed ? 0.22 : 0.12)
          : Colors.black.withValues(alpha: _visuallyPressed ? 0.14 : 0.08);
      final touch = _visuallyPressed ? _touchNormalized : null;
      final useGlassLook = opaqueHeader && !isSubtle && !spec.forceSolid && _enabled;
      visualCircle = Container(
        width: widget.diameter,
        height: widget.diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: !_enabled
                ? [semantic.fill2, semantic.fill2]
                : (isSubtle || useGlassLook)
                    ? [
                        baseTint.withValues(
                          alpha: _visuallyPressed
                              ? (isDark ? 0.62 : 0.94)
                              : (widget.tone == GlassActionTone.accent
                                  ? (isDark ? 0.90 : 0.96)
                                  : spec.tintAlpha.clamp(0.42, 0.92)),
                        ),
                        baseTint.withValues(
                          alpha: widget.tone == GlassActionTone.accent
                              ? (isDark ? 0.76 : 0.86)
                              : (spec.tintAlpha * 0.78).clamp(0.18, 0.90),
                        ),
                      ]
                    : [
                        Color.alphaBlend(
                          highlightColor.withValues(alpha: 0.12),
                          baseTint,
                        ),
                        baseTint,
                      ],
          ),
          border: Border.all(
            color: isSubtle
                ? (isDark ? highlightColor : subtleBorder)
                : (!_enabled ? semantic.border : highlightColor),
            width: 0.85,
          ),
          boxShadow: isSubtle
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.10),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
        ),
        clipBehavior: touch != null ? Clip.antiAlias : Clip.none,
        child: touch != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(
                            touch.dx.clamp(-1.0, 1.0),
                            touch.dy.clamp(-1.0, 1.0),
                          ),
                          radius: 0.95,
                          colors: [
                            Colors.white.withValues(alpha: isDark ? 0.26 : 0.44),
                            Colors.white.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Center(child: iconCore),
                ],
              )
            : Center(child: iconCore),
      );
    } else {
      visualCircle = SizedBox(
        width: widget.diameter,
        height: widget.diameter,
        child: LiquidGlassSurface(
          borderRadius: null,
          interactive: true,
          showShadow: widget.tone == GlassActionTone.accent,
          tintColor: baseTint,
          tintAlpha: widget.tone == GlassActionTone.accent
              ? (isDark ? 0.82 : 0.88)
              : spec.tintAlpha,
          refractionHeightDp: spec.refractionHeightDp,
          refractionAmountDp: spec.refractionAmountDp,
          blurRadiusDp: spec.blurRadiusDp,
          vibrancy: spec.vibrancy,
          highlightAlpha: spec.highlightAlpha,
          innerShadowAlpha: spec.innerShadowAlpha,
          readabilityScrimAlpha: spec.readabilityScrimAlpha,
          touchOffsetNormalized: _visuallyPressed ? _touchNormalized : null,
          child: Center(child: iconCore),
        ),
      );
    }

    if (widget.badgeCount > 0 || widget.showDot) {
      visualCircle = Stack(
        clipBehavior: Clip.none,
        children: [
          visualCircle,
          if (widget.badgeCount > 0)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: semantic.danger,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isDark ? Colors.black : Colors.white,
                    width: 1.2,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  widget.badgeCount > 99 ? '99+' : '${widget.badgeCount}',
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            )
          else if (widget.showDot)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: semantic.danger,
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
    }

    final animDuration = allowMotion
        ? (_visuallyPressed
            ? SurfacePolicy.tapFeedbackDuration
            : SurfacePolicy.releaseFeedbackDuration)
        : Duration.zero;
    final animCurve = _visuallyPressed
        ? Curves.easeOutCubic
        : (navPrefs.motion == DockMotion.bouncy
            ? Curves.elasticOut
            : Curves.easeOutBack);

    final semLabel = widget.semanticLabel ?? widget.tooltip;
    final interactiveBox = Focus(
      focusNode: widget.focusNode,
      onKeyEvent: (_, event) {
        if (!_enabled) return KeyEventResult.ignored;
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          _activate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Claim taps in the gesture arena so nested row `⋯` never bubbles to parent InkWell.
        onTap: () {},
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: SizedBox(
            key: _hitKey,
            width: targetSize,
            height: targetSize,
            child: Center(
              child: AnimatedScale(
                scale: (_enabled && allowMotion && _visuallyPressed) ? 0.94 : 1.0,
                duration: animDuration,
                curve: animCurve,
                child: visualCircle,
              ),
            ),
          ),
        ),
      ),
    );

    final wrapped = Semantics(
      button: true,
      enabled: _enabled,
      label: semLabel,
      onTap: _enabled ? _activate : null,
      excludeSemantics: true,
      child: interactiveBox,
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      return Tooltip(
        message: widget.tooltip!,
        child: wrapped,
      );
    }
    return wrapped;
  }
}

/// Shared liquid-glass capsule button (V3 §2): Save/Confirm toolbar pills and primary/secondary long actions.
/// - Toolbar: min 66×40, horizontal padding 16.
/// - Primary: min height 48, wraps text gracefully at 1.5× font scale.
/// - Loading locks button width in-place and blocks duplicate taps.
class GlassCapsuleButton extends ConsumerStatefulWidget {
  const GlassCapsuleButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = GlassActionTone.accent,
    this.size = GlassCapsuleSize.primary,
    this.loading = false,
    this.expand = false,
    this.semanticLabel,
    this.focusNode,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final GlassActionTone tone;
  final GlassCapsuleSize size;
  final bool loading;
  final bool expand;
  final String? semanticLabel;
  final FocusNode? focusNode;

  @override
  ConsumerState<GlassCapsuleButton> createState() => _GlassCapsuleButtonState();
}

class _GlassCapsuleButtonState extends ConsumerState<GlassCapsuleButton> {
  final GlobalKey _hitKey = GlobalKey();
  int? _activePointer;
  bool _pressed = false;
  bool _dragCancelled = false;
  Offset? _touchNormalized;

  bool get _enabled => widget.onPressed != null && !widget.loading;
  bool get _visuallyPressed => _enabled && _pressed && !_dragCancelled;

  void _triggerHapticIfAllowed() {
    final prefs = ref.read(navigationPreferencesProvider);
    if (prefs.haptics) {
      HapticFeedback.selectionClick();
    }
  }

  void _activate() {
    if (!_enabled) return;
    _triggerHapticIfAllowed();
    widget.onPressed!();
  }

  void _onPointerDown(PointerDownEvent e) {
    if (!_enabled || _activePointer != null) return;
    final box = _hitKey.currentContext?.findRenderObject() as RenderBox?;
    setState(() {
      _activePointer = e.pointer;
      _pressed = true;
      _dragCancelled = false;
      _touchNormalized =
          box != null && box.hasSize ? _normalizeTouch(e.localPosition, box.size) : Offset.zero;
    });
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    final box = _hitKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final padded = Rect.fromLTWH(-4, -4, box.size.width + 8, box.size.height + 8);
    if (!padded.contains(e.localPosition)) {
      if (!_dragCancelled) {
        setState(() {
          _dragCancelled = true;
          _pressed = false;
          _touchNormalized = null;
        });
      }
      return;
    }
    setState(() {
      _dragCancelled = false;
      _pressed = true;
      _touchNormalized = _normalizeTouch(e.localPosition, box.size);
    });
  }

  void _onPointerUp(PointerUpEvent e) {
    if (e.pointer != _activePointer) return;
    final shouldFire = _enabled && !_dragCancelled;
    setState(() {
      _activePointer = null;
      _pressed = false;
      _dragCancelled = false;
      _touchNormalized = null;
    });
    if (shouldFire) _activate();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (e.pointer != _activePointer) return;
    setState(() {
      _activePointer = null;
      _pressed = false;
      _dragCancelled = false;
      _touchNormalized = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final isDark = theme.brightness == Brightness.dark;
    final globalGlass =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final navPrefs = ref.watch(navigationPreferencesProvider);
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final allowMotion = SurfacePolicy.allowMotionWith(context, navPrefs.motion);
    final isToolbar = widget.size == GlassCapsuleSize.toolbar;

    final spec = GlassSpecResolver.resolve(
      role: widget.tone == GlassActionTone.accent
          ? GlassSurfaceRole.saveButton
          : GlassSurfaceRole.iconButton,
      isDark: isDark,
      prefs: navPrefs,
      globalGlassEnabled: globalGlass,
      disableAnimations: disableAnim,
      isPressed: _visuallyPressed,
    );

    final Color baseTint = switch (widget.tone) {
      GlassActionTone.accent => theme.colorScheme.primary,
      GlassActionTone.danger => semantic.danger,
      _ => semantic.cardSurface,
    };

    final Color effectiveBg = !_enabled
        ? semantic.fill2
        : (widget.tone == GlassActionTone.neutral
            ? Color.alphaBlend(
                baseTint.withValues(alpha: spec.tintAlpha),
                theme.scaffoldBackgroundColor,
              )
            : baseTint);

    final Color fg = !_enabled
        ? semantic.tertiaryText
        : (widget.tone == GlassActionTone.neutral
            ? readableForegroundFor(
                effectiveBg,
                darkColor: theme.colorScheme.onSurface,
              )
            : readableForegroundFor(baseTint));

    final double minH = isToolbar ? 40.0 : 48.0;
    final double minW = isToolbar ? 66.0 : 0.0;
    final iosNativeSupported = !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        (ref.watch(iosNativeGlassControlsSupportedProvider).value ?? false);
    if (iosNativeSupported &&
        globalGlass &&
        navPrefs.glassButtons &&
        !disableAnim &&
        (widget.icon == null || iconDataToSfSymbol(widget.icon) != null)) {
      final nativeBtn = IosNativeGlassButton(
        isCircle: false,
        tone: widget.tone.name,
        isDark: isDark,
        tintColor: baseTint,
        enabled: _enabled,
        loading: widget.loading,
        icon: widget.icon,
        label: widget.label,
        accessibilityLabel: widget.semanticLabel ?? widget.label,
        width: widget.expand ? double.infinity : null,
        height: minH,
        onPressed: _enabled ? _activate : null,
      );
      return Semantics(
        button: true,
        enabled: _enabled,
        label: widget.semanticLabel ?? widget.label,
        excludeSemantics: true,
        child: widget.expand
            ? SizedBox(width: double.infinity, height: minH, child: nativeBtn)
            : IntrinsicWidth(child: ConstrainedBox(constraints: BoxConstraints(minWidth: minW, minHeight: minH), child: nativeBtn)),
      );
    }
    final EdgeInsets pad = isToolbar
        ? const EdgeInsets.symmetric(horizontal: 16, vertical: 8)
        : const EdgeInsets.symmetric(horizontal: 18, vertical: 12);

    final labelRow = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: isToolbar ? 17 : 18, color: fg),
          const SizedBox(width: 6),
        ],
        Flexible(
          child: Text(
            widget.label,
            textAlign: TextAlign.center,
            maxLines: isToolbar ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isToolbar ? 15.0 : 14.5,
              fontWeight: FontWeight.w600,
              color: fg,
              height: 1.2,
            ),
          ),
        ),
      ],
    );

    final content = Stack(
      alignment: Alignment.center,
      children: [
        Opacity(
          opacity: widget.loading ? 0.0 : 1.0,
          child: labelRow,
        ),
        if (widget.loading)
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: fg,
            ),
          ),
      ],
    );

    final opaqueHeader = GlassOpaqueBackdropScope.isOpaqueOf(context);
    final Widget pill;
    if (spec.forceSolid || !_enabled || opaqueHeader) {
      final borderColor = !_enabled
          ? semantic.border
          : (widget.tone == GlassActionTone.neutral
              ? semantic.borderHover
              : Colors.white.withValues(alpha: isDark ? 0.24 : 0.36));
      final touch = _visuallyPressed ? _touchNormalized : null;
      pill = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: minW,
          minHeight: minH,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: !_enabled ? semantic.fill2 : null,
            gradient: !_enabled
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.alphaBlend(
                        Colors.white.withValues(alpha: isDark ? 0.12 : 0.22),
                        effectiveBg,
                      ),
                      effectiveBg,
                    ],
                  ),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor, width: 0.9),
            boxShadow: (!_enabled || widget.tone == GlassActionTone.neutral)
                ? null
                : [
                    BoxShadow(
                      color: baseTint.withValues(alpha: isDark ? 0.28 : 0.22),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: Stack(
              fit: StackFit.passthrough,
              alignment: Alignment.center,
              children: [
                if (touch != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: Alignment(
                              touch.dx.clamp(-1.0, 1.0),
                              touch.dy.clamp(-1.0, 1.0),
                            ),
                            radius: 0.95,
                            colors: [
                              Colors.white.withValues(alpha: isDark ? 0.22 : 0.38),
                              Colors.white.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: pad,
                  child: Center(
                    widthFactor: widget.expand ? null : 1.0,
                    heightFactor: 1.0,
                    child: content,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      pill = ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: minW,
          minHeight: minH,
        ),
        child: LiquidGlassSurface(
          borderRadius: null,
          interactive: true,
          showShadow: widget.tone != GlassActionTone.neutral,
          tintColor: baseTint,
          tintAlpha: widget.tone == GlassActionTone.neutral
              ? spec.tintAlpha
              : (isDark ? 0.80 : 0.88),
          refractionHeightDp: spec.refractionHeightDp,
          refractionAmountDp: spec.refractionAmountDp,
          blurRadiusDp: spec.blurRadiusDp,
          vibrancy: spec.vibrancy,
          highlightAlpha: spec.highlightAlpha,
          innerShadowAlpha: spec.innerShadowAlpha,
          readabilityScrimAlpha: spec.readabilityScrimAlpha,
          touchOffsetNormalized: _visuallyPressed ? _touchNormalized : null,
          padding: pad,
          child: Center(
            widthFactor: widget.expand ? null : 1.0,
            heightFactor: 1.0,
            child: content,
          ),
        ),
      );
    }

    final animDuration = allowMotion
        ? (_visuallyPressed
            ? SurfacePolicy.tapFeedbackDuration
            : SurfacePolicy.releaseFeedbackDuration)
        : Duration.zero;
    final animCurve = _visuallyPressed
        ? Curves.easeOutCubic
        : (navPrefs.motion == DockMotion.bouncy
            ? Curves.elasticOut
            : Curves.easeOutBack);

    final hitHeightPad = isToolbar ? 4.0 : 0.0;
    final interactive = Focus(
      focusNode: widget.focusNode,
      onKeyEvent: (_, event) {
        if (!_enabled) return KeyEventResult.ignored;
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space)) {
          _activate();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: Padding(
            key: _hitKey,
            padding: EdgeInsets.symmetric(vertical: hitHeightPad),
            child: AnimatedScale(
              scale: (_enabled && allowMotion && _visuallyPressed) ? 0.94 : 1.0,
              duration: animDuration,
              curve: animCurve,
              child: pill,
            ),
          ),
        ),
      ),
    );

    final semanticWrapped = Semantics(
      button: true,
      enabled: _enabled,
      label: widget.semanticLabel ?? widget.label,
      onTap: _enabled ? _activate : null,
      excludeSemantics: true,
      child: interactive,
    );

    return widget.expand
        ? SizedBox(width: double.infinity, child: semanticWrapped)
        : semanticWrapped;
  }
}
