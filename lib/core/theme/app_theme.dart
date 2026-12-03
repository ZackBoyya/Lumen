import 'package:material_ui/material_ui.dart';

/// Lumen design tokens inspired by the minimalist neon cyan-violet-magenta icon.
class LumenColors {
  LumenColors._();

  static const Color obsidian = Color(0xFF0D0A1A);
  static const Color backdrop = Color(0xFF080612);
  static const Color surface = Color(0xFF17122B);
  static const Color surfaceElevated = Color(0xFF211A3D);
  static const Color modalSurface = Color(0xFF1A1430);

  static const Color accent = Color(0xFFFF2E93);
  static const Color violet = Color(0xFF8B5CF6);
  static const Color amber = Color(0xFFFCD34D);
  static const Color emerald = Color(0xFF34D399);
  static const Color cyan = Color(0xFF22D3EE);

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = Color(0xFFB4AED0);
  static const Color textMuted = Color(0xFF7A7399);

  static const Color glassBorder = Color(0x1FFFFFFF);
  static const Color glassFill = Color(0x14A78BFA);
  static const Color glassBarFill = Color(0xCC17122B);
  static const Color glassMiniFill = Color(0xD6211A3D);

  static const LinearGradient lumenGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [cyan, Color(0xFF7C3AED), accent],
  );
}

class LumenTheme {
  LumenTheme._();

  static ThemeData dark() {
    const colorScheme = ColorScheme.dark(
      primary: LumenColors.accent,
      secondary: LumenColors.cyan,
      tertiary: LumenColors.violet,
      surface: LumenColors.surface,
      onPrimary: Colors.white,
      onSecondary: Colors.black,
      onSurface: LumenColors.textPrimary,
      error: Color(0xFFEF4444),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: LumenColors.obsidian,
      canvasColor: LumenColors.obsidian,
      fontFamily: 'SF Pro Display',
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: Colors.white,
        inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
        thumbColor: Colors.white,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: ZoomPageTransitionsBuilder(),
          TargetPlatform.windows: ZoomPageTransitionsBuilder(),
        },
      ),
    );
  }
}
