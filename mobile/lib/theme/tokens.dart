import 'package:flutter/material.dart';

/// Rang tokenlari `docs/design-research.md` (v0.2) dan.
/// Yashil qiymatlar hujjatda aniq berilgan. Indigo va terrakota hujjatda faqat
/// kontrast natijasi bilan tilga olingan, aniq hex yo'q edi — bu qiymatlar shu
/// yerda tanlandi va `test/contrast_test.dart` da WCAG formulasi bilan tekshiriladi.
enum StridePalette { green, indigo, terracotta }

class StrideColors {
  const StrideColors({
    required this.background,
    required this.surface,
    required this.text,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.softAccent,
    required this.outline,
    required this.warning,
    required this.danger,
  });

  final Color background;
  final Color surface;
  final Color text;
  final Color textSecondary;

  /// Rangli urg'u faqat asosiy harakat, tanlangan bo'lim va mazmunli holatlarda.
  final Color accent;
  final Color onAccent;
  final Color softAccent;
  final Color outline;
  final Color warning;
  final Color danger;
}

const _greenLight = StrideColors(
  background: Color(0xFFF5F5EF), surface: Color(0xFFFFFEF9),
  text: Color(0xFF222C25), textSecondary: Color(0xFF59655B),
  accent: Color(0xFF31583E), onAccent: Color(0xFFFFFEF9), softAccent: Color(0xFFE4EBDF),
  outline: Color(0xFF79857B), warning: Color(0xFF7A5210), danger: Color(0xFF8A2F22),
);
const _greenDark = StrideColors(
  background: Color(0xFF171D19), surface: Color(0xFF232B25),
  text: Color(0xFFECF1E9), textSecondary: Color(0xFFB8C2B8),
  accent: Color(0xFFB4D3A4), onAccent: Color(0xFF171D19), softAccent: Color(0xFF2C3A2F),
  outline: Color(0xFF6D796F), warning: Color(0xFFE5C07B), danger: Color(0xFFE99286),
);
const _indigoLight = StrideColors(
  background: Color(0xFFF4F5F8), surface: Color(0xFFFDFDFF),
  text: Color(0xFF1E2230), textSecondary: Color(0xFF565E75),
  accent: Color(0xFF35407A), onAccent: Color(0xFFFDFDFF), softAccent: Color(0xFFE3E6F0),
  outline: Color(0xFF767C90), warning: Color(0xFF7A5210), danger: Color(0xFF8A2F22),
);
const _indigoDark = StrideColors(
  background: Color(0xFF15171E), surface: Color(0xFF212533),
  text: Color(0xFFE8EAF2), textSecondary: Color(0xFFB4BACD),
  accent: Color(0xFFA8B4E8), onAccent: Color(0xFF15171E), softAccent: Color(0xFF2B3145),
  outline: Color(0xFF6C7386), warning: Color(0xFFE5C07B), danger: Color(0xFFE99286),
);
const _terraLight = StrideColors(
  background: Color(0xFFF7F3EF), surface: Color(0xFFFFFCF8),
  text: Color(0xFF2C241F), textSecondary: Color(0xFF6B5A50),
  accent: Color(0xFF8A4530), onAccent: Color(0xFFFFFCF8), softAccent: Color(0xFFEFE3D9),
  outline: Color(0xFF877569), warning: Color(0xFF7A5210), danger: Color(0xFF8A2F22),
);
const _terraDark = StrideColors(
  background: Color(0xFF1B1614), surface: Color(0xFF2A2320),
  text: Color(0xFFF1E9E4), textSecondary: Color(0xFFC6B5AC),
  accent: Color(0xFFE0A38E), onAccent: Color(0xFF1B1614), softAccent: Color(0xFF3A2F2A),
  outline: Color(0xFF7E6E66), warning: Color(0xFFE5C07B), danger: Color(0xFFE99286),
);

StrideColors colorsFor(StridePalette palette, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  switch (palette) {
    case StridePalette.green:
      return dark ? _greenDark : _greenLight;
    case StridePalette.indigo:
      return dark ? _indigoDark : _indigoLight;
    case StridePalette.terracotta:
      return dark ? _terraDark : _terraLight;
  }
}

/// Oraliq va o'lcham tokenlari (`mobile-ux-rejasi.md` §2).
class Space {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;

  /// Ekran cheti.
  static const double screen = 20;
  static const double xl = 24;

  /// Minimal bosish maydoni (Android talabi).
  static const double minTarget = 48;

  /// Asosiy tugma balandligi.
  static const double primaryButton = 56;
  static const double radiusCard = 22;
  static const double radiusSmall = 14;
}
