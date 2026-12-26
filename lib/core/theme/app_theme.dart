import 'package:material_ui/material_ui.dart';

/// SubsTracker 5 套主题预设（与主仓 src/views/theme-resources.html 严格对齐）。
enum AppThemePreset {
  vercelBlack(
    id: 'vercel-black',
    label: 'Vercel 纯黑',
    accent: Color(0xFF145ED4),
    darkAccent: Color(0xFF77B3FF),
    lightSurface: Color(0xFFFFFFFF),
    lightBg: Color(0xFFF5F6F8),
    darkSurface: Color(0xFF16181D),
    darkBg: Color(0xFF000000),
  ),
  graphiteGray(
    id: 'graphite-gray',
    label: '石墨深灰',
    accent: Color(0xFF4B5563),
    darkAccent: Color(0xFF9CA3AF),
    lightSurface: Color(0xFFFFFFFF),
    lightBg: Color(0xFFF2F3F5),
    darkSurface: Color(0xFF191B20),
    darkBg: Color(0xFF08090B),
  ),
  classicBlueBlack(
    id: 'classic-blue-black',
    label: '经典蓝黑',
    accent: Color(0xFF145ED4),
    darkAccent: Color(0xFF77B3FF),
    lightSurface: Color(0xFFFFFFFF),
    lightBg: Color(0xFFF4F6FA),
    darkSurface: Color(0xFF121B2B),
    darkBg: Color(0xFF060B14),
  ),
  warmBlack(
    id: 'warm-black',
    label: '暖黑',
    accent: Color(0xFFB45309),
    darkAccent: Color(0xFFFBBF24),
    lightSurface: Color(0xFFFFFDF9),
    lightBg: Color(0xFFF4F0E8),
    darkSurface: Color(0xFF1C1613),
    darkBg: Color(0xFF0C0907),
  ),
  coolBlack(
    id: 'cool-black',
    label: '冷黑',
    accent: Color(0xFF0E7490),
    darkAccent: Color(0xFF38BDF8),
    lightSurface: Color(0xFFFFFFFF),
    lightBg: Color(0xFFF0F6F9),
    darkSurface: Color(0xFF101C24),
    darkBg: Color(0xFF060D12),
  );

  const AppThemePreset({
    required this.id,
    required this.label,
    required this.accent,
    required this.darkAccent,
    required this.lightSurface,
    required this.lightBg,
    required this.darkSurface,
    required this.darkBg,
  });

  final String id;
  final String label;
  final Color accent;
  final Color darkAccent;
  final Color lightSurface;
  final Color lightBg;
  final Color darkSurface;
  final Color darkBg;

  Color accentFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkAccent : accent;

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
        online: const Color(0xFF0F7B55),
        onlineSoft: const Color(0x1C0F7B55),
        amber: const Color(0xFFB45309),
        amberSoft: const Color(0x20D97706),
        danger: const Color(0xFFC62828),
        dangerSoft: const Color(0x18DC2626),
        cardSurface: preset.lightSurface,
        border: const Color(0x14181C24),
        borderHover: const Color(0x26181C24),
        secondaryText: const Color(0xFF525C6D),
        tertiaryText: const Color(0xFF606A7B),
        fill1: const Color(0x0A181C24),
        fill2: const Color(0x14181C24),
      );

  static AppSemanticColors dark(AppThemePreset preset) => AppSemanticColors(
        online: const Color(0xFF4ADE80),
        onlineSoft: const Color(0x244ADE80),
        amber: const Color(0xFFFBBF24),
        amberSoft: const Color(0x24FBBF24),
        danger: const Color(0xFFF87171),
        dangerSoft: const Color(0x24F87171),
        cardSurface: preset.darkSurface,
        border: const Color(0x1AFFFFFF),
        borderHover: const Color(0x2EFFFFFF),
        secondaryText: const Color(0xFFA9B0BF),
        tertiaryText: const Color(0xFF8C95A6),
        fill1: const Color(0x0FFFFFFF),
        fill2: const Color(0x1CFFFFFF),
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
    final accent = preset.accentFor(brightness);
    final onPrimary = isDark ? const Color(0xFF0A1220) : Colors.white;
    final onSurface =
        isDark ? const Color(0xFFF6F7FA) : const Color(0xFF181C24);
    final semantic =
        isDark ? AppSemanticColors.dark(preset) : AppSemanticColors.light(preset);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: accent,
      onPrimary: onPrimary,
      secondary: accent,
      onSecondary: onPrimary,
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
          letterSpacing: -0.35,
          color: onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: semantic.border, width: 0.7),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: semantic.fill1,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: semantic.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: semantic.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide(color: semantic.danger),
        ),
        labelStyle: TextStyle(color: semantic.secondaryText),
        hintStyle: TextStyle(color: semantic.tertiaryText),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onPrimary,
          minimumSize: const Size(48, 48),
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
          minimumSize: const Size(48, 48),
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
          minimumSize: const Size(48, 44),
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
          minimumSize: const Size(48, 48),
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
        backgroundColor: accent,
        foregroundColor: onPrimary,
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
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF23262E) : const Color(0xFF181C24),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
