import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/glass_spec.dart';
import '../theme/navigation_preferences.dart';
import '../theme/surface_policy.dart';
import '../theme/theme_controller.dart';

const String kNativeLiquidGlassViewType =
    'dev.sqdevs.substracker/native_liquid_glass';

/// 预加载 Android 专用 Impeller 液态玻璃折射着色器（移植自 Kyant0 / MIUIX Lens）。
class LiquidGlassShaderCache {
  LiquidGlassShaderCache._();

  static ui.FragmentProgram? _program;
  static bool _loading = false;

  static ui.FragmentProgram? get program => _program;

  static Future<void> preload() async {
    if (_program != null || _loading) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _loading = true;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    } catch (e) {
      debugPrint('LiquidGlassShaderCache preload skipped: $e');
    } finally {
      _loading = false;
    }
  }
}

/// 跨平台液态玻璃容器：
/// - iOS: 原生 `UIGlassEffect`（iOS 26+，带 `UICornerConfiguration` 与交互态）/ `UIBlurEffect`（iOS 15–18）
/// - Android: 参照 `boxproxy/com.box.app` & `InstallerX-Revived` 移植的 Impeller GLSL 光学着色器
///   （圆角 SDF 透镜折射 + 7 波段色散 + Vibrancy 1.5x + 双峰 BloomStroke 高光 + 内阴影）
/// - 其他 / 测试环境: 轻量高斯模糊磨砂层
class LiquidGlassSurface extends ConsumerStatefulWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius,
    this.padding,
    this.margin,
    this.tintColor,
    this.tintAlpha,
    this.interactive = false,
    this.clearStyle = false,
    this.showShadow = true,
    this.forceSolid = false,
    this.refractionHeightDp = 18.0,
    this.refractionAmountDp = 18.0,
    this.depthEffect = false,
    this.chromaticAberration = 0.0,
    this.blurRadiusDp = 3.0,
    this.vibrancy = 1.5,
    this.highlightAlpha = 0.6,
    this.innerShadowAlpha = 0.0,
    this.touchOffsetNormalized,
    this.readabilityScrimAlpha = 0.0,
  });

  final Widget child;

  /// `null` 表示完整椭圆胶囊（capsule / pill）。
  final double? borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tintColor;
  final double? tintAlpha;
  final bool interactive;
  final bool clearStyle;
  final bool showShadow;
  final bool forceSolid;

  /// Android Impeller 光学参数（对齐 boxproxy/com.box.app FloatingBottomBar.kt）
  final double refractionHeightDp;
  final double refractionAmountDp;
  final bool depthEffect;
  final double chromaticAberration;
  final double blurRadiusDp;
  final double vibrancy;
  final double highlightAlpha;
  final double innerShadowAlpha;

  /// Optional normalized touch point `(-1..1, -1..1)` driving pointer-following sheen under content.
  final Offset? touchOffsetNormalized;

  /// Optional readability protection scrim drawn between backdrop and foreground content.
  final double readabilityScrimAlpha;

  @override
  ConsumerState<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

/// Marks a solid opaque backdrop subtree (e.g. pinned header bar) so nested glass buttons
/// keep specular gradients, hairline borders, and touch sheen without spawning redundant
/// GPU [BackdropFilter] framebuffer copies during list scrolling.
class GlassOpaqueBackdropScope extends InheritedWidget {
  const GlassOpaqueBackdropScope({
    super.key,
    required this.opaqueBackdrop,
    required super.child,
  });

  final bool opaqueBackdrop;

  static bool isOpaqueOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<GlassOpaqueBackdropScope>()
            ?.opaqueBackdrop ??
        false;
  }

  @override
  bool updateShouldNotify(covariant GlassOpaqueBackdropScope oldWidget) =>
      opaqueBackdrop != oldWidget.opaqueBackdrop;
}

class _LiquidGlassSurfaceState extends ConsumerState<LiquidGlassSurface> {
  MethodChannel? _iosChannel;
  String? _lastParamsSignature;
  ui.FragmentShader? _cachedShader;

  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  ui.FragmentShader? _ensureShader() {
    final program = LiquidGlassShaderCache.program;
    if (program == null) return null;
    return _cachedShader ??= program.fragmentShader();
  }

  @override
  void dispose() {
    _cachedShader?.dispose();
    _cachedShader = null;
    super.dispose();
  }

  Map<String, dynamic> _buildIosParams({
    required bool isDark,
    required Color tint,
    required double tintAlpha,
  }) {
    final rgb = tint.toARGB32() & 0x00FFFFFF;
    return <String, dynamic>{
      'isCapsule': widget.borderRadius == null,
      'cornerRadius': widget.borderRadius ?? 0.0,
      'isDark': isDark,
      'tintHex': rgb,
      'tintAlpha': tintAlpha,
      'interactive': widget.interactive,
      'style': widget.clearStyle ? 'clear' : 'regular',
    };
  }

  String _paramsSig(Map<String, dynamic> p) =>
      '${p['isCapsule']}|${p['cornerRadius']}|${p['isDark']}|${p['tintHex']}|${p['tintAlpha']}|${p['interactive']}|${p['style']}';

  void _syncIosParams(Map<String, dynamic> params) {
    final sig = _paramsSig(params);
    if (sig == _lastParamsSignature) return;
    _lastParamsSignature = sig;
    final channel = _iosChannel;
    if (channel != null) {
      unawaited(
        channel.invokeMethod<void>('update', params).catchError((Object _) {}),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semantic;
    final isDark = theme.brightness == Brightness.dark;
    final glassEnabled =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final useGlass = SurfacePolicy.useGlassChrome(
      context,
      glassEnabled: glassEnabled,
    );

    final isCapsule = widget.borderRadius == null;
    final effectiveRadius = isCapsule
        ? BorderRadius.circular(999)
        : BorderRadius.circular(widget.borderRadius!);

    final defaultTint = widget.tintColor ?? semantic.cardSurface;
    final defaultAlpha = widget.tintAlpha ??
        (widget.tintColor != null
            ? (isDark ? 0.24 : 0.18)
            : (isDark ? 0.24 : 0.42));

    final shadow = widget.showShadow
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.10),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ]
        : null;

    final paddedChild = Material(
      type: MaterialType.transparency,
      child: widget.padding != null
          ? Padding(padding: widget.padding!, child: widget.child)
          : widget.child,
    );

    // Content (icons, labels, badges) ALWAYS paints above backdrop/sheen/scrim.
    Widget wrapOverlays(Widget content) {
      final hasScrim = widget.readabilityScrimAlpha > 0.005;
      final hasTouchSheen = widget.touchOffsetNormalized != null;
      if (!hasScrim && !hasTouchSheen) return content;
      final scrimColor =
          isDark ? Colors.black : Colors.white;
      final touch = widget.touchOffsetNormalized;
      return Stack(
        fit: StackFit.passthrough,
        children: [
          if (hasScrim)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  color: scrimColor.withValues(
                    alpha: widget.readabilityScrimAlpha.clamp(0.0, 0.35),
                  ),
                ),
              ),
            ),
          if (hasTouchSheen && touch != null)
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
                        Colors.white.withValues(alpha: isDark ? 0.24 : 0.42),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          content,
        ],
      );
    }

    // 关闭液态玻璃、开启减少动态效果或强制实底时回退简洁胶囊/圆角卡片。
    if (!useGlass || widget.forceSolid) {
      return Container(
        margin: widget.margin,
        decoration: BoxDecoration(
          color: widget.tintColor ?? semantic.cardSurface,
          borderRadius: effectiveRadius,
          border: Border.all(color: semantic.border, width: 0.9),
          boxShadow: shadow,
        ),
        child: ClipRRect(
          borderRadius: effectiveRadius,
          child: paddedChild,
        ),
      );
    }

    // iOS：原生 UIGlassEffect / UIVisualEffectView PlatformView
    if (_isIOS) {
      final iosParams = _buildIosParams(
        isDark: isDark,
        tint: defaultTint,
        tintAlpha: widget.tintColor != null
            ? defaultAlpha
            : (isDark ? 0.14 : 0.10),
      );
      _syncIosParams(iosParams);

      return Container(
        margin: widget.margin,
        decoration: BoxDecoration(
          borderRadius: effectiveRadius,
          boxShadow: shadow,
        ),
        child: ClipRRect(
          borderRadius: effectiveRadius,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: UiKitView(
                    viewType: kNativeLiquidGlassViewType,
                    creationParams: iosParams,
                    creationParamsCodec: const StandardMessageCodec(),
                    onPlatformViewCreated: (id) {
                      _iosChannel = MethodChannel(
                        '${kNativeLiquidGlassViewType}_$id',
                      );
                      _lastParamsSignature = _paramsSig(iosParams);
                    },
                  ),
                ),
              ),
              paddedChild,
            ],
          ),
        ),
      );
    }

    // Android：专用 Impeller GLSL 光学透镜着色器（16 float uniforms）
    if (_isAndroid &&
        ui.ImageFilter.isShaderFilterSupported &&
        LiquidGlassShaderCache.program != null) {
      return Container(
        margin: widget.margin,
        decoration: BoxDecoration(
          borderRadius: effectiveRadius,
          boxShadow: shadow,
        ),
        child: RepaintBoundary(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final dpr = MediaQuery.devicePixelRatioOf(context);
              final w =
                  constraints.hasBoundedWidth && constraints.maxWidth.isFinite
                      ? constraints.maxWidth
                      : 320.0;
              final h =
                  constraints.hasBoundedHeight && constraints.maxHeight.isFinite
                      ? constraints.maxHeight
                      : 64.0;
              final wPx = math.max(1.0, w * dpr);
              final hPx = math.max(1.0, h * dpr);
              final minHalfPx = math.min(wPx, hPx) * 0.5;
              final radiusPx = isCapsule
                  ? minHalfPx
                  : (widget.borderRadius! * dpr).clamp(0.0, minHalfPx);

              final shader = _ensureShader();
              if (shader == null) {
                return paddedChild;
              }
              shader.setFloat(0, wPx);
              shader.setFloat(1, hPx);
              shader.setFloat(2, radiusPx);
              shader.setFloat(3, math.max(0.0, widget.refractionHeightDp * dpr));
              shader.setFloat(4, math.max(0.0, widget.refractionAmountDp * dpr));
              shader.setFloat(5, widget.depthEffect ? 1.0 : 0.0);
              shader.setFloat(6, widget.chromaticAberration.clamp(0.0, 2.0));
              shader.setFloat(7, math.max(0.0, widget.blurRadiusDp * dpr));
              shader.setFloat(8, widget.vibrancy.clamp(0.5, 2.5));
              shader.setFloat(9, defaultTint.r);
              shader.setFloat(10, defaultTint.g);
              shader.setFloat(11, defaultTint.b);
              shader.setFloat(12, defaultAlpha.clamp(0.0, 0.85));
              shader.setFloat(13, isDark ? 1.0 : 0.0);
              shader.setFloat(14, widget.highlightAlpha.clamp(0.0, 1.5));
              shader.setFloat(15, widget.innerShadowAlpha.clamp(0.0, 0.8));

              return ClipRRect(
                borderRadius: effectiveRadius,
                child: BackdropFilter(
                  filter: ui.ImageFilter.shader(
                    shader,
                    filterQuality: FilterQuality.low,
                  ),
                  child: wrapOverlays(paddedChild),
                ),
              );
            },
          ),
        ),
      );
    }

    // Fallback：高斯模糊磨砂玻璃（Skia / 桌面 / Widget 测试）
    final fallbackSigma = (widget.blurRadiusDp * 1.8).clamp(3.0, 14.0);
    return Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        borderRadius: effectiveRadius,
        boxShadow: shadow,
      ),
      child: ClipRRect(
        borderRadius: effectiveRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: fallbackSigma,
            sigmaY: fallbackSigma,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: effectiveRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  defaultTint.withValues(
                    alpha: (defaultAlpha + 0.14).clamp(0.0, 0.88),
                  ),
                  defaultTint.withValues(alpha: defaultAlpha),
                ],
              ),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(
                        alpha: (0.18 * widget.highlightAlpha).clamp(0.08, 0.35),
                      )
                    : Colors.white.withValues(
                        alpha: (0.72 * widget.highlightAlpha).clamp(0.20, 0.88),
                      ),
                width: 0.9,
              ),
            ),
            child: wrapOverlays(paddedChild),
          ),
        ),
      ),
    );
  }
}

/// 统一液态玻璃底部抽屉容器（含顶部拖拽指示条）。
class LiquidGlassSheet extends ConsumerWidget {
  const LiquidGlassSheet({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 20),
    this.maxWidth = 540,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final semantic = context.semantic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final glassEnabled =
        ref.watch(themeControllerProvider.select((s) => s.glassEnabled));
    final navPrefs = ref.watch(navigationPreferencesProvider);
    final spec = GlassSpecResolver.resolve(
      role: GlassSurfaceRole.sheet,
      isDark: isDark,
      prefs: navPrefs,
      globalGlassEnabled: glassEnabled,
      disableAnimations: MediaQuery.disableAnimationsOf(context),
    );
    final media = MediaQuery.of(context);
    final maxH = (media.size.height - media.viewInsets.bottom - media.padding.top - 24)
        .clamp(160.0, double.infinity);

    return Center(
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: maxH,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: LiquidGlassSurface(
            borderRadius: SurfacePolicy.sheetTopRadius,
            forceSolid: spec.forceSolid,
            tintAlpha: spec.tintAlpha,
            refractionHeightDp: spec.refractionHeightDp,
            refractionAmountDp: spec.refractionAmountDp,
            blurRadiusDp: spec.blurRadiusDp,
            vibrancy: spec.vibrancy,
            highlightAlpha: spec.highlightAlpha,
            readabilityScrimAlpha: spec.readabilityScrimAlpha,
            padding: padding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: semantic.borderHover,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                Flexible(
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
