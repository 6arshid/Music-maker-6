import 'package:flutter/material.dart' show ThemeExtension;
import 'package:flutter/widgets.dart';

/// Font families bundled in assets/fonts (no runtime downloads).
abstract final class Mm6Fonts {
  static const persian = 'Estedad';
  static const latin = 'PlexCondensed';
  static const mono = 'PlexMono';
}

/// Type scale: 11, 12, 13, 15, 20, 28. The UI family depends on the locale;
/// numbers and readouts always use the mono family with tabular figures.
@immutable
class Mm6Type extends ThemeExtension<Mm6Type> {
  const Mm6Type._({required this.family, required this.fallback, required this.isPersian, required this.color});

  factory Mm6Type.forLocale(Locale locale, Color textColor) {
    final fa = locale.languageCode == 'fa';
    return Mm6Type._(
      family: fa ? Mm6Fonts.persian : Mm6Fonts.latin,
      fallback: fa ? const [Mm6Fonts.latin] : const [Mm6Fonts.persian],
      isPersian: fa,
      color: textColor,
    );
  }

  final String family;
  final List<String> fallback;
  final bool isPersian;
  final Color color;

  static const tabular = [FontFeature.tabularFigures()];

  TextStyle _ui(double size, FontWeight weight, {double? height, double spacing = 0}) => TextStyle(
    fontFamily: family,
    fontFamilyFallback: fallback,
    fontSize: size,
    fontWeight: weight,
    // Estedad sits taller; give Persian lines a little more air.
    height: height ?? (isPersian ? 1.55 : 1.3),
    letterSpacing: isPersian ? 0 : spacing,
    color: color,
  );

  /// 11 — dense labels, step numbers, hint bar.
  TextStyle get xs => _ui(11, FontWeight.w400);

  /// 11 caps-style editorial label ("01 — CHANNEL RACK").
  TextStyle get label => _ui(11, FontWeight.w600, spacing: 0.9);

  /// 12 — control captions, list rows.
  TextStyle get sm => _ui(12, FontWeight.w400);

  /// 13 — default body text.
  TextStyle get body => _ui(13, FontWeight.w400);

  /// 15 — section titles.
  TextStyle get title => _ui(15, FontWeight.w500);

  /// 20 — dialog headings.
  TextStyle get heading => _ui(20, FontWeight.w500, height: isPersian ? 1.5 : 1.2);

  /// 28 — display (About, board header).
  TextStyle get display => _ui(28, FontWeight.w500, height: isPersian ? 1.4 : 1.1, spacing: -0.2);

  /// Mono readout with tabular figures.
  TextStyle mono(double size, {FontWeight weight = FontWeight.w500}) => TextStyle(
    fontFamily: Mm6Fonts.mono,
    fontFamilyFallback: const [Mm6Fonts.persian],
    fontSize: size,
    fontWeight: weight,
    height: 1.2,
    fontFeatures: tabular,
    color: color,
  );

  @override
  Mm6Type copyWith({Color? color}) =>
      Mm6Type._(family: family, fallback: fallback, isPersian: isPersian, color: color ?? this.color);

  @override
  Mm6Type lerp(ThemeExtension<Mm6Type>? other, double t) => other is Mm6Type && t >= 0.5 ? other : this;
}
