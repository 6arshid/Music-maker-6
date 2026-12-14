import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';

/// Very light film grain (2–3 %) behind the whole UI, so flat surfaces read
/// like printed paper / powder-coated metal rather than pure pixels.
class GrainBackground extends StatelessWidget {
  const GrainBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return CustomPaint(
      painter: _GrainPainter(c.bg, c.isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000), c.noiseOpacity),
      child: child,
    );
  }
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.bg, this.ink, this.opacity);

  final Color bg;
  final Color ink;
  final double opacity;

  static ui.Image? _tile;
  static const _size = 96;

  /// One deterministic tile, generated once and repeated with an
  /// ImageShader — cheap to paint at any window size.
  static ui.Image _ensureTile() {
    final existing = _tile;
    if (existing != null) return existing;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    final rnd = math.Random(6);
    final p = Paint();
    for (var y = 0; y < _size; y++) {
      for (var x = 0; x < _size; x++) {
        final v = rnd.nextDouble();
        if (v < 0.5) continue;
        p.color = Color.fromARGB((v * 255).round(), 255, 255, 255);
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1), p);
      }
    }
    return _tile = rec.endRecording().toImageSync(_size, _size);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final tile = _ensureTile();
    final paint = Paint()
      ..shader = ui.ImageShader(tile, TileMode.repeated, TileMode.repeated, Matrix4.identity().storage)
      ..colorFilter = ColorFilter.mode(ink.withValues(alpha: opacity), BlendMode.modulate);
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(_GrainPainter old) => old.bg != bg || old.ink != ink || old.opacity != opacity;
}
