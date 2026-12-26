import 'package:material_ui/material_ui.dart';

/// SubsTracker 5 套主题预设（与主仓 src/views/theme-resources.html 严格对齐）。
enum AppThemePreset {
  vercelBlack(
    id: 'vercel-black',
    label: 'Vercel 纯黑',
    accent: Color(0xFF3B82F6),
    lightSurface: Color(0xFFFFFFFF),
    lightBg: Color(0xFFF8F8F9),
    darkSurface: Color(0xFF0A0A0A),
    darkBg: Color(0xFF000000),
  ),
  graphiteGray(
    id: 'graphite-gray',
    label: '石墨深灰',
    accent: Color(0xFF8B949E),
    lightSurface: Color(0xFFF4F4F5),
    lightBg: Color(0xFFEBEBEE),
    darkSurface: Color(0xFF171717),
    darkBg: Color(0xFF0D0D0D),
  ),
  classicBlueBlack(
    id: 'classic-blue-black',
    label: '经典蓝黑',
    accent: Color(0xFF3B82F6),
    lightSurface: Color(0xFFF8FAFC),
    lightBg: Color(0xFFF1F5F9),
    darkSurface: Color(0xFF0F172A),
    darkBg: Color(0xFF020617),
  ),
  warmBlack(
    id: 'warm-black',
    label: '暖黑',
    accent: Color(0xFFF59E0B),
    lightSurface: Color(0xFFFAF7F2),
    lightBg: Color(0xFFF3EEE6),
    darkSurface: Color(0xFF1A1210),
    darkBg: Color(0xFF0E0908),
  ),
  coolBlack(
    id: 'cool-black',
    label: '冷黑',
    accent: Color(0xFF06B6D4),
    lightSurface: Color(0xFFF3F8FB),
    lightBg: Color(0xFFE8F1F6),
    darkSurface: Color(0xFF0B1820),
    darkBg: Color(0xFF050C12),
  );

  const AppThemePreset({
    required this.id,
    required this.label,
    required this.accent,
    required this.lightSurface,
    required this.lightBg,
    required this.darkSurface,
    required this.darkBg,
  });

  final String id;
  final String label;
  final Color accent;
  final Color lightSurface;
  final Color lightBg;
  final Color darkSurface;
  final Color darkBg;

  static AppThemePreset fromId(String? id) {
    return AppThemePreset.values.firstWhere(
      (p) => p.id == id,
      orElse: () => AppThemePreset.vercelBlack,
    );
  }
}

@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.online,
    required this.onlineSoft,
    required this.amber,
    required this.amberSoft,
    required this.danger,
    required this.dangerSoft,
    required this.cardSurface,
    required this.border,
    required this.borderHover,
    required this.secondaryText,
    required this.tertiaryText,
    required this.fill1,
    required this.fill2,
  });

  final Color online;
  final Color onlineSoft;
  final Color amber;
  final Color amberSoft;
  final Color danger;
  final Color dangerSoft;
  final Color cardSurface;
  final Color border;
  final Color borderHover;
  final Color secondaryText;
  final Color tertiaryText;
  final Color fill1;
  final Color fill2;

  static AppSemanticColors light(AppThemePreset preset) => AppSemanticColors(
        online: const Color(0xFF10B981),
        onlineSoft: const Color(0x1F10B981),
        amber: const Color(0xFFD97706),
        amberSoft: const Color(0x24F59E0B),
        danger: const Color(0xFFEF4444),
        dangerSoft: const Color(0x1FEF4444),
        cardSurface: preset.lightSurface,
        border: const Color(0x1A0F172A),
        borderHover: const Color(0x2E0F172A),
        secondaryText: const Color(0xFF475569),
        tertiaryText: const Color(0xFF64748B),
        fill1: const Color(0x0A0F172A),
        fill2: const Color(0x140F172A),
      );

  static AppSemanticColors dark(AppThemePreset preset) => AppSemanticColors(
        online: const Color(0xFF34D399),
        onlineSoft: const Color(0x2634D399),
        amber: const Color(0xFFFBBF24),
        amberSoft: const Color(0x26FBBF24),
        danger: const Color(0xFFF87171),
        dangerSoft: const Color(0x26F87171),
        cardSurface: preset.darkSurface,
        border: const Color(0x1CFFFFFF),
        borderHover: const Color(0x33FFFFFF),
        secondaryText: const Color(0xFFB4B4BA),
        tertiaryText: const Color(0xFF8E8E95),
        fill1: const Color(0x0DFFFFFF),
        fill2: const Color(0x1AFFFFFF),
      );

  @override
  AppSemanticColors copyWith({
    Color? online,
    Color? onlineSoft,
    Color? amber,
    Color? amberSoft,
    Color? danger,
    Color? dangerSoft,
    Color? cardSurface,
    Color? border,
    Color? borderHover,
    Color? secondaryText,
    Color? tertiaryText,
    Color? fill1,
    Color? fill2,
  }) {
    return AppSemanticColors(
      online: online ?? this.online,
      onlineSoft: onlineSoft ?? this.onlineSoft,
      amber: amber ?? this.amber,
      amberSoft: amberSoft ?? this.amberSoft,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      cardSurface: cardSurface ?? this.cardSurface,
      border: border ?? this.border,
      borderHover: borderHover ?? this.borderHover,
      secondaryText: secondaryText ?? this.secondaryText,
      tertiaryText: tertiaryText ?? this.tertiaryText,
      fill1: fill1 ?? this.fill1,
      fill2: fill2 ?? this.fill2,
    );
  }

  @override
  AppSemanticColors lerp(covariant AppSemanticColors? other, double t) {
    if (other == null) return this;
    return AppSemanticColors(
      online: Color.lerp(online, other.online, t)!,
      onlineSoft: Color.lerp(onlineSoft, other.onlineSoft, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      amberSoft: Color.lerp(amberSoft, other.amberSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderHover: Color.lerp(borderHover, other.borderHover, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      tertiaryText: Color.lerp(tertiaryText, other.tertiaryText, t)!,
      fill1: Color.lerp(fill1, other.fill1, t)!,
      fill2: Color.lerp(fill2, other.fill2, t)!,
    );
  }
}

extension AppSemanticColorsX on BuildContext {
  AppSemanticColors get semantic =>
      Theme.of(this).extension<AppSemanticColors>()!;
}

class AppTheme {
  const AppTheme._();

  static ThemeData build({
    required AppThemePreset preset,
    required Brightness brightness,
  }) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark ? preset.darkBg : preset.lightBg;
    final surface = isDark ? preset.darkSurface : preset.lightSurface;
    final onSurface =
        isDark ? const Color(0xFFEDEDED) : const Color(0xFF1E293B);
    final semantic =
        isDark ? AppSemanticColors.dark(preset) : AppSemanticColors.light(preset);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: preset.accent,
      onPrimary: Colors.white,
      secondary: preset.accent,
      onSecondary: Colors.white,
      error: semantic.danger,
      onError: Colors.white,
      surface: surface,
      onSurface: onSurface,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      dividerColor: semantic.border,
      extensions: <ThemeExtension<dynamic>>[semantic],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        foregroundColor: onSurface,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface.withValues(alpha: isDark ? 0.80 : 0.90),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: semantic.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: semantic.fill1,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: semantic.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: semantic.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: preset.accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: semantic.danger),
        ),
        labelStyle: TextStyle(color: semantic.secondaryText),
        hintStyle: TextStyle(color: semantic.tertiaryText),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: preset.accent,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          side: BorderSide(color: semantic.borderHover),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: const StadiumBorder(),
          elevation: 0,
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: semantic.borderHover),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        shape: const StadiumBorder(),
        backgroundColor: preset.accent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: semantic.border),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF1F1F23) : const Color(0xFF1E293B),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
