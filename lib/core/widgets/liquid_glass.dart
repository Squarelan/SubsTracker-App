import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';

const String kNativeLiquidGlassViewType =
    'dev.sqdevs.substracker/native_liquid_glass';

/// 预加载 Android 专用 Impeller 液态玻璃折射着色器。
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
/// - Android: 专用 Impeller GLSL 凸透镜折射 + 边缘色散 + 定向高光着色器（自动回退模糊）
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

  @override
  ConsumerState<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends ConsumerState<LiquidGlassSurface> {
  MethodChannel? _iosChannel;
  String? _lastParamsSignature;

  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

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

    final isCapsule = widget.borderRadius == null;
    final effectiveRadius =
        isCapsule ? BorderRadius.circular(999) : BorderRadius.circular(widget.borderRadius!);

    final defaultTint = widget.tintColor ?? semantic.cardSurface;
    final defaultAlpha = widget.tintAlpha ??
        (widget.tintColor != null
            ? (isDark ? 0.24 : 0.18)
            : (isDark ? 0.42 : 0.56));

    final shadow = widget.showShadow
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.10),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ]
        : null;

    final paddedChild = widget.padding != null
        ? Padding(padding: widget.padding!, child: widget.child)
        : widget.child;

    // 关闭液态玻璃或强制实底时回退简洁胶囊/圆角卡片。
    if (!glassEnabled || widget.forceSolid) {
      final solid = Container(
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
      return solid;
    }

    // iOS：原生 UIGlassEffect / UIVisualEffectView PlatformView
    if (_isIOS) {
      final iosParams = _buildIosParams(
        isDark: isDark,
        tint: defaultTint,
        tintAlpha: widget.tintColor != null ? defaultAlpha : (isDark ? 0.14 : 0.10),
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

    // 边缘镜面高光描边（Android 与回退共用）
    final rimBorderColorTop = isDark
        ? Colors.white.withValues(alpha: 0.28)
        : Colors.white.withValues(alpha: 0.78);
    final rimBorderColorBottom = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.08);

    // Android：专用 Impeller GLSL 折射 + 色散着色器（不可用时自动回退 blur）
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
              final w = constraints.hasBoundedWidth && constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 320.0;
              final h = constraints.hasBoundedHeight && constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : 68.0;
              final minSide = math.max(1.0, math.min(w, h));
              final normRadius = isCapsule
                  ? 0.5
                  : (widget.borderRadius! / minSide).clamp(0.0, 0.5);

              final shader = LiquidGlassShaderCache.program!.fragmentShader();
              shader.setFloat(0, w * dpr);
              shader.setFloat(1, h * dpr);
              shader.setFloat(2, normRadius);
              shader.setFloat(3, isDark ? 1.0 : 0.0);
              shader.setFloat(4, defaultTint.r);
              shader.setFloat(5, defaultTint.g);
              shader.setFloat(6, defaultTint.b);
              shader.setFloat(7, defaultAlpha);
              shader.setFloat(8, widget.interactive ? 0.032 : 0.022);

              return ClipRRect(
                borderRadius: effectiveRadius,
                child: BackdropFilter(
                  filter: ui.ImageFilter.shader(
                    shader,
                    filterQuality: FilterQuality.medium,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: effectiveRadius,
                      border: Border(
                        top: BorderSide(color: rimBorderColorTop, width: 0.9),
                        left: BorderSide(color: rimBorderColorTop, width: 0.6),
                        right: BorderSide(color: rimBorderColorBottom, width: 0.6),
                        bottom: BorderSide(color: rimBorderColorBottom, width: 0.8),
                      ),
                    ),
                    child: paddedChild,
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    // Fallback：高斯模糊磨砂玻璃（Skia / 桌面 / Widget 测试）
    return Container(
      margin: widget.margin,
      decoration: BoxDecoration(
        borderRadius: effectiveRadius,
        boxShadow: shadow,
      ),
      child: ClipRRect(
        borderRadius: effectiveRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: effectiveRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  defaultTint.withValues(alpha: (defaultAlpha + 0.14).clamp(0.0, 0.9)),
                  defaultTint.withValues(alpha: defaultAlpha),
                ],
              ),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.18)
                    : Colors.white.withValues(alpha: 0.65),
                width: 0.9,
              ),
            ),
            child: paddedChild,
          ),
        ),
      ),
    );
  }
}

/// 统一液态玻璃底部抽屉容器（含顶部拖拽指示条）。
class LiquidGlassSheet extends StatelessWidget {
  const LiquidGlassSheet({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semantic;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: LiquidGlassSurface(
        borderRadius: 28,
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
            child,
          ],
        ),
      ),
    );
  }
}
