import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';

/// Hand-drawn segment readout for the transport (time, tempo).
///
/// Latin digits use a classic slanted seven-segment layout with unlit
/// "ghost" segments. Persian digits cannot be expressed with seven
/// segments, so they are drawn as bars of the same weight following each
/// digit's real shape (۴ ۵ ۶ …), keeping the hardware feel without
/// mangling the numerals.
class SegmentDisplay extends StatelessWidget {
  const SegmentDisplay(this.text, {super.key, this.digitHeight = 22, this.onColor, this.offColor});

  final String text;
  final double digitHeight;
  final Color? onColor;
  final Color? offColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final layout = SegmentLayout(text, digitHeight);
    return Semantics(
      label: text,
      child: CustomPaint(
        size: layout.size,
        painter: SegmentPainter(layout: layout, on: onColor ?? c.segmentOn, off: offColor ?? c.segmentOff),
      ),
    );
  }
}

class SegmentLayout {
  SegmentLayout(this.text, this.h) {
    var x = 0.0;
    for (final rune in text.runes) {
      final w = _advance(rune);
      positions.add(x);
      x += w;
    }
    width = x > 0 ? x - spacing : 0;
  }

  final String text;
  final double h;
  final List<double> positions = [];
  late final double width;

  double get digitW => h * 0.54;
  double get thickness => h * 0.12;
  double get spacing => h * 0.2;
  static const slant = 0.09; // tan(~5°)

  Size get size => Size(width + h * slant + 1, h);

  double _advance(int rune) {
    if (rune == 0x3A) return h * 0.22 + spacing; // :
    if (rune == 0x2E) return h * 0.16 + spacing; // .
    if (rune == 0x20) return digitW * 0.5 + spacing;
    return digitW + spacing;
  }
}

class SegmentPainter extends CustomPainter {
  SegmentPainter({required this.layout, required this.on, required this.off});

  final SegmentLayout layout;
  final Color on;
  final Color off;

  // Segment bit order: a b c d e f g.
  static const Map<int, int> _latin = {
    0x30: 0x3F, // 0 abcdef
    0x31: 0x06, // 1 bc
    0x32: 0x5B, // 2 abdeg
    0x33: 0x4F, // 3 abcdg
    0x34: 0x66, // 4 bcfg
    0x35: 0x6D, // 5 acdfg
    0x36: 0x7D, // 6 acdefg
    0x37: 0x07, // 7 abc
    0x38: 0x7F, // 8
    0x39: 0x6F, // 9 abcdfg
    0x2D: 0x40, // -
    0x20: 0x00,
  };

  // Persian digit strokes in a unit cell: x 0..1, y 0..2.
  static const Map<int, List<List<Offset>>> _persian = {
    0x06F0: [], // ۰ is a single dot, drawn specially
    0x06F1: [
      [Offset(0.55, 0.05), Offset(0.55, 1.95)],
    ],
    0x06F2: [
      [Offset(0.35, 1.95), Offset(0.35, 0.05)],
      [Offset(0.35, 0.62), Offset(0.92, 0.62), Offset(0.92, 0.05)],
    ],
    0x06F3: [
      [Offset(0.18, 1.95), Offset(0.18, 0.05)],
      [Offset(0.18, 0.62), Offset(0.95, 0.62), Offset(0.95, 0.05)],
      [Offset(0.565, 0.62), Offset(0.565, 0.2)],
    ],
    0x06F4: [
      [Offset(0.95, 0.05), Offset(0.25, 0.05), Offset(0.25, 0.5), Offset(0.8, 0.5)],
      [Offset(0.8, 0.5), Offset(0.25, 0.95), Offset(0.6, 1.25), Offset(0.6, 1.95)],
    ],
    0x06F5: [
      [Offset(0.5, 0.5), Offset(0.08, 1.35), Offset(0.5, 1.95), Offset(0.92, 1.35), Offset(0.5, 0.5)],
    ],
    0x06F6: [
      // ∩-shaped hook on top, then the long stroke down to the left.
      [Offset(0.12, 0.6), Offset(0.12, 0.05), Offset(0.88, 0.05), Offset(0.88, 0.5), Offset(0.3, 1.95)],
    ],
    0x06F7: [
      [Offset(0.05, 0.05), Offset(0.5, 1.95), Offset(0.95, 0.05)],
    ],
    0x06F8: [
      [Offset(0.05, 1.95), Offset(0.5, 0.05), Offset(0.95, 1.95)],
    ],
    0x06F9: [
      [Offset(0.85, 0.9), Offset(0.2, 0.9), Offset(0.2, 0.05), Offset(0.85, 0.05), Offset(0.85, 1.95)],
    ],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final h = layout.h;
    final t = layout.thickness;
    final w = layout.digitW;
    final onPaint = Paint()..color = on;
    final offPaint = Paint()..color = off;
    canvas.save();
    // Slant the whole readout like a real LED module.
    canvas.transform(_skewX(-SegmentLayout.slant, h));

    var i = 0;
    for (final rune in layout.text.runes) {
      final x = layout.positions[i++];
      if (rune == 0x3A) {
        final s = t * 1.05;
        final cx = x + h * 0.11 - s / 2;
        canvas.drawRect(Rect.fromLTWH(cx, h * 0.3 - s / 2, s, s), onPaint);
        canvas.drawRect(Rect.fromLTWH(cx, h * 0.7 - s / 2, s, s), onPaint);
        continue;
      }
      if (rune == 0x2E) {
        final s = t * 1.05;
        canvas.drawRect(Rect.fromLTWH(x + h * 0.03, h - s, s, s), onPaint);
        continue;
      }
      final persian = _persian[rune];
      if (persian != null) {
        _drawPersian(canvas, x, w, h, t, rune, persian, onPaint);
        continue;
      }
      final mask = _latin[rune];
      if (mask == null) continue;
      if (rune == 0x20) continue;
      for (var s = 0; s < 7; s++) {
        final lit = (mask >> s) & 1 == 1;
        canvas.drawPath(_segment(s, x, w, h, t), lit ? onPaint : offPaint);
      }
    }
    canvas.restore();
  }

  void _drawPersian(
    Canvas canvas,
    double x,
    double w,
    double h,
    double t,
    int rune,
    List<List<Offset>> strokes,
    Paint on,
  ) {
    final inset = t / 2;
    Offset map(Offset p) => Offset(x + inset + p.dx * (w - t), inset + p.dy / 2 * (h - t));
    if (rune == 0x06F0) {
      // ۰ — a small diamond at mid-height.
      final c = map(const Offset(0.5, 1.0));
      final r = t * 0.95;
      final p = Path()
        ..moveTo(c.dx, c.dy - r)
        ..lineTo(c.dx + r, c.dy)
        ..lineTo(c.dx, c.dy + r)
        ..lineTo(c.dx - r, c.dy)
        ..close();
      canvas.drawPath(p, on);
      return;
    }
    final stroke = Paint()
      ..color = on.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = t
      ..strokeCap = StrokeCap.square
      ..strokeJoin = StrokeJoin.bevel;
    for (final s in strokes) {
      final p = Path()..moveTo(map(s.first).dx, map(s.first).dy);
      for (final pt in s.skip(1)) {
        final m = map(pt);
        p.lineTo(m.dx, m.dy);
      }
      canvas.drawPath(p, stroke);
    }
  }

  /// Hexagonal segment `s` (a..g) of a digit at x.
  Path _segment(int s, double x, double w, double h, double t) {
    final g = t * 0.22; // gap between segments
    final l = x + t / 2, r = x + w - t / 2;
    final top = t / 2, mid = h / 2, bot = h - t / 2;
    Path hor(double y) => Path()
      ..moveTo(l + g, y)
      ..lineTo(l + g + t / 2, y - t / 2)
      ..lineTo(r - g - t / 2, y - t / 2)
      ..lineTo(r - g, y)
      ..lineTo(r - g - t / 2, y + t / 2)
      ..lineTo(l + g + t / 2, y + t / 2)
      ..close();
    Path ver(double cx, double y0, double y1) => Path()
      ..moveTo(cx, y0 + g)
      ..lineTo(cx + t / 2, y0 + g + t / 2)
      ..lineTo(cx + t / 2, y1 - g - t / 2)
      ..lineTo(cx, y1 - g)
      ..lineTo(cx - t / 2, y1 - g - t / 2)
      ..lineTo(cx - t / 2, y0 + g + t / 2)
      ..close();
    return switch (s) {
      0 => hor(top),
      1 => ver(r, top, mid),
      2 => ver(r, mid, bot),
      3 => hor(bot),
      4 => ver(l, mid, bot),
      5 => ver(l, top, mid),
      _ => hor(mid),
    };
  }

  @override
  bool shouldRepaint(SegmentPainter old) =>
      old.layout.text != layout.text || old.layout.h != layout.h || old.on != on || old.off != off;
}

/// Column-major 4×4 horizontal skew anchored at the baseline, so the bottom
/// of the readout stays put: x' = x + k·(y − h).
Float64List _skewX(double k, double h) => Float64List.fromList([
  1, 0, 0, 0, //
  k, 1, 0, 0, //
  0, 0, 1, 0, //
  -k * h, 0, 0, 1, //
]);
