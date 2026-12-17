import 'package:flutter/widgets.dart';
import 'package:qr/qr.dart';

import '../core/theme/theme.dart';
import 'shape_batch.dart';

/// The squares of the code for [data]. It is read from a screen a hand away,
/// without dirt on it: the lowest correction gives the largest squares.
QrImage qrImage(String data) =>
    QrImage(QrCode(payload: QrPayload.fromString(data), errorCorrectLevel: QrErrorCorrectLevel.low));

/// A QR code. It is dark on light in both themes: many cameras do not read
/// it the other way round.
class Mm6QrCode extends StatefulWidget {
  const Mm6QrCode({super.key, required this.data, required this.semanticLabel, this.size = 208});

  final String data;
  final String semanticLabel;
  final double size;

  @override
  State<Mm6QrCode> createState() => _Mm6QrCodeState();
}

class _Mm6QrCodeState extends State<Mm6QrCode> {
  late QrImage _image = _make();

  QrImage _make() => qrImage(widget.data);

  @override
  void didUpdateWidget(Mm6QrCode old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _image = _make();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.semanticLabel,
    child: ClipRRect(
      borderRadius: Radii.controlBr,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: QrPainter(
            _image,
            dark: Mm6Colors.light.text1,
            light: Mm6Colors.light.surface1,
            pixel: pixelOf(context),
          ),
        ),
      ),
    ),
  );
}

class QrPainter extends CustomPainter {
  const QrPainter(this.image, {required this.dark, required this.light, this.pixel = 1});

  final QrImage image;
  final Color dark;
  final Color light;

  /// The size of a pixel of the screen: the squares end on whole ones, so
  /// that no thin lines show between them.
  final double pixel;

  /// Squares left free around the code; readers need them.
  static const quiet = 4;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = light);
    final n = image.moduleCount;
    final square = (size.width / (n + 2 * quiet) / pixel).floorToDouble() * pixel;
    if (square <= 0) return;
    final start = ((size.width - n * square) / 2 / pixel).roundToDouble() * pixel;
    final path = Path();
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!image.isDark(y, x)) continue;
        // Runs in a row are one piece.
        final from = x;
        while (x + 1 < n && image.isDark(y, x + 1)) {
          x++;
        }
        path.addRect(Rect.fromLTWH(start + from * square, start + y * square, (x - from + 1) * square, square));
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = dark
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(QrPainter old) =>
      old.image != image || old.dark != dark || old.light != light || old.pixel != pixel;
}
