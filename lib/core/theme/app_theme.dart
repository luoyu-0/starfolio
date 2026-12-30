import 'package:flutter/material.dart';

abstract final class AppTheme {
  static const Color _lightBackground = Color(0xFFF7F7FA);
  static const Color _lightSurface = Color(0xFFFFFFFF);
  static const Color _lightSurfaceAlt = Color(0xFFF1F2F8);
  static const Color _lightBorder = Color(0xFFE6E8F0);
  static const Color _lightPrimary = Color(0xFF4F46E5);
  static const Color _lightSecondary = Color(0xFF7C3AED);
  static const Color _lightText = Color(0xFF171A26);
  static const Color _lightTextMuted = Color(0xFF5F667A);

  static const Color _darkBackground = Color(0xFF0F1117);
  static const Color _darkSurface = Color(0xFF181B24);
  static const Color _darkSurfaceAlt = Color(0xFF212533);
  static const Color _darkBorder = Color(0xFF2D3346);
  static const Color _darkPrimary = Color(0xFF818CF8);
  static const Color _darkSecondary = Color(0xFFA78BFA);
  static const Color _darkText = Color(0xFFF1F3F9);
  static const Color _darkTextMuted = Color(0xFF9BA3B8);

  static ThemeData light() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: _lightPrimary,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFEEF2FF),
      onPrimaryContainer: Color(0xFF312E81),
      secondary: _lightSecondary,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFF5F3FF),
      onSecondaryContainer: Color(0xFF4C1D95),
      error: Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF991B1B),
      surface: _lightSurface,
      onSurface: _lightText,
      surfaceContainerLowest: _lightSurface,
      surfaceContainerLow: Color(0xFFFAFAFC),
      surfaceContainer: _lightSurfaceAlt,
      surfaceContainerHigh: Color(0xFFEBEDF5),
      surfaceContainerHighest: Color(0xFFE3E6F0),
      onSurfaceVariant: _lightTextMuted,
      outline: _lightBorder,
      outlineVariant: Color(0xFFECEEF5),
    );

    return _buildBaseTheme(
      colorScheme: colorScheme,
      scaffoldBackground: _lightBackground,
      cardBorderColor: _lightBorder,
    );
  }

  static ThemeData dark() {
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: _darkPrimary,
      onPrimary: Color(0xFF1E1B4B),
      primaryContainer: Color(0xFF292B52),
      onPrimaryContainer: Color(0xFFE0E7FF),
      secondary: _darkSecondary,
      onSecondary: Color(0xFF2E1065),
      secondaryContainer: Color(0xFF312456),
      onSecondaryContainer: Color(0xFFEDE9FE),
      error: Color(0xFFF87171),
      onError: Color(0xFF450A0A),
      errorContainer: Color(0xFF521B1B),
      onErrorContainer: Color(0xFFFEE2E2),
      surface: _darkSurface,
      onSurface: _darkText,
      surfaceContainerLowest: _darkBackground,
      surfaceContainerLow: Color(0xFF141720),
      surfaceContainer: _darkSurfaceAlt,
      surfaceContainerHigh: Color(0xFF282D3D),
      surfaceContainerHighest: Color(0xFF32384B),
      onSurfaceVariant: _darkTextMuted,
      outline: _darkBorder,
      outlineVariant: Color(0xFF242938),
    );

    return _buildBaseTheme(
      colorScheme: colorScheme,
      scaffoldBackground: _darkBackground,
      cardBorderColor: _darkBorder,
    );
  }

  static ThemeData _buildBaseTheme({
    required ColorScheme colorScheme,
    required Color scaffoldBackground,
    required Color cardBorderColor,
  }) {
    final baseTextTheme = ThemeData(
      brightness: colorScheme.brightness,
      useMaterial3: true,
    ).textTheme;

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackground,
      textTheme: baseTextTheme.apply(
        bodyColor: colorScheme.onSurface,
        displayColor: colorScheme.onSurface,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBackground,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: cardBorderColor, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cardBorderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cardBorderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(color: cardBorderColor),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: cardBorderColor),
        backgroundColor: colorScheme.surfaceContainer,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: colorScheme.primary),
        selectedLabelTextStyle: TextStyle(
          color: colorScheme.primary,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: cardBorderColor,
        thickness: 1,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: cardBorderColor),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
