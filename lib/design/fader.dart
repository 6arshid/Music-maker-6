import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'hint.dart';
import 'knob.dart' show ContinuousControl;
import 'shape_batch.dart';
import 'spoken.dart';

/// Vertical channel fader: recessed slot, dB scale ticks, flat cap with a
/// centre line. Same interaction model as the knob.
class Mm6Fader extends StatefulWidget {
  const Mm6Fader({
    super.key,
    required this.value,
    this.onChanged,
    this.onChangeEnd,
    this.defaultValue = 0.8,
    this.height,
    this.width = 28,
    this.label,
    this.valueText,
    this.hint,
    this.automated = false,
  });

  final double value;

  /// An automation lane drives the parameter: a mark above the slot.
  final bool automated;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final double defaultValue;

  /// null = all the room there is.
  final double? height;
  final double width;
  final String? label;
  final String Function(double)? valueText;
  final String? hint;

  @override
  State<Mm6Fader> createState() => _Mm6FaderState();
}

class _Mm6FaderState extends State<Mm6Fader> with ContinuousControl {
  bool _focused = false;
  bool _hover = false;

  @override
  double get value => widget.value;
  @override
  String? get name => widget.label ?? widget.hint;
  @override
  String textOf(double v) => widget.valueText?.call(v) ?? '${(v * 100).round()}%';
  @override
  double get defaultValue => widget.defaultValue;
  @override
  ValueChanged<double>? get onChanged => widget.onChanged;
  @override
  ValueChanged<double>? get onChangeEnd => widget.onChangeEnd;
  @override
  double get dragRange => math.max(20, context.size!.height - 20);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = textOf(widget.value);
    Widget w = SizedBox(
      width: widget.width,
      height: widget.height ?? double.infinity,
      child: CustomPaint(
        painter: _FaderPainter(
          value: widget.value,
          slot: c.bg,
          slotEdge: c.hairline,
          tick: c.text3,
          cap: _hover ? c.surface3 : c.surface2,
          capEdge: _focused ? c.accent : c.hairline,
          capLine: c.accent,
          unity: widget.defaultValue,
          mark: widget.automated ? c.accent : null,
          pixel: pixelOf(context),
        ),
      ),
    );
    // Its lane moves it all the time: nothing around it is drawn again.
    if (widget.automated) w = RepaintBoundary(child: w);
    w = Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      onKeyEvent: key,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Listener(
          onPointerSignal: scroll,
          child: GestureDetector(
            // Screen readers turn it with the actions below.
            excludeFromSemantics: true,
            onVerticalDragStart: dragStart,
            onVerticalDragUpdate: dragUpdate,
            onVerticalDragEnd: dragEnd,
            onDoubleTap: resetToDefault,
            child: w,
          ),
        ),
      ),
    );
    w = SpokenValue(
      label: name,
      value: text,
      hint: widget.hint,
      more: textOf((widget.value + 0.02).clamp(0.0, 1.0)),
      less: textOf((widget.value - 0.02).clamp(0.0, 1.0)),
      onMore: () => setValue(widget.value + 0.02),
      onLess: () => setValue(widget.value - 0.02),
      child: w,
    );
    return Hint(
      message: [if (widget.label != null) widget.label!, text, if (widget.hint != null) widget.hint!].join(' · '),
      child: w,
    );
  }
}

class _FaderPainter extends CustomPainter {
  _FaderPainter({
    required this.value,
    required this.slot,
    required this.slotEdge,
    required this.tick,
    required this.cap,
    required this.capEdge,
    required this.capLine,
    required this.unity,
    this.mark,
    this.pixel = 1,
  });

  final double value, unity, pixel;
  final Color slot, slotEdge, tick, cap, capEdge, capLine;
  final Color? mark;

  static const capH = 18.0;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final top = capH / 2;
    final bottom = size.height - capH / 2;
    double yFor(double v) => bottom - (bottom - top) * v;

    final batch = ShapeBatch(canvas, pixel: pixel);

    // Scale ticks on both sides; the unity mark is longer.
    final t = argb(tick);
    for (var i = 0; i <= 10; i++) {
      final y = yFor(i / 10);
      batch.horizontal(1, 5, y, t);
      batch.horizontal(size.width - 5, size.width - 1, y, t);
    }
    final uy = yFor(unity);
    batch.horizontal(0, 7, uy, t, width: 2);
    batch.horizontal(size.width - 7, size.width, uy, t, width: 2);

    // Slot.
    batch.rect(cx - 2.5, top - 0.5, cx + 2.5, bottom + 0.5, argb(slotEdge));
    batch.rect(cx - 1.5, top + 0.5, cx + 1.5, bottom - 0.5, argb(slot));

    // Automation mark above the slot.
    if (mark case final m?) batch.rect(cx - 2.5, 0.5, cx + 2.5, 5.5, argb(m));

    // Cap.
    batch.flush();
    final box = Rect.fromLTRB(6, 0, size.width - 6, capH).translate(0, batch.snap(yFor(value.clamp(0.0, 1.0)) - top));
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(Radii.control)), Paint()..color = cap);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box.deflate(0.5), const Radius.circular(Radii.control - 0.5)),
      Paint()
        ..color = capEdge
        ..style = PaintingStyle.stroke,
    );
    canvas.drawRect(
      Rect.fromLTRB(box.left + 3, box.center.dy - 1, box.right - 3, box.center.dy + 1),
      Paint()..color = capLine,
    );
  }

  @override
  bool shouldRepaint(_FaderPainter old) =>
      old.value != value ||
      old.unity != unity ||
      old.cap != cap ||
      old.capEdge != capEdge ||
      old.slot != slot ||
      old.mark != mark ||
      old.pixel != pixel;
}
