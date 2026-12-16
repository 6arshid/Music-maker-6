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
      painter: _GrainPainter(
        _GrainTile.of(c.bg, c.isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000), c.noiseOpacity),
      ),
      child: child,
    );
  }
}

/// The background with its grain in one small picture, made once for each
/// theme and repeated over the window: it lies below everything, so it is
/// part of every frame.
abstract final class _GrainTile {
  static const _size = 96;
  static final Map<(Color, Color, double), ui.ImageShader> _tiles = {};

  static ui.ImageShader of(Color bg, Color ink, double opacity) => _tiles.putIfAbsent((bg, ink, opacity), () {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..drawColor(bg, BlendMode.src);
    // The same grain every time.
    final rnd = math.Random(6);
    final p = Paint();
    for (var y = 0; y < _size; y++) {
      for (var x = 0; x < _size; x++) {
        final v = rnd.nextDouble();
        if (v < 0.5) continue;
        p.color = ink.withValues(alpha: v * opacity);
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1), p);
      }
    }
    final tile = rec.endRecording().toImageSync(_size, _size);
    return ui.ImageShader(tile, TileMode.repeated, TileMode.repeated, Matrix4.identity().storage);
  });
}

class _GrainPainter extends CustomPainter {
  _GrainPainter(this.tile);
  final ui.ImageShader tile;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = tile
      ..blendMode = BlendMode.src,
  );

  @override
  bool shouldRepaint(_GrainPainter old) => !identical(old.tile, tile);
}
