import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';

/// One channel of meter data in dBFS.
@immutable
class MeterReading {
  const MeterReading({
    this.peakDb = MeterScale.floorDb,
    this.rmsDb = MeterScale.floorDb,
    this.holdDb = MeterScale.floorDb,
  });

  final double peakDb;
  final double rmsDb;

  /// Peak-hold marker (decays slowly, set by the engine telemetry).
  final double holdDb;

  static const silent = MeterReading();
}

abstract final class MeterScale {
  static const double floorDb = -60;
  static const double ceilDb = 6;
  static const double amberDb = -12;
  static const double redDb = -3;

  /// Non-linear mapping that gives the top 24 dB more room, like console
  /// meters do.
  static double position(double db) {
    final d = db.clamp(floorDb, ceilDb);
    if (d >= -24) return 0.4 + 0.6 * (d + 24) / (ceilDb + 24);
    return 0.4 * (d - floorDb) / (-24 - floorDb);
  }

  static double dbFromLinear(double amp) => amp <= 1e-6 ? floorDb : 20 * math.log(amp) / math.ln10;
}

/// Segmented LED meter. Peak lights segments dimly, RMS brightly; the
/// peak-hold segment stays lit on its own.
class LedMeter extends StatelessWidget {
  const LedMeter({
    super.key,
    required this.channels,
    this.segments = 28,
    this.width = 12,
    this.height = 140,
    this.gap = 1,
  });

  /// One reading per channel (1 = mono, 2 = stereo).
  final List<MeterReading> channels;
  final int segments;
  final double width;
  final double height;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(width, height),
        painter: LedMeterPainter(
          channels: channels,
          segments: segments,
          gap: gap,
          low: c.meterLow,
          mid: c.meterMid,
          high: c.meterHigh,
          off: c.meterOff,
        ),
      ),
    );
  }
}

/// An [LedMeter] fed at telemetry rate: it repaints when [repaint] fires
/// and reads its values at paint time, so its parent does not rebuild.
class LiveLedMeter extends StatelessWidget {
  const LiveLedMeter({
    super.key,
    required this.repaint,
    required this.read,
    this.segments = 28,
    this.width = 12,
    this.height = 140,
    this.gap = 1,
  });

  final Listenable repaint;
  final List<MeterReading> Function() read;
  final int segments;
  final double width;
  final double height;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(width, height),
        painter: _LiveLedPainter(
          repaint: repaint,
          read: read,
          segments: segments,
          gap: gap,
          low: c.meterLow,
          mid: c.meterMid,
          high: c.meterHigh,
          off: c.meterOff,
        ),
      ),
    );
  }
}

class _LiveLedPainter extends CustomPainter {
  _LiveLedPainter({
    required Listenable repaint,
    required this.read,
    required this.segments,
    required this.gap,
    required this.low,
    required this.mid,
    required this.high,
    required this.off,
  }) : super(repaint: repaint);

  final List<MeterReading> Function() read;
  final int segments;
  final double gap;
  final Color low, mid, high, off;

  @override
  void paint(Canvas canvas, Size size) => LedMeterPainter(
    channels: read(),
    segments: segments,
    gap: gap,
    low: low,
    mid: mid,
    high: high,
    off: off,
  ).paint(canvas, size);

  @override
  bool shouldRepaint(_LiveLedPainter old) =>
      old.segments != segments || old.off != off || old.low != low || old.read != read;
}

class LedMeterPainter extends CustomPainter {
  LedMeterPainter({
    required this.channels,
    required this.segments,
    required this.gap,
    required this.low,
    required this.mid,
    required this.high,
    required this.off,
  });

  final List<MeterReading> channels;
  final int segments;
  final double gap;
  final Color low, mid, high, off;

  Color _zone(double segTopPos) {
    if (segTopPos > MeterScale.position(MeterScale.redDb)) return high;
    if (segTopPos > MeterScale.position(MeterScale.amberDb)) return mid;
    return low;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = channels.length;
    if (n == 0) return;
    final colW = (size.width - gap * (n - 1)) / n;
    final segH = (size.height - gap * (segments - 1)) / segments;
    final paint = Paint();
    for (var ch = 0; ch < n; ch++) {
      final r = channels[ch];
      final peak = MeterScale.position(r.peakDb);
      final rms = MeterScale.position(r.rmsDb);
      final hold = MeterScale.position(r.holdDb);
      final holdSeg = r.holdDb <= MeterScale.floorDb ? -1 : (hold * segments).ceil() - 1;
      final x = ch * (colW + gap);
      for (var i = 0; i < segments; i++) {
        final segBottom = i / segments;
        final segTop = (i + 1) / segments;
        final zone = _zone(segTop);
        Color color;
        if (rms > segBottom) {
          color = zone;
        } else if (peak > segBottom) {
          color = zone.withValues(alpha: 0.55);
        } else if (i == holdSeg) {
          color = zone;
        } else {
          color = off;
        }
        final y = size.height - (i + 1) * segH - i * gap;
        canvas.drawRect(Rect.fromLTWH(x, y, colW, segH), paint..color = color);
      }
    }
  }

  @override
  bool shouldRepaint(LedMeterPainter old) {
    if (old.channels.length != channels.length || old.off != off || old.low != low) return true;
    for (var i = 0; i < channels.length; i++) {
      final a = old.channels[i], b = channels[i];
      if (a.peakDb != b.peakDb || a.rmsDb != b.rmsDb || a.holdDb != b.holdDb) return true;
    }
    return false;
  }
}
