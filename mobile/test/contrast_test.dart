import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:stride/theme/tokens.dart';

/// WCAG 2.2 nisbiy yorqinlik va kontrast nisbati.
double _lin(int c) {
  final v = c / 255;
  return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double _luminance(Color c) {
  final r = (c.r * 255).round(), g = (c.g * 255).round(), b = (c.b * 255).round();
  return 0.2126 * _lin(r) + 0.7152 * _lin(g) + 0.0722 * _lin(b);
}

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  // `design-research.md` mo'ljali: oddiy matn 4.5:1, matnsiz grafik/boshqaruv 3:1.
  const textMin = 4.5;
  const nonTextMin = 3.0;

  for (final palette in StridePalette.values) {
    for (final brightness in Brightness.values) {
      final c = colorsFor(palette, brightness);
      final name = '${palette.name}/${brightness.name}';

      test('$name — matn kontrasti $textMin dan past emas', () {
        final pairs = <String, double>{
          'text/background': contrast(c.text, c.background),
          'text/surface': contrast(c.text, c.surface),
          'text/softAccent': contrast(c.text, c.softAccent),
          'textSecondary/background': contrast(c.textSecondary, c.background),
          'textSecondary/surface': contrast(c.textSecondary, c.surface),
          'textSecondary/softAccent': contrast(c.textSecondary, c.softAccent),
          'onAccent/accent': contrast(c.onAccent, c.accent),
        };
        for (final e in pairs.entries) {
          expect(e.value, greaterThanOrEqualTo(textMin), reason: '$name ${e.key} = ${e.value.toStringAsFixed(2)}');
        }
      });

      test('$name — grafik va chegara kontrasti $nonTextMin dan past emas', () {
        final pairs = <String, double>{
          'accent/background': contrast(c.accent, c.background),
          'accent/surface': contrast(c.accent, c.surface),
          'outline/background': contrast(c.outline, c.background),
          'warning/surface': contrast(c.warning, c.surface),
          'danger/surface': contrast(c.danger, c.surface),
        };
        for (final e in pairs.entries) {
          expect(e.value, greaterThanOrEqualTo(nonTextMin), reason: '$name ${e.key} = ${e.value.toStringAsFixed(2)}');
        }
      });
    }
  }

  test('yashil palitra hujjatdagi qiymatlarga mos', () {
    final light = colorsFor(StridePalette.green, Brightness.light);
    expect(light.background.toARGB32().toRadixString(16), 'fff5f5ef');
    expect(light.surface.toARGB32().toRadixString(16), 'fffffef9');
    expect(light.text.toARGB32().toRadixString(16), 'ff222c25');
    expect(light.accent.toARGB32().toRadixString(16), 'ff31583e');
    final dark = colorsFor(StridePalette.green, Brightness.dark);
    expect(dark.background.toARGB32().toRadixString(16), 'ff171d19');
    expect(dark.accent.toARGB32().toRadixString(16), 'ffb4d3a4');
  });

  test('bosish maydoni Android talabidan kichik emas', () {
    expect(Space.minTarget, greaterThanOrEqualTo(48));
    expect(Space.primaryButton, greaterThanOrEqualTo(48));
  });
}
