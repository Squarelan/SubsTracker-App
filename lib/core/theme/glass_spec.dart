import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'navigation_preferences.dart';

enum GlassSurfaceRole {
  dockBase,
  dockIndicator,
  iconButton,
  saveButton,
  subtleRowButton,
  menuContainer,
  sheet,
}

@immutable
class GlassResolvedSpec {
  const GlassResolvedSpec({
    required this.blurRadiusDp,
    required this.tintAlpha,
    required this.refractionHeightDp,
    required this.refractionAmountDp,
    required this.highlightAlpha,
    required this.innerShadowAlpha,
    required this.chromaticAberration,
    required this.vibrancy,
    required this.readabilityScrimAlpha,
    required this.useBackdropFilter,
    required this.forceSolid,
  });

  final double blurRadiusDp;
  final double tintAlpha;
  final double refractionHeightDp;
  final double refractionAmountDp;
  final double highlightAlpha;
  final double innerShadowAlpha;
  final double chromaticAberration;
  final double vibrancy;
  final double readabilityScrimAlpha;
  final bool useBackdropFilter;
  final bool forceSolid;
}

class GlassSpecResolver {
  const GlassSpecResolver._();

  static GlassResolvedSpec resolve({
    required GlassSurfaceRole role,
    required bool isDark,
    required NavigationPreferences prefs,
    required bool globalGlassEnabled,
    required bool disableAnimations,
    bool isPressed = false,
    double dragProgress = 0.0,
  }) {
    final dp = dragProgress.clamp(0.0, 1.0);
    final isActionRole = role == GlassSurfaceRole.iconButton ||
        role == GlassSurfaceRole.saveButton;

    // Subtle row button NEVER creates a BackdropFilter or PlatformView.
    if (role == GlassSurfaceRole.subtleRowButton) {
      final solid = !globalGlassEnabled ||
          !prefs.glassButtons ||
          prefs.preset == GlassPreset.solid;
      return GlassResolvedSpec(
        blurRadiusDp: 0.0,
        tintAlpha: solid
            ? (isDark ? 0.90 : 0.96)
            : (isDark ? 0.24 : 0.36),
        refractionHeightDp: 0.0,
        refractionAmountDp: 0.0,
        highlightAlpha: solid ? 0.14 : (isPressed ? 0.44 : 0.24),
        innerShadowAlpha: 0.0,
        chromaticAberration: 0.0,
        vibrancy: 1.0,
        readabilityScrimAlpha: 0.0,
        useBackdropFilter: false,
        forceSolid: solid,
      );
    }

    final forceSolid = !globalGlassEnabled ||
        disableAnimations ||
        prefs.preset == GlassPreset.solid ||
        (isActionRole && !prefs.glassButtons);

    if (forceSolid) {
      return GlassResolvedSpec(
        blurRadiusDp: 0.0,
        tintAlpha: isDark ? 0.94 : 0.96,
        refractionHeightDp: 0.0,
        refractionAmountDp: 0.0,
        highlightAlpha: 0.18,
        innerShadowAlpha: 0.0,
        chromaticAberration: 0.0,
        vibrancy: 1.0,
        readabilityScrimAlpha: 0.0,
        useBackdropFilter: false,
        forceSolid: true,
      );
    }

    final m = prefs.material;
    final baseAlpha = isDark ? m.alphaDark : m.alphaLight;
    final presetBlurScale = switch (prefs.preset) {
      GlassPreset.clear => 0.65,
      GlassPreset.frosted => 1.45,
      _ => 1.0,
    };
    final presetAlphaDelta = switch (prefs.preset) {
      GlassPreset.clear => -0.10,
      GlassPreset.frosted => 0.18,
      _ => 0.0,
    };
    final presetRefractionScale = switch (prefs.preset) {
      GlassPreset.clear => 1.15,
      GlassPreset.frosted => 0.70,
      _ => 1.0,
    };

    double clampAlpha(double v) => v.clamp(0.10, 0.94);

    return switch (role) {
      GlassSurfaceRole.dockBase => GlassResolvedSpec(
          blurRadiusDp: (m.blur * presetBlurScale).clamp(0.0, 24.0),
          tintAlpha: clampAlpha(baseAlpha + presetAlphaDelta),
          refractionHeightDp: (18.0 * presetRefractionScale).clamp(0.0, 24.0),
          refractionAmountDp:
              (m.refraction * presetRefractionScale).clamp(0.0, 24.0),
          highlightAlpha: m.highlight.clamp(0.0, 1.2),
          innerShadowAlpha: 0.0,
          chromaticAberration: 0.0,
          vibrancy: 1.45,
          readabilityScrimAlpha: (m.readability * 0.16).clamp(0.0, 0.20),
          useBackdropFilter: true,
          forceSolid: false,
        ),
      GlassSurfaceRole.dockIndicator => GlassResolvedSpec(
          blurRadiusDp: (3.0 * dp).clamp(0.0, 6.0),
          tintAlpha: (isDark ? 0.20 : 0.15) * (1.0 - 0.55 * dp),
          refractionHeightDp:
              (10.0 * dp * m.indicatorStrength).clamp(0.0, 16.0),
          refractionAmountDp:
              (14.0 * dp * m.indicatorStrength).clamp(0.0, 20.0),
          highlightAlpha: (0.42 + 0.36 * dp) * (0.65 + 0.35 * m.highlight),
          innerShadowAlpha: 0.15 * dp,
          chromaticAberration: (m.dispersion * dp * 0.7).clamp(0.0, 0.9),
          vibrancy: 1.35,
          readabilityScrimAlpha: 0.0,
          useBackdropFilter: true,
          forceSolid: false,
        ),
      GlassSurfaceRole.iconButton => GlassResolvedSpec(
          blurRadiusDp: (6.0 * presetBlurScale).clamp(0.0, 18.0),
          tintAlpha: clampAlpha(
            (isDark ? 0.34 : 0.50) + presetAlphaDelta * 0.7,
          ),
          refractionHeightDp: 8.0 * presetRefractionScale,
          refractionAmountDp: (6.0 * presetRefractionScale).clamp(0.0, 12.0),
          highlightAlpha: ((isPressed ? 0.72 : 0.52) *
                  (0.75 + 0.25 * m.highlight))
              .clamp(0.0, 1.15),
          innerShadowAlpha: isPressed ? 0.10 : 0.0,
          chromaticAberration: 0.0,
          vibrancy: 1.30,
          readabilityScrimAlpha: (m.readability * 0.12).clamp(0.0, 0.18),
          useBackdropFilter: true,
          forceSolid: false,
        ),
      GlassSurfaceRole.saveButton => GlassResolvedSpec(
          blurRadiusDp: (6.0 * presetBlurScale).clamp(0.0, 16.0),
          tintAlpha: clampAlpha((isDark ? 0.78 : 0.84) + presetAlphaDelta * 0.3),
          refractionHeightDp: 9.0 * presetRefractionScale,
          refractionAmountDp: (7.0 * presetRefractionScale).clamp(0.0, 12.0),
          highlightAlpha: (isPressed ? 0.62 : 0.44),
          innerShadowAlpha: isPressed ? 0.10 : 0.0,
          chromaticAberration: 0.0,
          vibrancy: 1.25,
          readabilityScrimAlpha: (m.readability * 0.08).clamp(0.0, 0.12),
          useBackdropFilter: true,
          forceSolid: false,
        ),
      GlassSurfaceRole.menuContainer => GlassResolvedSpec(
          blurRadiusDp: (16.0 * presetBlurScale).clamp(4.0, 24.0),
          tintAlpha: clampAlpha(isDark ? 0.82 : 0.85),
          refractionHeightDp: 10.0 * presetRefractionScale,
          refractionAmountDp: 5.0 * presetRefractionScale,
          highlightAlpha: 0.28,
          innerShadowAlpha: 0.0,
          chromaticAberration: 0.0,
          vibrancy: 1.20,
          readabilityScrimAlpha: (m.readability * 0.18).clamp(0.0, 0.24),
          useBackdropFilter: true,
          forceSolid: false,
        ),
      GlassSurfaceRole.sheet => GlassResolvedSpec(
          blurRadiusDp: (12.0 * presetBlurScale).clamp(4.0, 22.0),
          tintAlpha: clampAlpha(isDark ? 0.78 : 0.84),
          refractionHeightDp: 14.0 * presetRefractionScale,
          refractionAmountDp: 10.0 * presetRefractionScale,
          highlightAlpha: 0.48,
          innerShadowAlpha: 0.0,
          chromaticAberration: 0.0,
          vibrancy: 1.25,
          readabilityScrimAlpha: (m.readability * 0.12).clamp(0.0, 0.18),
          useBackdropFilter: true,
          forceSolid: false,
        ),
      GlassSurfaceRole.subtleRowButton => throw StateError('Handled above'),
    };
  }
}

/// Computes relative luminance contrast ratio (WCAG 2.1).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Picks a crisp light or dark foreground targeting ≥ 4.5:1 contrast over [background].
Color readableForegroundFor(
  Color background, {
  Color lightColor = Colors.white,
  Color darkColor = const Color(0xFF111318),
}) {
  final lightRatio = contrastRatio(lightColor, background);
  final darkRatio = contrastRatio(darkColor, background);
  return lightRatio >= darkRatio ? lightColor : darkColor;
}
