import 'package:material_ui/material_ui.dart';

/// Theme-aware fills and foregrounds that keep WCAG AA contrast in dark mode
/// while leaving the existing light-mode pastels unchanged.
class ContrastPalette {
  const ContrastPalette._();

  static const establishedLight = Color(0xFFD9F3E6);
  static const establishedDark = Color(0xFF153328);
  static const establishedDarkFg = Color(0xFFD8FBE8);

  static const buildingLight = Color(0xFFFFF1CC);
  static const buildingDark = Color(0xFF362A12);
  static const buildingDarkFg = Color(0xFFFFE7A8);

  static const warningLight = Color(0xFFFFF4D6);
  static const warningDark = Color(0xFF3A2E12);
  static const warningDarkFg = Color(0xFFFFF1C9);
  static const warningIconLight = Color(0xFF9A6B12);
  static const warningIconDark = Color(0xFFFFD27A);
  static const warningBorder = Color(0xFFE0B15A);

  static const searchHighlight = Color(0xFFFFE08A);
  static const searchHighlightFg = Color(0xFF1A1400);

  static const okDotLight = Color(0xFF2E7D57);
  static const okDotDark = Color(0xFF3DDC97);
  static const warnDotLight = Color(0xFFE08A12);
  static const warnDotDark = Color(0xFFFFD27A);

  static const errorChipLight = Color(0xFFC62828);
  static const errorChipDark = Color(0xFFFFB4AB);
  static const warnChipLight = Color(0xFFEF6C00);
  static const warnChipDark = Color(0xFFFFD27A);
  static const debugChipLight = Color(0xFF546E7A);
  static const debugChipDark = Color(0xFFC5D0DC);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color establishedFill(BuildContext context) =>
      isDark(context) ? establishedDark : establishedLight;

  static Color establishedForeground(BuildContext context) => isDark(context)
      ? establishedDarkFg
      : Theme.of(context).colorScheme.onSurface;

  static Color buildingFill(BuildContext context) =>
      isDark(context) ? buildingDark : buildingLight;

  static Color buildingForeground(BuildContext context) => isDark(context)
      ? buildingDarkFg
      : Theme.of(context).colorScheme.onSurface;

  static Color warningFill(BuildContext context) =>
      isDark(context) ? warningDark : warningLight;

  static Color warningForeground(BuildContext context) =>
      isDark(context) ? warningDarkFg : Theme.of(context).colorScheme.onSurface;

  static Color warningIcon(BuildContext context) =>
      isDark(context) ? warningIconDark : warningIconLight;

  static Color listeningFill(BuildContext context) =>
      isDark(context) ? establishedDark : establishedLight;

  static Color listeningForeground(BuildContext context) => isDark(context)
      ? establishedDarkFg
      : Theme.of(context).colorScheme.onSurface;

  static Color okDot(BuildContext context) =>
      isDark(context) ? okDotDark : okDotLight;

  static Color warnDot(BuildContext context) =>
      isDark(context) ? warnDotDark : warnDotLight;

  static Color idleDot(BuildContext context) =>
      Theme.of(context).colorScheme.outline;

  static Color onSwatch(Color swatch) =>
      ThemeData.estimateBrightnessForColor(swatch) == Brightness.dark
      ? Colors.white
      : const Color(0xFF1A1400);

  static ({Color fg, Color bg}) logLevel(BuildContext context, String level) =>
      logLevelFor(Theme.of(context).colorScheme, level);

  static ({Color fg, Color bg}) logLevelFor(ColorScheme scheme, String level) {
    final dark = scheme.brightness == Brightness.dark;
    final fg = switch (level) {
      'error' => dark ? errorChipDark : errorChipLight,
      'warn' => dark ? warnChipDark : warnChipLight,
      'debug' => dark ? debugChipDark : debugChipLight,
      _ => scheme.primary,
    };
    return (fg: fg, bg: fg.withValues(alpha: dark ? 0.24 : 0.12));
  }

  static Color hopTrack(ColorScheme scheme) {
    if (scheme.brightness != Brightness.dark) {
      return scheme.surfaceContainerHighest;
    }
    return Color.alphaBlend(
      scheme.onSurface.withValues(alpha: 0.55),
      scheme.surfaceContainerLow,
    );
  }

  static double mapLandAlpha(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark ? 0.50 : 0.28;

  static double mapBorderAlpha(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark ? 0.36 : 0.18;

  static double faintGraphicAlpha(ColorScheme scheme, double lightAlpha) {
    if (scheme.brightness != Brightness.dark) return lightAlpha;
    return (lightAlpha + 0.28).clamp(0.0, 0.78);
  }

  static const peerGoodDark = Color(0xFF34D399);
  static const peerFairDark = Color(0xFFFBBF24);
  static const peerPoorDark = Color(0xFFFB923C);
  static const peerUnreachableDark = Color(0xFFF87171);
  static const peerGoodLight = Color(0xFF047857);
  static const peerFairLight = Color(0xFFB45309);
  static const peerPoorLight = Color(0xFFC2410C);
  static const peerUnreachableLight = Color(0xFFDC2626);
  static const mintAccent = Color(0xFF86D6BF);
  static const darkCard = Color(0xFF171D1B);

  static Color peerTier(BuildContext context, String tier) {
    final dark = isDark(context);
    return switch (tier) {
      'good' => dark ? peerGoodDark : peerGoodLight,
      'fair' => dark ? peerFairDark : peerFairLight,
      'poor' => dark ? peerPoorDark : peerPoorLight,
      'unreachable' => dark ? peerUnreachableDark : peerUnreachableLight,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };
  }

  static Color peerTierFill(BuildContext context, String tier) {
    return peerTier(context, tier).withValues(alpha: isDark(context) ? 0.18 : 0.12);
  }
}
