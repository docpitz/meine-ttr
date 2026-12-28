import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Farben rund um den Tisch: blaue Platte, weiße Linien, oranger Ball.
/// Der Ball steht ausschließlich für den angemeldeten Nutzer.
abstract final class TT {
  static const table = Color(0xFF123E73);
  static const tableDark = Color(0xFF0F3159);
  static const ball = Color(0xFFFF8A2B);
  static const line = Colors.white;
}

const tabular = [FontFeature.tabularFigures()];

bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Color meTint(BuildContext c) =>
    _dark(c) ? const Color(0xFF1E3247) : const Color(0xFFE6EEF8);

/// Grün für Plus, Rot für Minus. Das Vorzeichen steht immer dabei.
Color resultColor(BuildContext c, int v) => switch (v) {
  > 0 => _dark(c) ? const Color(0xFF7FD49B) : const Color(0xFF1B6E3C),
  < 0 => _dark(c) ? const Color(0xFFFFB4AB) : const Color(0xFFB3261E),
  _ => Theme.of(c).colorScheme.onSurfaceVariant,
};

/// Seitenrand; begrenzt den Inhalt auf breiten Displays auf 680 Punkte.
double pageInset(BuildContext c) =>
    max(16, (MediaQuery.sizeOf(c).width - 680) / 2);

/// Ab hier stehen Zahlen unter statt neben dem Namen.
bool largeText(BuildContext c) => MediaQuery.textScalerOf(c).scale(10) >= 15;

ThemeData buildTheme(Brightness b) {
  final light = b == Brightness.light;
  Color pick(int l, int d) => Color(light ? l : d);
  final onSurface = pick(0xFF14202C, 0xFFE8EDF2);
  final muted = pick(0xFF52606E, 0xFFA3B1BF);
  final surface = pick(0xFFF3F5F8, 0xFF0D131A);
  final card = pick(0xFFFFFFFF, 0xFF18212B);
  final primary = pick(0xFF123E73, 0xFF9CC4F5);
  final onPrimary = pick(0xFFFFFFFF, 0xFF0B2A4D);
  final outline = pick(0xFF7A8794, 0xFF6F7E8D);
  final divider = pick(0xFFDDE3EA, 0xFF2C3946);

  final scheme = ColorScheme.fromSeed(
    seedColor: TT.table,
    brightness: b,
    primary: primary,
    onPrimary: onPrimary,
    surface: surface,
    onSurface: onSurface,
    onSurfaceVariant: muted,
    surfaceContainerLow: card,
    surfaceContainer: card,
    outline: outline,
    outlineVariant: divider,
    error: pick(0xFFB3261E, 0xFFFFB4AB),
  );
  // Schrift der Plattform, auch für Knöpfe und Titel.
  final family = ThemeData(brightness: b).textTheme.bodyMedium?.fontFamily;
  TextStyle style(double size, FontWeight weight, [Color? color]) => TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: 0,
    color: color ?? onSurface,
  );

  OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: c, width: w),
  );

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    textTheme: TextTheme(
      headlineMedium: style(28, FontWeight.w700),
      titleLarge: style(20, FontWeight.w700),
      titleMedium: style(17, FontWeight.w700).copyWith(fontFeatures: tabular),
      bodyLarge: style(16, FontWeight.w500),
      bodyMedium: style(14, FontWeight.w400, muted),
      bodySmall: style(12, FontWeight.w400, muted),
      labelLarge: style(15, FontWeight.w600),
    ),
    dividerTheme: DividerThemeData(color: divider, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: style(17, FontWeight.w600),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: card,
      hintStyle: style(16, FontWeight.w400, muted),
      border: border(outline, 1),
      enabledBorder: border(outline, 1),
      focusedBorder: border(primary, 2),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 8),
        ),
        side: WidgetStatePropertyAll(BorderSide(color: outline)),
        textStyle: WidgetStatePropertyAll(style(15, FontWeight.w600)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? primary : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? onPrimary
              : s.contains(WidgetState.disabled)
              ? muted
              : onSurface,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        side: BorderSide(color: outline),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: UnderlineTabIndicator(
        borderSide: BorderSide(color: primary, width: 3),
      ),
      labelColor: onSurface,
      unselectedLabelColor: muted,
      labelStyle: style(16, FontWeight.w700),
      unselectedLabelStyle: style(16, FontWeight.w500),
      dividerColor: divider,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: card,
      indicatorColor: pick(0xFFE6EEF8, 0xFF1E3247),
      height: 64,
    ),
  );
}
