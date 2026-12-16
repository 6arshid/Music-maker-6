import 'dart:math' as math;
import 'dart:ui' show Color;

/// WCAG 2.x contrast helpers.
abstract final class Contrast {
  static double _channel(double c) => c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

  static double luminance(Color color) =>
      0.2126 * _channel(color.r) + 0.7152 * _channel(color.g) + 0.0722 * _channel(color.b);

  static double ratio(Color a, Color b) {
    final la = luminance(a), lb = luminance(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// Texts, at least and enhanced.
  static const aa = 4.5;
  static const aaa = 7.0;

  /// Lines, lights and marks.
  static const marks = 3.0;
}
