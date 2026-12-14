import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';

/// The Music Maker 6 mark: a "6" whose bowl is a knob — graduated ring,
/// flat body and an accent pointer line. Also the source of the app icon.
class Logo6 extends StatelessWidget {
  const Logo6({super.key, this.size = 28, this.ink, this.accent, this.background});

  final double size;
  final Color? ink;
  final Color? accent;

  /// Optional square plate behind the mark (used for the app icon).
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: 'Music Maker 6',
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: Logo6Painter(ink: ink ?? c.text1, accent: accent ?? c.accent, background: background),
      ),
    );
  }
}

class Logo6Painter extends CustomPainter {
  Logo6Painter({required this.ink, required this.accent, this.background});

  final Color ink;
  final Color accent;
  final Color? background;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    if (background != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.16)),
        Paint()..color = background!,
      );
      canvas.save();
      canvas.translate(s * 0.12, s * 0.12);
      canvas.scale(0.76);
    }
    final stroke = s * 0.11;
    final bowlR = s * 0.285;
    final center = Offset(s * 0.5, s - stroke / 2 - bowlR - s * 0.02);
    final ink = Paint()
      ..color = this.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Stem: sweeps from the top right down into the bowl's left tangent.
    final leftX = center.dx - bowlR;
    final stem = Path()
      ..moveTo(s * 0.80, s * 0.07 + stroke / 2)
      ..cubicTo(s * 0.48, s * 0.03, leftX, s * 0.22, leftX, center.dy);
    canvas.drawPath(stem, ink);

    // Bowl = knob ring.
    canvas.drawCircle(center, bowlR, ink);

    // Graduation dots inside the ring (7:30 → 4:30).
    final tick = Paint()..color = this.ink.withValues(alpha: 0.55);
    final inner = bowlR - stroke / 2 - s * 0.045;
    for (var i = 0; i <= 6; i++) {
      final a = (135 + 270 * i / 6) * math.pi / 180;
      canvas.drawCircle(center + Offset(math.cos(a), math.sin(a)) * inner, s * 0.012, tick);
    }

    // Pointer line, set to "one o'clock".
    const a = -60 * math.pi / 180;
    final dir = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(
      center + dir * (bowlR * 0.12),
      center + dir * (bowlR - stroke / 2 - s * 0.02),
      Paint()
        ..color = accent
        ..strokeWidth = s * 0.075
        ..strokeCap = StrokeCap.butt,
    );
    canvas.drawCircle(center, s * 0.045, Paint()..color = accent);
    if (background != null) canvas.restore();
  }

  @override
  bool shouldRepaint(Logo6Painter old) => old.ink != ink || old.accent != accent || old.background != background;
}
