import 'package:flutter/material.dart';
import 'tokens.dart';

/// Tema `StrideColors` ustiga quriladi. Ranglarga to'g'ridan-to'g'ri murojaat
/// qilish o'rniga `context.c` ishlatiladi — palitra almashganda hamma joy o'zgaradi.
class StrideTheme extends InheritedWidget {
  const StrideTheme({super.key, required this.colors, required super.child});

  final StrideColors colors;

  static StrideColors of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<StrideTheme>();
    assert(w != null, 'StrideTheme topilmadi');
    return w!.colors;
  }

  @override
  bool updateShouldNotify(StrideTheme oldWidget) => oldWidget.colors != colors;
}

extension StrideContext on BuildContext {
  StrideColors get c => StrideTheme.of(this);

  /// Tizimda "harakatni kamaytirish" yoqilganmi.
  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;
}

ThemeData buildTheme(StridePalette palette, Brightness brightness) {
  final c = colorsFor(palette, brightness);
  final base = ThemeData(brightness: brightness, useMaterial3: true);

  return base.copyWith(
    scaffoldBackgroundColor: c.background,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: c.accent, onPrimary: c.onAccent,
      secondary: c.accent, onSecondary: c.onAccent,
      surface: c.surface, onSurface: c.text,
      error: c.danger, onError: c.onAccent,
      surfaceContainerHighest: c.softAccent,
      outline: c.outline,
    ),
    textTheme: base.textTheme.apply(bodyColor: c.text, displayColor: c.text).copyWith(
      // sp o'lchamlari: tizim shrift sozlamasi bilan kattalashadi.
      headlineSmall: TextStyle(fontSize: 28, height: 1.2, fontWeight: FontWeight.w600, color: c.text),
      titleMedium: TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w600, color: c.text),
      bodyLarge: TextStyle(fontSize: 16, height: 1.45, color: c.text),
      bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: c.textSecondary),
      labelLarge: TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w600, color: c.text),
    ),
    cardTheme: CardThemeData(
      color: c.surface, elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Space.radiusCard)),
      margin: EdgeInsets.zero,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent, foregroundColor: c.onAccent,
        minimumSize: const Size.fromHeight(Space.primaryButton),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Space.radiusSmall)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text, side: BorderSide(color: c.outline),
        minimumSize: const Size(Space.minTarget, Space.minTarget),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Space.radiusSmall)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        minimumSize: const Size(Space.minTarget, Space.minTarget),
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      indicatorColor: c.softAccent,
      height: 72,
      // Belgilar yonida nomi doim ko'rinadi.
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12, color: c.text,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? c.accent : c.textSecondary),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: c.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.lg),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Space.radiusSmall),
        borderSide: BorderSide(color: c.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Space.radiusSmall),
        borderSide: BorderSide(color: c.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Space.radiusSmall),
        borderSide: BorderSide(color: c.accent, width: 2),
      ),
      labelStyle: TextStyle(color: c.textSecondary),
    ),
    dividerTheme: DividerThemeData(color: c.outline.withValues(alpha: 0.4), thickness: 1),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: c.softAccent,
      labelStyle: TextStyle(color: c.text, fontSize: 13),
      side: BorderSide.none,
    ),
    // Ko'rinadigan fokus halqasi.
    focusColor: c.accent,
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.text, contentTextStyle: TextStyle(color: c.background),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
