import 'dart:math' as math;
import 'dart:typed_data';

import '../design/meter.dart' show MeterScale;
import 'engine_api.dart';

/// Which telemetry frames reach the interface. The engine reports 60 times
/// a second also while nothing happens, and every report draws the window
/// again: an idle app used over 40 % of a processor core that way.
///
/// Every frame passes while something sounds, moves or records, and for
/// [settle] frames after that (the meters and their peak marks fall in that
/// time). From then on one frame in [every] is enough: it keeps the CPU
/// figure alive.
class QuietTelemetry {
  /// About 6 s: a peak mark is held for 1.5 s and falls 66 dB at 20 dB/s.
  static const settle = 360;
  static const every = 30;

  /// The least level a meter shows.
  static final double _floor = math.pow(10, MeterScale.floorDb / 20).toDouble();

  TelemetryFrame? _last;
  int _still = 0;

  bool passes(TelemetryFrame f) {
    final last = _last;
    _last = f;
    if (last == null ||
        !_atRest(f) ||
        f.positionTicks != last.positionTicks ||
        f.takesReady != last.takesReady ||
        f.deviceError != last.deviceError) {
      _still = 0;
      return true;
    }
    _still++;
    return _still <= settle || _still % every == 0;
  }

  static bool _atRest(TelemetryFrame f) =>
      !f.playing &&
      !f.countIn &&
      !f.recording &&
      f.voices == 0 &&
      f.previewPosition < 0 &&
      _silent(f.meters) &&
      _silent(f.inputPeaks);

  static bool _silent(Float32List levels) {
    for (final v in levels) {
      if (v > _floor) return false;
    }
    return true;
  }
}
