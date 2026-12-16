import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show ThemeExtension;

/// Every colour the app paints comes from here. Widgets read it with
/// `context.colors` and never hard-code colour values.
///
/// Contrast notes (checked by test/core/contrast_test.dart, WCAG AA 4.5:1):
/// - `text3` is only used on `bg`, `surface1` and `surface2`. On `surface3`
///   use `text2`.
/// - `accent` / `record` are fills and LEDs. Coloured *text* uses
///   `accentText` / `recordText`, which keep the hue but pass AA.
@immutable
class Mm6Colors extends ThemeExtension<Mm6Colors> {
  const Mm6Colors({
    required this.brightness,
    required this.bg,
    required this.surface1,
    required this.surface2,
    required this.surface3,
    required this.hairline,
    required this.text1,
    required this.text2,
    required this.text3,
    required this.accent,
    required this.accentText,
    required this.onAccent,
    required this.record,
    required this.recordText,
    required this.meterLow,
    required this.meterMid,
    required this.meterHigh,
    required this.meterOff,
    required this.segmentOn,
    required this.segmentOff,
    required this.displayBg,
    required this.palette,
    required this.noiseOpacity,
    this.highContrast = false,
  });

  final Brightness brightness;
  final Color bg;
  final Color surface1;
  final Color surface2;
  final Color surface3;
  final Color hairline;
  final Color text1;
  final Color text2;
  final Color text3;
  final Color accent;
  final Color accentText;
  final Color onAccent;
  final Color record;
  final Color recordText;
  final Color meterLow;
  final Color meterMid;
  final Color meterHigh;

  /// Unlit meter segments and empty gain-reduction scales.
  final Color meterOff;

  /// Lit and unlit segments of the seven-segment displays.
  final Color segmentOn;
  final Color segmentOff;
  final Color displayBg;

  /// Muted 8-colour palette for channels and clips.
  final List<Color> palette;

  /// Opacity of the background grain (2–3 %).
  final double noiseOpacity;

  /// One of the themes for stronger contrast: what is told apart by its fill
  /// alone gets an edge as well.
  final bool highContrast;

  /// Strength of the lines of a time grid. Full hairlines of the contrast
  /// themes would drown what lies on them.
  double get gridAlpha => highContrast ? 0.45 : 1;

  static const List<Color> channelPalette = [
    Color(0xFFC9963B),
    Color(0xFF3E9C94),
    Color(0xFFB5523B),
    Color(0xFF8A9A4B),
    Color(0xFF5B7DB1),
    Color(0xFF9A6A93),
    Color(0xFFC7B08A),
    Color(0xFF5E8A5A),
  ];

  static const dark = Mm6Colors(
    brightness: Brightness.dark,
    bg: Color(0xFF131211),
    surface1: Color(0xFF1B1A18),
    surface2: Color(0xFF23211F),
    surface3: Color(0xFF2D2A27),
    hairline: Color(0xFF3A3632),
    text1: Color(0xFFECE6DC),
    text2: Color(0xFFA39B90),
    // Spec value #6E675F reaches only 2.9:1; lifted to the lightest value of
    // the same hue that passes AA on bg/surface1/surface2.
    text3: Color(0xFF8F8880),
    accent: Color(0xFFFF6A2B),
    accentText: Color(0xFFFF6A2B),
    onAccent: Color(0xFF131211),
    record: Color(0xFFE5383B),
    recordText: Color(0xFFEC6A6C),
    meterLow: Color(0xFF7FC15E),
    meterMid: Color(0xFFE8B04A),
    meterHigh: Color(0xFFE5483B),
    meterOff: Color(0xFF26231F),
    segmentOn: Color(0xFFFF6A2B),
    segmentOff: Color(0xFF2A2522),
    displayBg: Color(0xFF0E0D0C),
    palette: channelPalette,
    noiseOpacity: 0.028,
  );

  static const light = Mm6Colors(
    brightness: Brightness.light,
    bg: Color(0xFFEEEAE2),
    surface1: Color(0xFFF7F4EE),
    surface2: Color(0xFFE6E1D7),
    surface3: Color(0xFFDAD4C8),
    hairline: Color(0xFFC9C2B5),
    text1: Color(0xFF1C1B19),
    text2: Color(0xFF5A544C),
    text3: Color(0xFF68635C),
    accent: Color(0xFFE2531A),
    // #E2531A as text reaches only 2.6–3.5:1 on paper; same hue, darker.
    accentText: Color(0xFF9B3F1A),
    onAccent: Color(0xFF141312),
    record: Color(0xFFE5383B),
    recordText: Color(0xFFA72F30),
    meterLow: Color(0xFF7FC15E),
    meterMid: Color(0xFFE8B04A),
    meterHigh: Color(0xFFE5483B),
    meterOff: Color(0xFFCFC8BB),
    // Displays stay dark in the light theme, like a lit LCD/LED window
    // set into a pale console.
    segmentOn: Color(0xFFFF6A2B),
    segmentOff: Color(0xFF2E2824),
    displayBg: Color(0xFF1A1816),
    palette: channelPalette,
    noiseOpacity: 0.022,
  );

  /// Both themes once more for people who need stronger contrast: texts
  /// reach WCAG AAA (7:1) and lines 3:1 on every surface, and the grain is
  /// gone. Colours keep their hue.
  static const darkContrast = Mm6Colors(
    brightness: Brightness.dark,
    bg: Color(0xFF000000),
    surface1: Color(0xFF0B0A09),
    surface2: Color(0xFF171513),
    surface3: Color(0xFF262320),
    hairline: Color(0xFF8F877C),
    text1: Color(0xFFFFFFFF),
    text2: Color(0xFFE4DDD2),
    text3: Color(0xFFCDC5B9),
    accent: Color(0xFFFF8447),
    accentText: Color(0xFFFFA477),
    onAccent: Color(0xFF000000),
    record: Color(0xFFFF5C5E),
    recordText: Color(0xFFFFA6A7),
    meterLow: Color(0xFF93DB70),
    meterMid: Color(0xFFFFC85F),
    meterHigh: Color(0xFFFF6A5C),
    meterOff: Color(0xFF3B3631),
    segmentOn: Color(0xFFFF8447),
    segmentOff: Color(0xFF2E2925),
    displayBg: Color(0xFF000000),
    palette: channelPalette,
    noiseOpacity: 0,
    highContrast: true,
  );

  static const lightContrast = Mm6Colors(
    brightness: Brightness.light,
    bg: Color(0xFFFFFFFF),
    surface1: Color(0xFFFFFFFF),
    surface2: Color(0xFFF2EFE8),
    surface3: Color(0xFFE6E1D7),
    hairline: Color(0xFF6E675D),
    text1: Color(0xFF000000),
    text2: Color(0xFF2B2722),
    text3: Color(0xFF3D3832),
    accent: Color(0xFF9B3107),
    accentText: Color(0xFF7F2704),
    onAccent: Color(0xFFFFFFFF),
    record: Color(0xFFC01F22),
    recordText: Color(0xFF8A1618),
    meterLow: Color(0xFF3F7D22),
    meterMid: Color(0xFF9A6A00),
    meterHigh: Color(0xFFC01F22),
    meterOff: Color(0xFFCFC8BB),
    segmentOn: Color(0xFFFF8447),
    segmentOff: Color(0xFF2E2824),
    displayBg: Color(0xFF000000),
    palette: channelPalette,
    noiseOpacity: 0,
    highContrast: true,
  );

  bool get isDark => brightness == Brightness.dark;

  Color paletteAt(int index) => palette[index % palette.length];

  @override
  Mm6Colors copyWith({Color? accent}) => Mm6Colors(
    brightness: brightness,
    bg: bg,
    surface1: surface1,
    surface2: surface2,
    surface3: surface3,
    hairline: hairline,
    text1: text1,
    text2: text2,
    text3: text3,
    accent: accent ?? this.accent,
    accentText: accentText,
    onAccent: onAccent,
    record: record,
    recordText: recordText,
    meterLow: meterLow,
    meterMid: meterMid,
    meterHigh: meterHigh,
    meterOff: meterOff,
    segmentOn: segmentOn,
    segmentOff: segmentOff,
    displayBg: displayBg,
    palette: palette,
    noiseOpacity: noiseOpacity,
    highContrast: highContrast,
  );

  /// Themes switch instantly: interpolating two hand-tuned palettes produces
  /// muddy in-between colours, so lerp snaps at the midpoint.
  @override
  Mm6Colors lerp(ThemeExtension<Mm6Colors>? other, double t) {
    if (other is! Mm6Colors) return this;
    return t < 0.5 ? this : other;
  }
}
