import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const accents = <String, Color>{
    'teal': Color(0xFF3D7A6A),
    'indigo': Color(0xFF3F51B5),
    'amber': Color(0xFFC48A1A),
    'rose': Color(0xFFB54A62),
    'slate': Color(0xFF4F6272),
  };

  static Color seedFor(String accent) => accents[accent] ?? accents['teal']!;

  static ThemeData light([String accent = 'teal']) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedFor(accent),
      brightness: Brightness.light,
    );
    return _base(scheme);
  }

  static ThemeData dark([String accent = 'teal']) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedFor(accent),
      brightness: Brightness.dark,
      surface: const Color(0xFF101614),
    );
    return _base(scheme);
  }

  static ThemeData _base(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      visualDensity: VisualDensity.standard,
      scaffoldBackgroundColor: scheme.surface,
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        margin: EdgeInsets.zero,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLowest,
        indicatorColor: scheme.secondaryContainer,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
