import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../design/meter.dart';
import '../../engine/engine_api.dart';
import '../../model/eq_response.dart';
import '../../model/mixer.dart';

// ---- live data ------------------------------------------------------------------

/// What an editor reads from its running effect.
class FxLive extends ChangeNotifier {
  FxLive(this.engine, this.insert, this.effectId);

  final EngineApi engine;
  int insert;
  final int effectId;

  Float32List readouts = Float32List(8);
  Float32List scope = Float32List(0);

  /// dB at log-spaced points (20 Hz–20 kHz), null until the first frame.
  Float32List? spectrum;
  int sampleRate = 48000;
  PitchDto pitch = const PitchDto(hz: 0, clarity: 0, level: 0);
  bool _spectrumBusy = false;
  bool _pitchBusy = false;
  bool _disposed = false;

  double readout(int i) => i < readouts.length && readouts[i].isFinite ? readouts[i] : 0;

  void pollReadouts() {
    readouts = engine.fxReadouts(insert, effectId);
    _changed();
  }

  void pollScope(int frames) {
    scope = engine.fxScope(insert, effectId, frames);
    _changed();
  }

  void pollSpectrum({int fftSize = 8192, int points = 256, int channel = 0}) {
    if (_spectrumBusy) return;
    _spectrumBusy = true;
    unawaited(
      engine.fxSpectrum(insert, effectId, fftSize: fftSize, points: points, channel: channel).then((d) {
        _spectrumBusy = false;
        spectrum = d.db;
        sampleRate = d.sampleRate;
        _changed();
      }, onError: (Object _) => _spectrumBusy = false),
    );
  }

  void pollPitch() {
    if (_pitchBusy) return;
    _pitchBusy = true;
    unawaited(
      engine.fxPitch(insert, effectId).then((p) {
        _pitchBusy = false;
        pitch = p;
        _changed();
      }, onError: (Object _) => _pitchBusy = false),
    );
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Runs [poll] about [fps] times a second while it is shown and rebuilds
/// nothing: displays listen to the [FxLive] it provides.
class FxLiveHost extends ConsumerStatefulWidget {
  const FxLiveHost({
    super.key,
    required this.insert,
    required this.effectId,
    required this.poll,
    required this.builder,
    this.fps = 30,
  });

  final int insert;
  final int effectId;
  final void Function(FxLive live) poll;
  final Widget Function(BuildContext context, FxLive live) builder;
  final double fps;

  @override
  ConsumerState<FxLiveHost> createState() => _FxLiveHostState();
}

class _FxLiveHostState extends ConsumerState<FxLiveHost> with SingleTickerProviderStateMixin {
  late final FxLive _live = FxLive(ref.read(engineApiProvider), widget.insert, widget.effectId);
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((t) {
      if (_last != Duration.zero && (t - _last).inMicroseconds < 1e6 / widget.fps) return;
      _last = t;
      widget.poll(_live);
    })..start();
  }

  @override
  void didUpdateWidget(FxLiveHost old) {
    super.didUpdateWidget(old);
    _live.insert = widget.insert;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _live.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _live);
}

// ---- frequency axis -----------------------------------------------------------

const double fxMinHz = 20;
const double fxMaxHz = 20000;

double hzToX(double hz, double width) => width * math.log(hz / fxMinHz) / math.log(fxMaxHz / fxMinHz);

double xToHz(double x, double width) => fxMinHz * math.pow(fxMaxHz / fxMinHz, (x / width).clamp(0.0, 1.0));

/// Frequency of point [j] of [points] log-spaced analysis points (the
/// engine's `analysis::point_hz`).
double pointHz(int j, int points) => fxMinHz * math.pow(fxMaxHz / fxMinHz, j / math.max(1, points - 1));

const _gridHz = [20.0, 50.0, 100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0, 20000.0];

String _hzLabel(double hz) => hz >= 1000 ? '${(hz / 1000).round()}k' : '${hz.round()}';

/// Colours a display painter needs, from the theme.
class FxDisplayColors {
  FxDisplayColors.of(BuildContext context)
    : bg = context.colors.bg,
      grid = context.colors.hairline,
      label = context.colors.text3,
      curve = context.colors.accent,
      text = context.colors.text2,
      fill = context.colors.text3.withValues(alpha: 0.16),
      peak = context.colors.text2,
      gr = context.colors.accent,
      off = context.colors.meterOff,
      low = context.colors.meterLow,
      mid = context.colors.meterMid,
      high = context.colors.meterHigh,
      palette = context.colors.palette,
      labelStyle = context.type.mono(9).copyWith(color: context.colors.text3);

  final Color bg, grid, label, curve, text, fill, peak, gr, off, low, mid, high;
  final List<Color> palette;
  final TextStyle labelStyle;
}

void _label(Canvas canvas, String text, Offset at, TextStyle style, {bool alignRight = false, bool above = false}) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  var o = at;
  if (alignRight) o = o.translate(-tp.width, 0);
  if (above) o = o.translate(0, -tp.height);
  tp.paint(canvas, o);
}

void _frequencyGrid(Canvas canvas, Size size, FxDisplayColors c, String Function(String) digits) {
  final p = Paint()
    ..color = c.grid
    ..strokeWidth = 1;
  for (final hz in _gridHz) {
    final x = hzToX(hz, size.width).roundToDouble() + 0.5;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    if (hz > 20 && hz < 20000) _label(canvas, digits(_hzLabel(hz)), Offset(x + 2, size.height - 12), c.labelStyle);
  }
}

// ---- EQ -------------------------------------------------------------------------

/// Contour's response: grid, the live spectrum behind, each band's curve,
/// the summed curve and the band handles.
class EqCurvePainter extends CustomPainter {
  EqCurvePainter({
    required this.response,
    required this.fx,
    required this.selectedBand,
    required this.colors,
    required this.digits,
    this.live,
  }) : super(repaint: live);

  final ContourResponse response;
  final EffectSlot fx;
  final int selectedBand;
  final FxDisplayColors colors;
  final String Function(String) digits;
  final FxLive? live;

  static const double rangeDb = 24;

  static double dbToY(double db, double h) => h / 2 - (db / rangeDb) * (h / 2 - 8);

  static double yToDb(double y, double h) => ((h / 2 - y) / (h / 2 - 8)) * rangeDb;

  /// Where band [b]'s handle sits.
  static Offset handle(EffectSlot fx, ContourResponse r, int b, Size size) {
    final f = fx.v(ContourP.band(b, ContourP.freq));
    final type = fx.i(ContourP.band(b, ContourP.type));
    final db = contourUsesGain(type) ? fx.v(ContourP.band(b, ContourP.gain)) : 0.0;
    return Offset(hzToX(f, size.width), dbToY(db, size.height));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);
    _frequencyGrid(canvas, size, c, digits);
    final gp = Paint()
      ..color = c.grid
      ..strokeWidth = 1;
    for (var db = -18; db <= 18; db += 6) {
      final y = dbToY(db.toDouble(), size.height).roundToDouble() + 0.5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), db == 0 ? (Paint()..color = c.label) : gp);
      if (db != 0) _label(canvas, digits(db > 0 ? '+$db' : '$db'), Offset(3, y + 1), c.labelStyle);
    }

    // Spectrum after the EQ, scaled into the lower part (−90..0 dBFS).
    final spec = live?.spectrum;
    if (spec != null && spec.isNotEmpty) {
      final path = Path()..moveTo(0, size.height);
      for (var j = 0; j < spec.length; j++) {
        final x = hzToX(pointHz(j, spec.length), size.width);
        final norm = ((spec[j] + 90) / 90).clamp(0.0, 1.0);
        path.lineTo(x, size.height - norm * size.height * 0.8);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = c.fill);
    }

    // Band curves, then the sum.
    final steps = size.width.clamp(64, 900).toInt();
    for (var b = 0; b < ContourP.bands; b++) {
      if (response.bands[b].isEmpty) continue;
      final color = c.palette[b % c.palette.length];
      final path = Path();
      for (var i = 0; i <= steps; i++) {
        final x = size.width * i / steps;
        final y = dbToY(response.bandDb(b, xToHz(x, size.width)).clamp(-60.0, 60.0), size.height);
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = b == selectedBand ? 1.25 : 1
          ..color = color.withValues(alpha: b == selectedBand ? 0.9 : 0.45),
      );
    }
    final total = Path();
    for (var i = 0; i <= steps; i++) {
      final x = size.width * i / steps;
      final y = dbToY(response.totalDb(xToHz(x, size.width)).clamp(-60.0, 60.0), size.height);
      i == 0 ? total.moveTo(x, y) : total.lineTo(x, y);
    }
    canvas.drawPath(
      total,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = c.curve,
    );

    // Handles: numbered squares, filled when the band is on.
    for (var b = 0; b < ContourP.bands; b++) {
      final on = fx.on(ContourP.band(b, ContourP.on));
      final o = handle(fx, response, b, size);
      final color = c.palette[b % c.palette.length];
      final r = Rect.fromCenter(center: o, width: 14, height: 14);
      canvas.drawRect(r, Paint()..color = on ? color : c.bg);
      canvas.drawRect(
        r.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = b == selectedBand ? 2 : 1
          ..color = b == selectedBand ? c.text : (on ? color : c.label),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: digits('${b + 1}'),
          style: c.labelStyle.copyWith(color: on ? c.bg : c.label, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, o - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(EqCurvePainter old) =>
      old.fx != fx || old.selectedBand != selectedBand || old.colors.curve != colors.curve || old.live != live;
}

// ---- dynamics -------------------------------------------------------------------

/// Gain change (dB ≤ 0) of the compressor's static curve: the engine's
/// `compress_db` (soft knee).
double compressDb(double x, double threshold, double ratio, double knee) {
  final slope = 1 / math.max(ratio, 1) - 1;
  final over = x - threshold;
  if (knee > 0 && 2 * over.abs() <= knee) {
    final t = over + knee * 0.5;
    return slope * t * t / (2 * knee);
  }
  return over > 0 ? slope * over : 0;
}

/// Input → output level graph for compressors and gates, with a dot at
/// the current input level.
class TransferPainter extends CustomPainter {
  TransferPainter({
    required this.curve,
    required this.threshold,
    required this.colors,
    required this.digits,
    this.live,
    this.inputReadout = 1,
    this.floorDb = -60,
  }) : super(repaint: live);

  /// Output dB for an input dB.
  final double Function(double inDb) curve;
  final double threshold;
  final FxDisplayColors colors;
  final String Function(String) digits;
  final FxLive? live;

  /// Index of the input-level readout.
  final int inputReadout;
  final double floorDb;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);
    double x(double db) => size.width * ((db - floorDb) / -floorDb).clamp(0.0, 1.0);
    double y(double db) => size.height * (1 - ((db - floorDb) / -floorDb).clamp(0.0, 1.0));
    final gp = Paint()
      ..color = c.grid
      ..strokeWidth = 1;
    for (var db = floorDb; db <= 0; db += 12) {
      canvas.drawLine(Offset(x(db), 0), Offset(x(db), size.height), gp);
      canvas.drawLine(Offset(0, y(db)), Offset(size.width, y(db)), gp);
      if (db < 0) _label(canvas, digits('${db.round()}'), Offset(x(db) + 2, size.height - 12), c.labelStyle);
    }
    // Unity diagonal and threshold.
    canvas.drawLine(Offset(x(floorDb), y(floorDb)), Offset(x(0), y(0)), gp);
    canvas.drawLine(
      Offset(x(threshold), 0),
      Offset(x(threshold), size.height),
      Paint()
        ..color = c.label
        ..strokeWidth = 1,
    );
    final path = Path();
    const n = 120;
    for (var i = 0; i <= n; i++) {
      final inDb = floorDb + (-floorDb) * i / n;
      final o = Offset(x(inDb), y(curve(inDb)));
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = c.curve,
    );
    final l = live;
    if (l != null) {
      final inDb = l.readout(inputReadout);
      if (inDb > floorDb) {
        canvas.drawCircle(Offset(x(inDb), y(curve(inDb))), 4, Paint()..color = c.text);
      }
    }
  }

  @override
  bool shouldRepaint(TransferPainter old) =>
      old.threshold != threshold || old.curve != curve || old.live != live || old.colors.curve != colors.curve;
}

/// Vertical gain-reduction meter: the bar grows down from 0 dB.
class GrMeter extends StatelessWidget {
  const GrMeter({super.key, required this.live, this.readout = 0, this.rangeDb = 24, this.width = 18});

  final FxLive live;
  final int readout;
  final double rangeDb;
  final double width;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(width, double.infinity),
      painter: _GrPainter(live: live, readout: readout, rangeDb: rangeDb, colors: FxDisplayColors.of(context)),
    ),
  );
}

class _GrPainter extends CustomPainter {
  _GrPainter({required this.live, required this.readout, required this.rangeDb, required this.colors})
    : super(repaint: live);

  final FxLive live;
  final int readout;
  final double rangeDb;
  final FxDisplayColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.off);
    final gr = live.readout(readout).clamp(0.0, rangeDb);
    final h = size.height * gr / rangeDb;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, h), Paint()..color = c.gr);
    final tp = Paint()
      ..color = c.bg
      ..strokeWidth = 1;
    for (var db = 3.0; db < rangeDb; db += 3) {
      final y = (size.height * db / rangeDb).roundToDouble() + 0.5;
      canvas.drawLine(Offset(0, y), Offset(db % 6 == 0 ? size.width : size.width / 2, y), tp);
    }
  }

  @override
  bool shouldRepaint(_GrPainter old) => old.live != live || old.readout != readout || old.rangeDb != rangeDb;
}

/// Vertical level bar for a dB readout (input, output, key level).
class LevelBar extends StatelessWidget {
  const LevelBar({super.key, required this.live, required this.readout, this.width = 10});

  final FxLive live;
  final int readout;
  final double width;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(width, double.infinity),
      painter: _LevelPainter(live: live, readout: readout, colors: FxDisplayColors.of(context)),
    ),
  );
}

class _LevelPainter extends CustomPainter {
  _LevelPainter({required this.live, required this.readout, required this.colors}) : super(repaint: live);

  final FxLive live;
  final int readout;
  final FxDisplayColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.off);
    final db = live.readout(readout);
    final pos = MeterScale.position(db);
    final top = size.height * (1 - pos);
    final color = db > MeterScale.redDb ? c.high : (db > MeterScale.amberDb ? c.mid : c.low);
    canvas.drawRect(Rect.fromLTRB(0, top, size.width, size.height), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LevelPainter old) => old.live != live || old.readout != readout;
}

/// Tide's tempo curve over one division.
class PumpPainter extends CustomPainter {
  PumpPainter({required this.depth, required this.shape, required this.colors});

  final double depth;
  final double shape;
  final FxDisplayColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);
    final power = 0.4 + shape * 5;
    final path = Path();
    const n = 96;
    // Two divisions so the repeat reads as a pump.
    for (var i = 0; i <= n; i++) {
      final t = (i / n * 2) % 1.0;
      final red = depth * math.pow(math.max(0.0, 1 - t), power);
      final x = size.width * i / n;
      final y = size.height * (red / 60).clamp(0.0, 1.0) * 0.9 + 4;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawLine(Offset(size.width / 2, 0), Offset(size.width / 2, size.height), Paint()..color = c.grid);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = c.curve,
    );
  }

  @override
  bool shouldRepaint(PumpPainter old) => old.depth != depth || old.shape != shape || old.colors.curve != colors.curve;
}

// ---- analyzers --------------------------------------------------------------------

/// Prism's spectrum: smoothed curve, optional peak hold, tilt and floor.
class SpectrumPainter extends CustomPainter {
  SpectrumPainter({
    required this.live,
    required this.colors,
    required this.digits,
    required this.slope,
    required this.floorDb,
    required this.hold,
    required this.state,
  }) : super(repaint: live);

  final FxLive live;
  final FxDisplayColors colors;
  final String Function(String) digits;

  /// dB per octave tilt around 1 kHz (pink noise reads flat at 3).
  final double slope;
  final double floorDb;
  final bool hold;

  /// Smoothing / hold memory kept by the editor between frames.
  final SpectrumState state;

  static const double topDb = 6;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);
    _frequencyGrid(canvas, size, c, digits);
    double y(double db) => size.height * (1 - ((db - floorDb) / (topDb - floorDb)).clamp(0.0, 1.0));
    final gp = Paint()
      ..color = c.grid
      ..strokeWidth = 1;
    for (var db = 0.0; db > floorDb; db -= 12) {
      final yy = y(db).roundToDouble() + 0.5;
      canvas.drawLine(Offset(0, yy), Offset(size.width, yy), gp);
      _label(canvas, digits('${db.round()}'), Offset(3, yy + 1), c.labelStyle);
    }
    final spec = live.spectrum;
    if (spec == null || spec.isEmpty) return;
    state.feed(spec, slope);
    final path = Path()..moveTo(0, size.height);
    for (var j = 0; j < state.smooth.length; j++) {
      path.lineTo(hzToX(pointHz(j, state.smooth.length), size.width), y(state.smooth[j]));
    }
    path
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = c.curve.withValues(alpha: 0.22));
    final line = Path();
    for (var j = 0; j < state.smooth.length; j++) {
      final o = Offset(hzToX(pointHz(j, state.smooth.length), size.width), y(state.smooth[j]));
      j == 0 ? line.moveTo(o.dx, o.dy) : line.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = c.curve,
    );
    if (hold) {
      final peak = Path();
      for (var j = 0; j < state.peak.length; j++) {
        final o = Offset(hzToX(pointHz(j, state.peak.length), size.width), y(state.peak[j]));
        j == 0 ? peak.moveTo(o.dx, o.dy) : peak.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(
        peak,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = c.peak,
      );
    }
  }

  @override
  bool shouldRepaint(SpectrumPainter old) =>
      old.slope != slope || old.floorDb != floorDb || old.hold != hold || old.live != live;
}

/// Ballistics of the analyzer display: fast rise, 30 dB/s fall, and a
/// peak line that holds 2 s.
class SpectrumState {
  Float32List smooth = Float32List(0);
  Float32List peak = Float32List(0);
  Float32List _peakAge = Float32List(0);
  final _clock = Stopwatch()..start();
  Duration _last = Duration.zero;
  Float32List? _fed;

  void feed(Float32List db, double slope) {
    if (identical(db, _fed)) return;
    _fed = db;
    final now = _clock.elapsed;
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, 0.25);
    _last = now;
    if (smooth.length != db.length) {
      smooth = Float32List(db.length)..fillRange(0, db.length, -160);
      peak = Float32List(db.length)..fillRange(0, db.length, -160);
      _peakAge = Float32List(db.length);
    }
    for (var j = 0; j < db.length; j++) {
      final hz = pointHz(j, db.length);
      final v = db[j] + slope * math.log(hz / 1000) / math.ln2;
      smooth[j] = v >= smooth[j] ? v : math.max(v, smooth[j] - 30 * dt);
      if (v >= peak[j]) {
        peak[j] = v;
        _peakAge[j] = 0;
      } else {
        _peakAge[j] += dt;
        if (_peakAge[j] > 2) peak[j] = math.max(v, peak[j] - 12 * dt);
      }
    }
  }
}

/// Trace: waveform (left and right) or vectorscope.
class ScopePainter extends CustomPainter {
  ScopePainter({
    required this.live,
    required this.colors,
    required this.frames,
    required this.gainDb,
    required this.vector,
    required this.trigger,
  }) : super(repaint: live);

  final FxLive live;
  final FxDisplayColors colors;

  /// Frames shown (the window).
  final int frames;
  final double gainDb;
  final bool vector;
  final bool trigger;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);
    final gp = Paint()
      ..color = c.grid
      ..strokeWidth = 1;
    final data = live.scope;
    final g = math.pow(10, gainDb / 20).toDouble();
    if (vector) {
      final cx = size.width / 2, cy = size.height / 2;
      final r = math.min(cx, cy) - 4;
      canvas.drawLine(Offset(cx, cy - r), Offset(cx, cy + r), gp);
      canvas.drawLine(Offset(cx - r, cy), Offset(cx + r, cy), gp);
      canvas.drawLine(Offset(cx - r * 0.7, cy - r * 0.7), Offset(cx + r * 0.7, cy + r * 0.7), gp);
      canvas.drawLine(Offset(cx - r * 0.7, cy + r * 0.7), Offset(cx + r * 0.7, cy - r * 0.7), gp);
      final n = data.length ~/ 2;
      if (n < 2) return;
      final start = math.max(0, n - frames);
      final pts = <Offset>[];
      for (var i = start; i < n; i++) {
        final l = data[i * 2] * g, rr = data[i * 2 + 1] * g;
        final sx = (rr - l) * math.sqrt1_2;
        final my = (l + rr) * math.sqrt1_2;
        pts.add(Offset(cx + sx.clamp(-1.0, 1.0) * r, cy - my.clamp(-1.0, 1.0) * r));
      }
      canvas.drawPoints(
        PointMode.polygon,
        pts,
        Paint()
          ..color = c.curve.withValues(alpha: 0.7)
          ..strokeWidth = 1,
      );
      return;
    }
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), gp);
    final n = data.length ~/ 2;
    if (n < 2) return;
    // Trigger on a rising zero crossing of the mid signal in the older
    // half, so the trace stands still on periodic sounds.
    var start = math.max(0, n - frames);
    if (trigger && n >= frames * 2) {
      for (var i = n - frames * 2; i < n - frames; i++) {
        final a = data[i * 2] + data[i * 2 + 1];
        final b = data[(i + 1) * 2] + data[(i + 1) * 2 + 1];
        if (a <= 0 && b > 0) {
          start = i + 1;
          break;
        }
      }
    }
    final count = math.min(frames, n - start);
    if (count < 2) return;
    for (final (ch, color) in [(1, c.text), (0, c.curve)]) {
      final path = Path();
      for (var k = 0; k < count; k++) {
        final v = (data[(start + k) * 2 + ch] * g).clamp(-1.0, 1.0);
        final x = size.width * k / (count - 1);
        final y = size.height / 2 * (1 - v * 0.95);
        k == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(ScopePainter old) =>
      old.frames != frames ||
      old.gainDb != gainDb ||
      old.vector != vector ||
      old.trigger != trigger ||
      old.live != live;
}

const _noteNames = ['C', 'C♯', 'D', 'D♯', 'E', 'F', 'F♯', 'G', 'G♯', 'A', 'A♯', 'B'];

/// Nearest note, octave and deviation in cents of [hz] against [a4].
({String name, int octave, double cents}) noteOf(double hz, double a4) {
  final midi = 69 + 12 * math.log(hz / a4) / math.ln2;
  final n = midi.round();
  return (name: _noteNames[n % 12], octave: n ~/ 12 - 1, cents: (midi - n) * 100);
}

/// Fork's needle: −50..+50 cents arc.
class TunerPainter extends CustomPainter {
  TunerPainter({required this.cents, required this.active, required this.colors});

  /// null = no pitch.
  final double? cents;
  final bool active;
  final FxDisplayColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final center = Offset(size.width / 2, size.height - 6);
    final r = math.min(size.width / 2 - 8, size.height - 14);
    const sweep = math.pi * 0.7;
    const start = -math.pi / 2 - sweep / 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = c.grid,
    );
    for (var k = -5; k <= 5; k++) {
      final a = -math.pi / 2 + sweep / 2 * k / 5;
      final dir = Offset(math.cos(a), math.sin(a));
      final inner = k == 0 ? r - 14 : (k.isEven ? r - 9 : r - 5);
      canvas.drawLine(
        center + dir * inner,
        center + dir * r,
        Paint()
          ..color = k == 0 ? c.text : c.label
          ..strokeWidth = k == 0 ? 2 : 1,
      );
    }
    final cv = cents;
    if (cv == null) return;
    final a = -math.pi / 2 + sweep / 2 * (cv / 50).clamp(-1.0, 1.0);
    final dir = Offset(math.cos(a), math.sin(a));
    final inTune = cv.abs() < 3;
    canvas.drawLine(
      center,
      center + dir * (r - 2),
      Paint()
        ..color = inTune ? c.low : c.curve
        ..strokeWidth = 2,
    );
    canvas.drawCircle(center, 4, Paint()..color = inTune ? c.low : c.curve);
  }

  @override
  bool shouldRepaint(TunerPainter old) =>
      old.cents != cents || old.active != active || old.colors.curve != colors.curve;
}
