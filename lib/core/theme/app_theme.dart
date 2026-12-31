import 'package:flutter/material.dart';

/// 星匣相册双色液态玻璃主题扩展：
/// - 方案 A：晴空浅玻璃（Light）
/// - 方案 B：深空暗玻璃（Dark）
@immutable
class StarfolioGlassTheme extends ThemeExtension<StarfolioGlassTheme> {
  const StarfolioGlassTheme({
    required this.isDark,
    required this.backgroundBase,
    required this.ambientColors,
    required this.glassTint,
    required this.glassHighlightBorder,
    required this.glassShadowColor,
    required this.cardTint,
    required this.cardBorder,
    required this.frostedCaptionBg,
    required this.frostedCaptionInk,
    required this.frostedCaptionMuted,
    required this.navActiveBg,
    required this.accent,
    required this.accentSoft,
    required this.subtleFill,
  });

  final bool isDark;
  final Color backgroundBase;
  final List<Color> ambientColors;
  final Color glassTint;
  final Color glassHighlightBorder;
  final Color glassShadowColor;
  final Color cardTint;
  final Color cardBorder;
  final Color frostedCaptionBg;
  final Color frostedCaptionInk;
  final Color frostedCaptionMuted;
  final Color navActiveBg;
  final Color accent;
  final Color accentSoft;
  final Color subtleFill;

  static StarfolioGlassTheme of(BuildContext context) {
    return Theme.of(context).extension<StarfolioGlassTheme>() ??
        (Theme.of(context).brightness == Brightness.dark
            ? StarfolioGlassTheme.dark
            : StarfolioGlassTheme.light);
  }

  static const StarfolioGlassTheme light = StarfolioGlassTheme(
    isDark: false,
    backgroundBase: Color(0xFFF2F5FA),
    ambientColors: [
      Color(0x8FB8D4FF),
      Color(0x70D6C8FF),
      Color(0x75BAE8F0),
      Color(0x6BE2D8FF),
    ],
    glassTint: Color(0xA6FFFFFF),
    glassHighlightBorder: Color(0xE0FFFFFF),
    glassShadowColor: Color(0x1F202E56),
    cardTint: Color(0xC2FFFFFF),
    cardBorder: Color(0xEBFFFFFF),
    frostedCaptionBg: Color(0xC2F8FAFF),
    frostedCaptionInk: Color(0xFF151826),
    frostedCaptionMuted: Color(0xFF4B5469),
    navActiveBg: Color(0x213B5BFF),
    accent: Color(0xFF3B5BFF),
    accentSoft: Color(0x1F3B5BFF),
    subtleFill: Color(0x0D151826),
  );

  static const StarfolioGlassTheme dark = StarfolioGlassTheme(
    isDark: true,
    backgroundBase: Color(0xFF0B0E17),
    ambientColors: [
      Color(0x574562C6),
      Color(0x476C4CB2),
      Color(0x42226C8A),
      Color(0x3D4C449E),
    ],
    glassTint: Color(0x24FFFFFF),
    glassHighlightBorder: Color(0x42FFFFFF),
    glassShadowColor: Color(0x70000000),
    cardTint: Color(0x14FFFFFF),
    cardBorder: Color(0x24FFFFFF),
    frostedCaptionBg: Color(0xA60F1422),
    frostedCaptionInk: Color(0xFFF3F5FC),
    frostedCaptionMuted: Color(0xFFC2CBE0),
    navActiveBg: Color(0x387C90FF),
    accent: Color(0xFF7C90FF),
    accentSoft: Color(0x337C90FF),
    subtleFill: Color(0x14FFFFFF),
  );

  @override
  StarfolioGlassTheme copyWith({
    bool? isDark,
    Color? backgroundBase,
    List<Color>? ambientColors,
    Color? glassTint,
    Color? glassHighlightBorder,
    Color? glassShadowColor,
    Color? cardTint,
    Color? cardBorder,
    Color? frostedCaptionBg,
    Color? frostedCaptionInk,
    Color? frostedCaptionMuted,
    Color? navActiveBg,
    Color? accent,
    Color? accentSoft,
    Color? subtleFill,
  }) {
    return StarfolioGlassTheme(
      isDark: isDark ?? this.isDark,
      backgroundBase: backgroundBase ?? this.backgroundBase,
      ambientColors: ambientColors ?? this.ambientColors,
      glassTint: glassTint ?? this.glassTint,
      glassHighlightBorder: glassHighlightBorder ?? this.glassHighlightBorder,
      glassShadowColor: glassShadowColor ?? this.glassShadowColor,
      cardTint: cardTint ?? this.cardTint,
      cardBorder: cardBorder ?? this.cardBorder,
      frostedCaptionBg: frostedCaptionBg ?? this.frostedCaptionBg,
      frostedCaptionInk: frostedCaptionInk ?? this.frostedCaptionInk,
      frostedCaptionMuted: frostedCaptionMuted ?? this.frostedCaptionMuted,
      navActiveBg: navActiveBg ?? this.navActiveBg,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      subtleFill: subtleFill ?? this.subtleFill,
    );
  }

  @override
  StarfolioGlassTheme lerp(
    ThemeExtension<StarfolioGlassTheme>? other,
    double t,
  ) {
    if (other is! StarfolioGlassTheme) return this;
    return StarfolioGlassTheme(
      isDark: t < 0.5 ? isDark : other.isDark,
      backgroundBase: Color.lerp(backgroundBase, other.backgroundBase, t)!,
      ambientColors: [
        for (var i = 0; i < ambientColors.length; i++)
          Color.lerp(ambientColors[i], other.ambientColors[i], t)!,
      ],
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassHighlightBorder:
          Color.lerp(glassHighlightBorder, other.glassHighlightBorder, t)!,
      glassShadowColor:
          Color.lerp(glassShadowColor, other.glassShadowColor, t)!,
      cardTint: Color.lerp(cardTint, other.cardTint, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      frostedCaptionBg:
          Color.lerp(frostedCaptionBg, other.frostedCaptionBg, t)!,
      frostedCaptionInk:
          Color.lerp(frostedCaptionInk, other.frostedCaptionInk, t)!,
      frostedCaptionMuted:
          Color.lerp(frostedCaptionMuted, other.frostedCaptionMuted, t)!,
      navActiveBg: Color.lerp(navActiveBg, other.navActiveBg, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      subtleFill: Color.lerp(subtleFill, other.subtleFill, t)!,
    );
  }
}

abstract final class AppTheme {
  static ThemeData light() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFF3B5BFF),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFE8EDFF),
      onPrimaryContainer: Color(0xFF1E32A8),
      secondary: Color(0xFF6E5BFF),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFF0EEFF),
      onSecondaryContainer: Color(0xFF3927A6),
      error: Color(0xFFD9384A),
      onError: Colors.white,
      errorContainer: Color(0xFFFFE5E8),
      onErrorContainer: Color(0xFF8C1D2A),
      surface: Color(0xFFFFFFFF),
      onSurface: Color(0xFF151826),
      surfaceContainerLowest: Color(0xFFF2F5FA),
      surfaceContainerLow: Color(0xFFF8FAFE),
      surfaceContainer: Color(0xFFEEF2F8),
      surfaceContainerHigh: Color(0xFFE5EAF3),
      surfaceContainerHighest: Color(0xFFDCE2EE),
      onSurfaceVariant: Color(0xFF50586D),
      outline: Color(0x1A151826),
      outlineVariant: Color(0x12151826),
    );
    return _build(colorScheme, StarfolioGlassTheme.light);
  }

  static ThemeData dark() {
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFF7C90FF),
      onPrimary: Color(0xFF0B0E17),
      primaryContainer: Color(0x337C90FF),
      onPrimaryContainer: Color(0xFFE2E8FF),
      secondary: Color(0xFF9F8CFF),
      onSecondary: Color(0xFF151133),
      secondaryContainer: Color(0x339F8CFF),
      onSecondaryContainer: Color(0xFFECE9FF),
      error: Color(0xFFFF7A88),
      onError: Color(0xFF3E0A11),
      errorContainer: Color(0x38FF7A88),
      onErrorContainer: Color(0xFFFFDCE0),
      surface: Color(0xFF131826),
      onSurface: Color(0xFFF3F5FC),
      surfaceContainerLowest: Color(0xFF0B0E17),
      surfaceContainerLow: Color(0xFF101522),
      surfaceContainer: Color(0x14FFFFFF),
      surfaceContainerHigh: Color(0x1FFFFFFF),
      surfaceContainerHighest: Color(0x2BFFFFFF),
      onSurfaceVariant: Color(0xFFAEB7CE),
      outline: Color(0x24FFFFFF),
      outlineVariant: Color(0x17FFFFFF),
    );
    return _build(colorScheme, StarfolioGlassTheme.dark);
  }

  static ThemeData _build(
    ColorScheme colorScheme,
    StarfolioGlassTheme glass,
  ) {
    final baseText = ThemeData(
      brightness: colorScheme.brightness,
      useMaterial3: true,
    ).textTheme;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: Colors.transparent,
      extensions: [glass],
      textTheme: baseText.apply(
        bodyColor: colorScheme.onSurface,
        displayColor: colorScheme.onSurface,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: glass.cardTint,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: glass.cardBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: glass.isDark
            ? const Color(0x14FFFFFF)
            : const Color(0xB8FFFFFF),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          side: BorderSide(color: colorScheme.outline),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: glass.isDark
            ? const Color(0xF0141929)
            : const Color(0xF5FFFFFF),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: glass.glassHighlightBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: glass.isDark
            ? const Color(0xF0141929)
            : const Color(0xF5FFFFFF),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
