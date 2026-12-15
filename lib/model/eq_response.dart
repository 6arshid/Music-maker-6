import 'dart:math' as math;

import 'effects.dart';

/// Filter shapes of the engine's state-variable EQ sections.
enum EqShape { bell, lowShelf, highShelf, lowPass, highPass, bandPass, notch }

/// One section of the engine's trapezoidal SVF (a port of
/// `dsp::filter::SvfCoefs`), so the EQ curve on screen is the exact
/// digital response the engine applies.
class SvfSection {
  factory SvfSection(EqShape shape, double freq, double q, double gainDb, double sr) {
    final f = freq.clamp(5.0, sr * 0.49);
    final qq = math.max(q, 0.025);
    final base = math.tan(math.pi * f / sr);
    final a = math.pow(10, gainDb / 40).toDouble();
    final k = 1 / qq;
    return switch (shape) {
      EqShape.bell => SvfSection._(base, 1 / (qq * a), 1, (1 / (qq * a)) * (a * a - 1), 0),
      EqShape.lowShelf => SvfSection._(base / math.sqrt(a), k, 1, k * (a - 1), a * a - 1),
      EqShape.highShelf => SvfSection._(base * math.sqrt(a), k, a * a, k * (1 - a) * a, 1 - a * a),
      EqShape.lowPass => SvfSection._(base, k, 0, 0, 1),
      EqShape.highPass => SvfSection._(base, k, 1, -k, -1),
      EqShape.bandPass => SvfSection._(base, k, 0, k, 0),
      EqShape.notch => SvfSection._(base, k, 1, -k, 0),
    };
  }

  const SvfSection._(this.g, this.k, this.m0, this.m1, this.m2);

  final double g, k, m0, m1, m2;

  /// Linear magnitude at [freq].
  double magnitude(double freq, double sr) {
    final w = math.tan(math.pi * freq.clamp(0.0, sr * 0.4999) / sr) / g;
    final dr = 1 - w * w;
    final di = k * w;
    final den = dr * dr + di * di;
    final br = (w * di) / den;
    final bi = (w * dr) / den;
    final lr = dr / den;
    final li = -di / den;
    final re = m0 + m1 * br + m2 * lr;
    final im = m1 * bi + m2 * li;
    return math.sqrt(re * re + im * im);
  }
}

/// Engine shape of a Contour band type choice (table order).
EqShape contourShape(int choice) => switch (choice) {
  1 => EqShape.lowShelf,
  2 => EqShape.highShelf,
  3 => EqShape.highPass,
  4 => EqShape.lowPass,
  5 => EqShape.notch,
  6 => EqShape.bandPass,
  _ => EqShape.bell,
};

/// Butterworth section Qs for 1–4 cascaded sections (12–48 dB/oct).
const List<List<double>> _butterworthQs = [
  [0.70710677],
  [0.5411961, 1.306563],
  [0.5176381, 0.70710677, 1.9318516],
  [0.5097956, 0.6013449, 0.8999762, 2.5629154],
];

/// Whether a band type uses gain (bells and shelves).
bool contourUsesGain(int choice) => choice <= 2;

/// Whether a band type is a cut whose slope applies.
bool contourIsCut(int choice) => choice == 3 || choice == 4;

/// The sections of one band (port of `fx::contour::band_sections`).
List<SvfSection> contourSections(int choice, int slope, double freq, double q, double gain, double sr) {
  final shape = contourShape(choice);
  if (shape == EqShape.highPass || shape == EqShape.lowPass) {
    final qs = _butterworthQs[slope.clamp(0, 3)];
    final res = q / math.sqrt1_2;
    return [
      for (var k = 0; k < qs.length; k++) SvfSection(shape, freq, k == qs.length - 1 ? qs[k] * res : qs[k], 0, sr),
    ];
  }
  return [SvfSection(shape, freq, q, gain, sr)];
}

/// Response of Contour's bands, cached per effect state.
class ContourResponse {
  ContourResponse(EffectSlot fx, this.sampleRate)
    : bands = [
        for (var b = 0; b < ContourP.bands; b++)
          fx.on(ContourP.band(b, ContourP.on))
              ? contourSections(
                  fx.i(ContourP.band(b, ContourP.type)),
                  fx.i(ContourP.band(b, ContourP.slope)),
                  fx.v(ContourP.band(b, ContourP.freq)),
                  fx.v(ContourP.band(b, ContourP.q)),
                  fx.v(ContourP.band(b, ContourP.gain)),
                  sampleRate,
                )
              : const [],
      ],
      outputDb = fx.v(ContourP.output);

  final double sampleRate;

  /// Sections of each band (empty when the band is off).
  final List<List<SvfSection>> bands;
  final double outputDb;

  static double _db(double mag) => 20 * math.log(math.max(mag, 1e-9)) / math.ln10;

  /// One band's contribution in dB at [freq].
  double bandDb(int band, double freq) {
    var m = 1.0;
    for (final s in bands[band]) {
      m *= s.magnitude(freq, sampleRate);
    }
    return _db(m);
  }

  /// The whole EQ (all bands and the output gain) in dB at [freq].
  double totalDb(double freq) {
    var m = 1.0;
    for (final b in bands) {
      for (final s in b) {
        m *= s.magnitude(freq, sampleRate);
      }
    }
    return _db(m) + outputDb;
  }
}
