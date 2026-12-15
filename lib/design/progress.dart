import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';

/// Progress as a row of LEDs: the lit part is [value] (0–1); with no value
/// a short run of LEDs steps along instead. Always left to right, like the
/// meters.
class Mm6LedProgress extends StatefulWidget {
  const Mm6LedProgress({super.key, this.value, this.height = 6, this.semanticLabel});

  /// Null = how far it is is not known.
  final double? value;
  final double height;
  final String? semanticLabel;

  @override
  State<Mm6LedProgress> createState() => _Mm6LedProgressState();
}

class _Mm6LedProgressState extends State<Mm6LedProgress> with SingleTickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(Mm6LedProgress old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.value == null) {
      if (!_run.isAnimating) _run.repeat();
    } else {
      _run.stop();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = widget.value;
    return Semantics(
      label: widget.semanticLabel,
      value: v == null ? null : '${(v.clamp(0.0, 1.0) * 100).round()}%',
      child: RepaintBoundary(
        child: SizedBox(
          height: widget.height,
          width: double.infinity,
          child: CustomPaint(
            painter: LedProgressPainter(value: v, run: v == null ? _run : null, on: c.accent, off: c.meterOff),
          ),
        ),
      ),
    );
  }
}

class LedProgressPainter extends CustomPainter {
  LedProgressPainter({required this.value, required this.run, required this.on, required this.off})
    : super(repaint: run);

  final double? value;
  final Animation<double>? run;
  final Color on;
  final Color off;

  static const double _led = 6;
  static const double _gap = 2;

  /// LEDs in the moving run.
  static const int _runLength = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final n = math.max(1, ((size.width + _gap) / (_led + _gap)).floor());
    final width = (size.width + _gap) / n - _gap;
    final v = value;
    final int from;
    final int to;
    if (v != null) {
      from = 0;
      to = (v.clamp(0.0, 1.0) * n).round();
    } else {
      // Steps from just before the first LED to just past the last.
      final at = ((run?.value ?? 0) * (n + _runLength)).floor();
      from = at - _runLength;
      to = at;
    }
    final paint = Paint();
    for (var i = 0; i < n; i++) {
      paint.color = i >= from && i < to ? on : off;
      canvas.drawRect(Rect.fromLTWH(i * (width + _gap), 0, width, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(LedProgressPainter old) => old.value != value || old.run != run || old.on != on || old.off != off;
}
