import 'package:flutter/widgets.dart';

import 'icons.g.dart';

export 'icons.g.dart';

/// Draws one of our own icons in [color].
class Mm6Icon extends StatelessWidget {
  const Mm6Icon(this.icon, {super.key, this.size = 20, this.color, this.mirrorInRtl = false});

  final Mm6Icons icon;
  final double size;
  final Color? color;

  /// Directional icons (chevrons, undo) flip in RTL shells.
  final bool mirrorInRtl;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: IconPainter(
      icon,
      color ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFF000000),
      flip: mirrorInRtl && Directionality.of(context) == TextDirection.rtl,
    ),
  );
}

class IconPainter extends CustomPainter {
  const IconPainter(this.icon, this.color, {this.flip = false});

  final Mm6Icons icon;
  final Color color;
  final bool flip;

  /// The icons are drawn on a grid of this size, with lines this wide.
  static const double grid = 20;
  static const double line = 1.5;

  /// What has been drawn before. The same path again costs much less than
  /// an equal one: it has been prepared already.
  static final Map<Mm6Icons, ({Path? fill, Path? stroke})> _paths = {};

  static Path? _path(List<double> parts) {
    if (parts.isEmpty) return null;
    final path = Path();
    for (var i = 0; i < parts.length;) {
      switch (parts[i].toInt()) {
        case 0:
          path.moveTo(parts[i + 1], parts[i + 2]);
          i += 3;
        case 1:
          path.lineTo(parts[i + 1], parts[i + 2]);
          i += 3;
        case 2:
          path.cubicTo(parts[i + 1], parts[i + 2], parts[i + 3], parts[i + 4], parts[i + 5], parts[i + 6]);
          i += 7;
        default:
          path.close();
          i += 1;
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / grid;
    if (scale <= 0) return;
    final paths = _paths[icon] ??= (fill: _path(icon.fill), stroke: _path(icon.stroke));
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(flip ? -scale : scale, scale)
      ..translate(-grid / 2, -grid / 2);
    if (paths.fill case final p?) canvas.drawPath(p, Paint()..color = color);
    if (paths.stroke case final p?) {
      canvas.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = line,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(IconPainter old) => old.icon != icon || old.color != color || old.flip != flip;
}
