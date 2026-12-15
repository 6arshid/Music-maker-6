import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'hint.dart';
import 'knob.dart' show ContinuousControl;

/// Vertical channel fader: recessed slot, dB scale ticks, flat cap with a
/// centre line. Same interaction model as the knob.
class Mm6Fader extends StatefulWidget {
  const Mm6Fader({
    super.key,
    required this.value,
    this.onChanged,
    this.onChangeEnd,
    this.defaultValue = 0.8,
    this.height = 140,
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
  final double height;
  final double width;
  final String? label;
  final String Function(double)? valueText;
  final String? hint;

  @override
  State<Mm6Fader> createState() => _Mm6FaderState();
}

class _Mm6FaderState extends State<Mm6Fader> with ContinuousControl {
  String _fmt(double v) => widget.valueText?.call(v) ?? '${(v * 100).round()}%';

  bool _focused = false;
  bool _hover = false;

  @override
  double get value => widget.value;
  @override
  double get defaultValue => widget.defaultValue;
  @override
  ValueChanged<double>? get onChanged => widget.onChanged;
  @override
  ValueChanged<double>? get onChangeEnd => widget.onChangeEnd;
  @override
  double get dragRange => widget.height - 20;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = _fmt(widget.value);
    Widget w = SizedBox(
      width: widget.width,
      height: widget.height,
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
        ),
      ),
    );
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
            onVerticalDragStart: dragStart,
            onVerticalDragUpdate: dragUpdate,
            onVerticalDragEnd: dragEnd,
            onDoubleTap: resetToDefault,
            child: w,
          ),
        ),
      ),
    );
    w = Semantics(
      slider: true,
      label: widget.label,
      value: text,
      increasedValue: _fmt((widget.value + 0.02).clamp(0.0, 1.0)),
      decreasedValue: _fmt((widget.value - 0.02).clamp(0.0, 1.0)),
      onIncrease: () => setValue(widget.value + 0.02),
      onDecrease: () => setValue(widget.value - 0.02),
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
  });

  final double value, unity;
  final Color slot, slotEdge, tick, cap, capEdge, capLine;
  final Color? mark;

  static const capH = 18.0;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final top = capH / 2;
    final bottom = size.height - capH / 2;
    double yFor(double v) => bottom - (bottom - top) * v;

    // Scale ticks on both sides; the unity mark is longer.
    final tp = Paint()
      ..color = tick
      ..strokeWidth = 1;
    for (var i = 0; i <= 10; i++) {
      final y = (yFor(i / 10)).roundToDouble() + 0.5;
      canvas.drawLine(Offset(1, y), Offset(5, y), tp);
      canvas.drawLine(Offset(size.width - 5, y), Offset(size.width - 1, y), tp);
    }
    final uy = yFor(unity).roundToDouble() + 0.5;
    canvas.drawLine(Offset(0, uy), Offset(7, uy), tp..strokeWidth = 1.5);
    canvas.drawLine(Offset(size.width - 7, uy), Offset(size.width, uy), tp);

    // Slot.
    final slotRect = Rect.fromLTRB(cx - 2, top, cx + 2, bottom);
    canvas.drawRect(slotRect, Paint()..color = slot);
    canvas.drawRect(
      slotRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = slotEdge,
    );

    // Automation mark above the slot.
    if (mark case final m?) {
      canvas.drawRect(Rect.fromCenter(center: Offset(cx, 3), width: 5, height: 5), Paint()..color = m);
    }

    // Cap.
    final y = yFor(value.clamp(0.0, 1.0));
    final capRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, y), width: size.width - 12, height: capH),
      const Radius.circular(Radii.control),
    );
    canvas.drawRRect(capRect, Paint()..color = cap);
    canvas.drawRRect(
      capRect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = capEdge,
    );
    canvas.drawLine(
      Offset(capRect.left + 3, y),
      Offset(capRect.right - 3, y),
      Paint()
        ..color = capLine
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_FaderPainter old) =>
      old.value != value || old.cap != cap || old.capEdge != capEdge || old.slot != slot || old.mark != mark;
}
