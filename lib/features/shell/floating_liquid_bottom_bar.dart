import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/surface_policy.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/liquid_glass.dart';
import 'navigation_items.dart';

export 'navigation_items.dart';

/// 可拖拽弹性液滴悬浮导航栏（参照 `boxproxy/com.box.app` & `InstallerX-Revived` 实现）。
///
/// - 外层 64dp 液态玻璃胶囊（Vibrancy 1.5x + 3dp 清晰模糊 + 18dp 边缘折射 + 双峰高光）
/// - 内层 56dp 弹性液滴指示器：点击弹簧吸附，按压/拖拽时放大并激活 7 波段色散透镜与内阴影
class FloatingLiquidBottomBar extends ConsumerStatefulWidget {
  const FloatingLiquidBottomBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<FloatingDockItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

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
  int _lastHapticIndex = 0;

  static const _springPos = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 26.0,
  );
  static const _springRelease = SpringDescription(
    mass: 1.0,
    stiffness: 300.0,
    damping: 18.0,
  );

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.selectedIndex.toDouble(),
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
    _lastHapticIndex = widget.selectedIndex;
  }

  @override
  void didUpdateWidget(covariant FloatingLiquidBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && widget.selectedIndex != oldWidget.selectedIndex) {
      _animatePositionTo(widget.selectedIndex.toDouble());
      _lastHapticIndex = widget.selectedIndex;
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _pressCtrl.dispose();
    _dragOffsetCtrl.dispose();
    super.dispose();
  }

  void _animatePositionTo(double target) {
    if (!mounted || !SurfacePolicy.allowMotion(context)) {
      _posCtrl.value = target;
      return;
    }
    final sim = SpringSimulation(_springPos, _posCtrl.value, target, _posCtrl.velocity);
    _posCtrl.animateWith(sim);
  }

  void _handleTap(int index) {
    HapticFeedback.selectionClick();
    _lastHapticIndex = index;
    _animatePositionTo(index.toDouble());
    widget.onSelected(index);
  }

  void _onDragStart(DragStartDetails details) {
    _isDragging = true;
    _pressCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_tabWidth <= 0) return;
    final maxIdx = (widget.items.length - 1).toDouble();
    final nextPos = (_posCtrl.value + details.delta.dx / _tabWidth)
        .clamp(0.0, maxIdx);
    _posCtrl.value = nextPos;
    _dragOffsetCtrl.value += details.delta.dx;

    final nearest = nextPos.round().clamp(0, widget.items.length - 1);
    if (nearest != _lastHapticIndex) {
      _lastHapticIndex = nearest;
      HapticFeedback.selectionClick();
    }
  }

  void _onDragEnd(DragEndDetails details) {
    _isDragging = false;
    final maxIdx = widget.items.length - 1;
    final target = _posCtrl.value.round().clamp(0, maxIdx);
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
    if (target != widget.selectedIndex) {
      HapticFeedback.selectionClick();
      widget.onSelected(target);
    }
  }

  void _onDragCancel() {
    _isDragging = false;
    _animatePositionTo(widget.selectedIndex.toDouble());
    _pressCtrl.animateTo(0.0, curve: Curves.easeOutCubic);
    _dragOffsetCtrl.animateWith(
      SpringSimulation(_springRelease, _dragOffsetCtrl.value, 0.0, 0.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final isDark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    final glassEnabled =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final allowMotion = SurfacePolicy.allowMotion(context);
    final useGlass = SurfacePolicy.useGlassChrome(
      context,
      glassEnabled: glassEnabled,
    );
    final count = widget.items.length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalW = constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
        _totalWidth = totalW;
        _tabWidth = ((totalW - 8.0) / count).clamp(1.0, double.infinity);

        return AnimatedBuilder(
          animation: Listenable.merge([_posCtrl, _pressCtrl, _dragOffsetCtrl]),
          builder: (context, _) {
            final p = allowMotion ? _pressCtrl.value.clamp(0.0, 1.0) : 0.0;
            final pos = _posCtrl.value.clamp(0.0, (count - 1).toDouble());
            final rawFrac = allowMotion && _totalWidth > 0
                ? (_dragOffsetCtrl.value / _totalWidth).clamp(-1.0, 1.0)
                : 0.0;
            final rubberBand = allowMotion
                ? 4.0 * rawFrac.sign * Curves.easeOut.transform(rawFrac.abs())
                : 0.0;
            final panelScale = allowMotion
                ? lerpDouble(
                    1.0,
                    1.0 + 16.0 / (_totalWidth > 1 ? _totalWidth : 1),
                    p,
                  )!
                : 1.0;

            // 果冻速度拉伸/压扁（关闭动态效果时停用弹性形变）
            final velocityFactor = allowMotion ? (_posCtrl.velocity / 10.0) : 0.0;
            final baseDropletScale = allowMotion ? lerpDouble(1.0, 74.0 / 56.0, p)! : 1.0;
            final dropletScaleX = allowMotion
                ? baseDropletScale /
                    (1.0 - (velocityFactor * 0.75).clamp(-0.2, 0.2))
                : 1.0;
            final dropletScaleY = allowMotion
                ? baseDropletScale *
                    (1.0 - (velocityFactor * 0.25).clamp(-0.2, 0.2))
                : 1.0;

            final dropletLeft = 4.0 + pos * _tabWidth + rubberBand;
            final activeNearest = pos.round().clamp(0, count - 1);

            return Transform.translate(
              offset: Offset(rubberBand, 0),
              child: Transform.scale(
                scale: panelScale,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: _onDragStart,
                  onHorizontalDragUpdate: _onDragUpdate,
                  onHorizontalDragEnd: _onDragEnd,
                  onHorizontalDragCancel: _onDragCancel,
                  child: SizedBox(
                    height: 64,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // 1) 外层 64dp 液态玻璃胶囊基座
                        Positioned.fill(
                          child: LiquidGlassSurface(
                            borderRadius: null,
                            interactive: true,
                            refractionHeightDp: 18,
                            refractionAmountDp: 18,
                            blurRadiusDp: 3,
                            vibrancy: 1.5,
                            highlightAlpha: 0.6,
                            tintColor: semantic.cardSurface,
                            tintAlpha: isDark ? 0.24 : 0.42,
                            child: const SizedBox.expand(),
                          ),
                        ),

                        // 2) 可拖拽弹性液滴指示器（56dp）
                        Positioned(
                          left: dropletLeft,
                          top: 4,
                          width: _tabWidth,
                          height: 56,
                          child: IgnorePointer(
                            child: Transform.scale(
                              scaleX: dropletScaleX,
                              scaleY: dropletScaleY,
                              child: useGlass
                                  ? LiquidGlassSurface(
                                      borderRadius: null,
                                      clearStyle: true,
                                      interactive: true,
                                      showShadow: p > 0.05,
                                      refractionHeightDp: 10.0 * p,
                                      refractionAmountDp: 14.0 * p,
                                      depthEffect: true,
                                      chromaticAberration: 0.5 * p,
                                      blurRadiusDp: 0.0,
                                      vibrancy: 1.35,
                                      highlightAlpha: 0.8 * p,
                                      innerShadowAlpha: 0.15 * p,
                                      tintColor: isDark ? Colors.white : Colors.black,
                                      tintAlpha: lerpDouble(
                                        isDark ? 0.12 : 0.08,
                                        0.04,
                                        p,
                                      )!,
                                      child: const SizedBox.expand(),
                                    )
                                  : DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                    ),
                            ),
                          ),
                        ),

                        // 3) 图标与标签层（置于指示器上方，保证高对比度清晰可读）
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              children: [
                                for (var i = 0; i < count; i++)
                                  Expanded(
                                    child: _DockTabButton(
                                      item: widget.items[i],
                                      selected: i == activeNearest,
                                      accent: accent,
                                      inactiveColor: semantic.secondaryText,
                                      isDark: isDark,
                                      scale: lerpDouble(
                                        1.0,
                                        1.10,
                                        i == activeNearest ? p : 0.0,
                                      )!,
                                      onTap: () => _handleTap(i),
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
              ),
            );
          },
        );
      },
    );
  }
}

class _DockTabButton extends StatelessWidget {
  const _DockTabButton({
    required this.item,
    required this.selected,
    required this.accent,
    required this.inactiveColor,
    required this.isDark,
    required this.scale,
    required this.onTap,
  });

  final FloatingDockItem item;
  final bool selected;
  final Color accent;
  final Color inactiveColor;
  final bool isDark;
  final double scale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? accent : inactiveColor;
    final semanticLabel = item.showBadge && item.badgeSemanticHint != null
        ? '${item.label}，${item.badgeSemanticHint}'
        : item.label;
    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Center(
            child: Transform.scale(
              scale: scale,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(
                        selected ? item.selectedIcon : item.icon,
                        size: 22,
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
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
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
