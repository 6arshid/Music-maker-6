import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Collects rectangles and lines and draws them with one canvas operation.
///
/// What changes is paid for by the number of operations, hardly by their
/// size, and grids, meters, waveforms and zoomed out notes are thousands of
/// rectangles (see "Drawing" in docs/ARCHITECTURE.md). Their edges are not
/// smoothed: they lie on whole pixels of the screen. Round shapes and
/// slanted lines are drawn on the canvas itself.
///
/// The shapes lie over each other in the order they are added. [flush]
/// draws them: at the end, and before anything else is drawn on the same
/// canvas. Colors are 32-bit values, see [argb].
class ShapeBatch {
  /// [pixel] is the size of one pixel of the screen, see [pixelOf].
  ShapeBatch(this.canvas, {int shapes = 64, this.pixel = 1})
    : _at = Float32List(shapes * 8),
      _colors = Int32List(shapes * 4),
      _index = Uint16List(shapes * 6);

  final Canvas canvas;
  final double pixel;

  Float32List _at;
  Int32List _colors;
  Uint16List _index;
  int _corners = 0;
  int _indices = 0;

  /// Corners are numbered with 16 bits.
  static const int _most = 65536;

  static final Paint _paint = Paint();

  bool get isEmpty => _corners == 0;

  void _room(int corners, int indices) {
    if (_corners + corners > _most) flush();
    final c = _corners + corners;
    if (c > _colors.length) {
      final n = math.max(c, _colors.length * 2);
      _at = Float32List(n * 2)..setRange(0, _corners * 2, _at);
      _colors = Int32List(n)..setRange(0, _corners, _colors);
    }
    final i = _indices + indices;
    if (i > _index.length) {
      _index = Uint16List(math.max(i, _index.length * 2))..setRange(0, _indices, _index);
    }
  }

  void _corner(double x, double y, int color) {
    final c = _corners++;
    _at[c * 2] = x;
    _at[c * 2 + 1] = y;
    _colors[c] = color;
  }

  void _quad(int a, int b, int c, int d) {
    _index[_indices++] = a;
    _index[_indices++] = b;
    _index[_indices++] = c;
    _index[_indices++] = a;
    _index[_indices++] = c;
    _index[_indices++] = d;
  }

  /// [width] in whole pixels of the screen, at least one, so that all lines
  /// of a grid are equally strong at every scale of the display.
  double lineWidth([double width = 1]) => math.max(1, (width / pixel + 1e-4).floor()) * pixel;

  /// The edge between pixels where a shape beginning at [at] begins on the
  /// screen.
  double snap(double at) => (at / pixel - 0.5 - 1e-4).ceilToDouble() * pixel;

  /// A filled rectangle from its edges. Empty ones are left out.
  void rect(double left, double top, double right, double bottom, int color) {
    if (!(right > left && bottom > top)) return;
    _room(4, 6);
    final c = _corners;
    _corner(left, top, color);
    _corner(right, top, color);
    _corner(right, bottom, color);
    _corner(left, bottom, color);
    _quad(c, c + 1, c + 2, c + 3);
  }

  /// A vertical line with its left edge at [x].
  void vertical(double x, double top, double bottom, int color, {double width = 1}) {
    final left = snap(x);
    rect(left, top, left + lineWidth(width), bottom, color);
  }

  /// A horizontal line with its top edge at [y].
  void horizontal(double left, double right, double y, int color, {double width = 1}) {
    final top = snap(y);
    rect(left, top, right, top + lineWidth(width), color);
  }

  /// The edge of a rectangle, [width] wide and inside it.
  void frame(double left, double top, double right, double bottom, int color, {double width = 1}) {
    if (!(right > left && bottom > top)) return;
    final w = lineWidth(width);
    if (right - left <= w * 2 || bottom - top <= w * 2) return rect(left, top, right, bottom, color);
    _room(8, 24);
    final c = _corners;
    _corner(left, top, color);
    _corner(right, top, color);
    _corner(right, bottom, color);
    _corner(left, bottom, color);
    _corner(left + w, top + w, color);
    _corner(right - w, top + w, color);
    _corner(right - w, bottom - w, color);
    _corner(left + w, bottom - w, color);
    for (var i = 0; i < 4; i++) {
      final n = (i + 1) % 4;
      _quad(c + i, c + n, c + 4 + n, c + 4 + i);
    }
  }

  /// Draws what has been collected.
  void flush() {
    if (_corners == 0) return;
    final shapes = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_at, 0, _corners * 2),
      colors: Int32List.sublistView(_colors, 0, _corners),
      indices: Uint16List.sublistView(_index, 0, _indices),
    );
    canvas.drawVertices(shapes, BlendMode.dst, _paint);
    // The picture keeps what it needs.
    shapes.dispose();
    _corners = 0;
    _indices = 0;
  }
}

/// The size of one pixel of the screen in the units [context] is laid out in.
double pixelOf(BuildContext context) => 1 / MediaQuery.devicePixelRatioOf(context);

/// [color] for a [ShapeBatch], with [opacity] times its own opacity.
int argb(Color color, [double opacity = 1]) {
  final v = color.toARGB32();
  if (opacity == 1) return v;
  return ((color.a * opacity).clamp(0.0, 1.0) * 255).round() << 24 | (v & 0xFFFFFF);
}
