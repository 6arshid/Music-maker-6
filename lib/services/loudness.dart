import 'dart:math' as math;
import 'dart:typed_data';

/// Loudness of a recording (ITU-R BS.1770 / EBU R128).
typedef Loudness = ({double lufs, double peakDb, double truePeakDb});

const double silentLufs = -70;

/// A biquad in direct form I over one channel.
class _Biquad {
  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);
  final double b0, b1, b2, a1, a2;
  double x1 = 0, x2 = 0, y1 = 0, y2 = 0;

  double run(double x) {
    final y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = y;
    return y;
  }
}

/// The K-weighting filters of BS.1770 for [sr] (pre-filter shelf and RLB
/// high-pass), derived for any sample rate.
List<_Biquad> _kWeighting(double sr) {
  // Stage 1: high shelf.
  const f0 = 1681.974450955533, g = 3.999843853973347, q = 0.7071752369554196;
  final k = math.tan(math.pi * f0 / sr);
  final vh = math.pow(10, g / 20).toDouble();
  final vb = math.pow(vh, 0.4996667741545416).toDouble();
  final a0 = 1 + k / q + k * k;
  final shelf = _Biquad(
    (vh + vb * k / q + k * k) / a0,
    2 * (k * k - vh) / a0,
    (vh - vb * k / q + k * k) / a0,
    2 * (k * k - 1) / a0,
    (1 - k / q + k * k) / a0,
  );
  // Stage 2: high-pass.
  const f1 = 38.13547087602444, q1 = 0.5003270373238773;
  final k1 = math.tan(math.pi * f1 / sr);
  final d = 1 + k1 / q1 + k1 * k1;
  final hp = _Biquad(1, -2, 1, 2 * (k1 * k1 - 1) / d, (1 - k1 / q1 + k1 * k1) / d);
  return [shelf, hp];
}

/// Integrated loudness, sample peak and true peak (4× oversampled) of
/// interleaved [samples].
Loudness measureLoudness(Float32List samples, {required int sampleRate, required int channels}) {
  final ch = math.max(1, channels);
  final frames = samples.length ~/ ch;
  if (frames == 0) return (lufs: silentLufs, peakDb: -120, truePeakDb: -120);
  final filters = [for (var c = 0; c < ch; c++) _kWeighting(sampleRate.toDouble())];
  // Mean square per 100 ms step; blocks are 400 ms with 75 % overlap.
  final step = (sampleRate * 0.1).round();
  final steps = <double>[];
  var acc = 0.0;
  var n = 0;
  var peak = 0.0;
  for (var i = 0; i < frames; i++) {
    for (var c = 0; c < ch; c++) {
      final x = samples[i * ch + c];
      final ax = x.abs();
      if (ax > peak) peak = ax;
      final f = filters[c];
      final y = f[1].run(f[0].run(x));
      acc += y * y;
    }
    if (++n == step) {
      steps.add(acc / step);
      acc = 0;
      n = 0;
    }
  }
  final blocks = <double>[];
  for (var i = 0; i + 4 <= steps.length; i++) {
    blocks.add((steps[i] + steps[i + 1] + steps[i + 2] + steps[i + 3]) / 4);
  }
  // Short recordings: one block of what there is.
  if (blocks.isEmpty && steps.isNotEmpty) blocks.add(steps.reduce((a, b) => a + b) / steps.length);
  double lufsOf(double ms) => ms <= 0 ? -200 : -0.691 + 10 * math.log(ms) / math.ln10;
  final abs = [
    for (final b in blocks)
      if (lufsOf(b) > -70) b,
  ];
  double lufs = silentLufs;
  if (abs.isNotEmpty) {
    final rel = lufsOf(abs.reduce((a, b) => a + b) / abs.length) - 10;
    final gated = [
      for (final b in abs)
        if (lufsOf(b) > rel) b,
    ];
    if (gated.isNotEmpty) lufs = math.max(silentLufs, lufsOf(gated.reduce((a, b) => a + b) / gated.length));
  }
  return (lufs: lufs, peakDb: _db(peak), truePeakDb: _db(math.max(peak, _truePeak(samples, ch))));
}

double _db(double x) => x <= 1e-6 ? -120 : 20 * math.log(x) / math.ln10;

/// Peak between samples: 4× oversampling with a short windowed-sinc.
double _truePeak(Float32List s, int ch) {
  const taps = 8;
  final frames = s.length ~/ ch;
  var peak = 0.0;
  // Phases 1..3 of 4 (phase 0 is the sample itself).
  final kernels = [
    for (var ph = 1; ph < 4; ph++)
      [
        for (var t = -taps + 1; t <= taps; t++)
          () {
            final x = t - ph / 4;
            final sinc = x == 0 ? 1.0 : math.sin(math.pi * x) / (math.pi * x);
            final w = 0.5 + 0.5 * math.cos(math.pi * x / taps);
            return sinc * w;
          }(),
      ],
  ];
  for (var c = 0; c < ch; c++) {
    for (var i = taps; i < frames - taps; i++) {
      // Only around loud samples: the true peak is near them.
      final v = s[i * ch + c].abs();
      if (v < peak * 0.7) continue;
      for (final k in kernels) {
        var y = 0.0;
        for (var t = 0; t < k.length; t++) {
          y += k[t] * s[(i + t - taps + 1) * ch + c];
        }
        if (y.abs() > peak) peak = y.abs();
      }
    }
  }
  return peak;
}
