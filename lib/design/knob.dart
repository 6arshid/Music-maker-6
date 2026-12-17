import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import '../core/typed_value.dart';
import 'buttons.dart' show isShiftHeld;
import 'hint.dart';
import 'pressable.dart' show isEnter;
import 'spoken.dart';
import 'value_entry.dart';

/// Runs [turned] (true = up) for a turn of the wheel over a control, which
/// then does not scroll the page around it.
void onWheel(PointerSignalEvent e, ValueChanged<bool> turned) {
  if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
  GestureBinding.instance.pointerSignalResolver.register(e, (_) => turned(e.scrollDelta.dy < 0));
}

/// Shared drag/scroll/keyboard behaviour for continuous controls working on
/// a normalized 0..1 value.
mixin ContinuousControl<T extends StatefulWidget> on State<T> {
  double get value;

  /// What it is called.
  String? get name;

  /// What it reads at a position.
  String textOf(double v);
  double get defaultValue;
  ValueChanged<double>? get onChanged;
  ValueChanged<double>? get onChangeEnd => null;

  /// Pixels of vertical drag for the full range (Shift: 10× finer).
  double get dragRange => 200;

  double _dragValue = 0;

  void setValue(double v) {
    final cb = onChanged;
    if (cb == null) return;
    final clamped = v.clamp(0.0, 1.0);
    if (clamped != value) cb(clamped);
  }

  void dragStart(DragStartDetails d) => _dragValue = value;

  void dragUpdate(DragUpdateDetails d) {
    final range = isShiftHeld ? dragRange * 10 : dragRange;
    _dragValue = (_dragValue - d.delta.dy / range).clamp(0.0, 1.0);
    setValue(_dragValue);
  }

  void dragEnd(DragEndDetails d) => onChangeEnd?.call(value);

  void resetToDefault() {
    setValue(defaultValue);
    onChangeEnd?.call(defaultValue);
  }

  void scroll(PointerSignalEvent e) => onWheel(e, (up) {
    final step = isShiftHeld ? 0.002 : 0.02;
    setValue(value + (up ? step : -step));
  });

  /// Asks for a value in some other way than by the texts of the positions.
  VoidCallback? get onType => null;

  /// Whether it reads a number, so that one can be typed.
  bool get canType => onChanged != null && (onType != null || readNumber(textOf(value)) != null);

  /// Asks for the value and sets it.
  Future<void> typeValue() async {
    if (onType case final ask?) return ask();
    final to = await askForPosition(context, name: name ?? '', position: value, textOf: textOf);
    if (to == null || !mounted) return;
    setValue(to);
    onChangeEnd?.call(to);
  }

  KeyEventResult key(FocusNode node, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    if (isEnter(e) && canType) {
      if (e is KeyDownEvent) typeValue();
      return KeyEventResult.handled;
    }
    final step = isShiftHeld ? 0.002 : 0.02;
    if (e.logicalKey == LogicalKeyboardKey.arrowUp || e.logicalKey == LogicalKeyboardKey.arrowRight) {
      setValue(value + step);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown || e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      setValue(value - step);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.delete || e.logicalKey == LogicalKeyboardKey.backspace) {
      resetToDefault();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

/// The first knob or fader below [context].
ContinuousControl? controlBelow(BuildContext context) {
  ContinuousControl? found;
  void visit(Element e) {
    if (found != null) return;
    if (e is StatefulElement && e.state is ContinuousControl) {
      found = e.state as ContinuousControl;
    } else {
      e.visitChildren(visit);
    }
  }

  context.visitChildElements(visit);
  return found;
}

/// Rotary control: graduated ring, accent value arc, pointer line. Flat —
/// no gloss. Vertical drag, Shift for fine, double-click resets, wheel.
class Mm6Knob extends StatefulWidget {
  const Mm6Knob({
    super.key,
    required this.value,
    this.onChanged,
    this.onChangeEnd,
    this.onType,
    this.defaultValue = 0.5,
    this.size = 36,
    this.bipolar = false,
    this.label,
    this.showLabel = true,
    this.valueText,
    this.hint,
    this.color,
    this.automated = false,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  /// Asks for a value itself, where [valueText] cannot tell what is typed.
  final VoidCallback? onType;
  final double defaultValue;
  final double size;

  /// An automation lane drives the parameter: a mark sits in the gap at
  /// the bottom of the ring.
  final bool automated;

  /// Arc grows from 12 o'clock (pan, detune) instead of from the minimum.
  final bool bipolar;
  final String? label;

  /// false = the label is only used for the hint and screen readers.
  final bool showLabel;

  /// Formats the value for screen readers and the hint bar.
  final String Function(double)? valueText;
  final String? hint;

  /// Overrides the accent colour of the value arc (e.g. channel colour).
  final Color? color;

  @override
  State<Mm6Knob> createState() => _Mm6KnobState();
}

class _Mm6KnobState extends State<Mm6Knob> with ContinuousControl {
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
  VoidCallback? get onType => widget.onType;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = textOf(widget.value);
    Widget knob = SizedBox.square(
      dimension: widget.size,
      child: CustomPaint(
        painter: KnobPainter(
          value: widget.value,
          bipolar: widget.bipolar,
          track: c.hairline,
          arc: widget.color ?? c.accent,
          body: _hover ? c.surface3 : c.surface2,
          rim: _focused ? c.accent : c.hairline,
          ticks: c.text3,
          pointer: c.text1,
          mark: widget.automated ? c.accent : null,
        ),
      ),
    );
    // Its lane moves it all the time: nothing around it is drawn again.
    if (widget.automated) knob = RepaintBoundary(child: knob);

    knob = Focus(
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
            child: knob,
          ),
        ),
      ),
    );

    knob = SpokenValue(
      label: name,
      value: text,
      hint: widget.hint,
      more: textOf((widget.value + 0.02).clamp(0.0, 1.0)),
      less: textOf((widget.value - 0.02).clamp(0.0, 1.0)),
      onMore: () => setValue(widget.value + 0.02),
      onLess: () => setValue(widget.value - 0.02),
      child: knob,
    );

    final hintText = [if (widget.label != null) widget.label!, text, if (widget.hint != null) widget.hint!].join(' · ');
    knob = Hint(message: hintText, child: knob);

    if (widget.label == null || !widget.showLabel) return knob;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        knob,
        const SizedBox(height: 2),
        ExcludeSemantics(
          child: Text(widget.label!, style: context.type.xs.copyWith(color: c.text2), maxLines: 1),
        ),
      ],
    );
  }
}

/// A control with its name and its value under it: the grid of knobs in the
/// editors of sounds.
class ControlCell extends StatelessWidget {
  const ControlCell({super.key, required this.control, required this.label, this.value, this.width, this.gap = 2});

  final Widget control;
  final String label;
  final String? value;

  /// null = as wide as it needs to be.
  final double? width;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          control,
          SizedBox(height: gap),
          // The control says both itself.
          ExcludeSemantics(
            child: Text(
              t.isPersian ? label : label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.label.copyWith(color: c.text3, fontSize: 10),
            ),
          ),
          if (value case final v?)
            ExcludeSemantics(
              child: Text(v, style: t.mono(10).copyWith(color: c.text2)),
            ),
        ],
      ),
    );
  }
}

class KnobPainter extends CustomPainter {
  KnobPainter({
    required this.value,
    required this.bipolar,
    required this.track,
    required this.arc,
    required this.body,
    required this.rim,
    required this.ticks,
    required this.pointer,
    this.mark,
  });

  final double value;
  final bool bipolar;
  final Color track, arc, body, rim, ticks, pointer;

  /// Automation mark colour (null = none).
  final Color? mark;

  static const double _start = 135 * math.pi / 180; // 7:30 o'clock
  static const double _sweep = 270 * math.pi / 180;

  /// The ticks by size: there are many knobs, but few sizes.
  static final Map<Size, Path> _tickPaths = {};

  static Path _ticksOf(Size size, Offset center, double from, double to) => _tickPaths.putIfAbsent(size, () {
    final path = Path();
    for (var i = 0; i <= 10; i++) {
      final a = _start + _sweep * i / 10;
      final (x, y) = (math.cos(a), math.sin(a));
      path
        ..moveTo(center.dx + x * from, center.dy + y * from)
        ..lineTo(center.dx + x * to, center.dy + y * to);
    }
    return path;
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = size.center(Offset.zero);
    final arcStroke = math.max(2.0, s * 0.075);
    final ringR = s / 2 - arcStroke / 2 - 0.5;
    final bodyR = ringR - arcStroke / 2 - s * 0.09;

    // Graduation: 11 ticks just inside the arc.
    canvas.drawPath(
      _ticksOf(size, center, bodyR + 1.5, bodyR + s * 0.07),
      Paint()
        ..color = ticks
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // Arc track and value arc (butt caps — no rounded "pill" ends).
    final rect = Rect.fromCircle(center: center, radius: ringR);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = arcStroke
      ..color = track;
    canvas.drawArc(rect, _start, _sweep, false, trackPaint);
    final v = value.clamp(0.0, 1.0);
    final from = bipolar ? 0.5 : 0.0;
    final a0 = _start + _sweep * math.min(from, v);
    final sweep = _sweep * (v - from).abs();
    if (sweep > 0.001) {
      canvas.drawArc(rect, a0, sweep, false, trackPaint..color = arc);
    }

    // Body: flat disc with hairline rim.
    canvas.drawCircle(center, bodyR, Paint()..color = body);
    canvas.drawCircle(
      center,
      bodyR - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = rim,
    );

    // Automation mark: a square in the gap at the bottom of the ring.
    if (mark case final m?) {
      final side = math.max(3.0, arcStroke + 1);
      canvas.drawRect(
        Rect.fromCenter(center: center + Offset(0, ringR), width: side, height: side),
        Paint()..color = m,
      );
    }

    // Pointer line.
    final a = _start + _sweep * v;
    final dir = Offset(math.cos(a), math.sin(a));
    canvas.drawLine(
      center + dir * (bodyR * 0.28),
      center + dir * (bodyR - 2),
      Paint()
        ..color = pointer
        ..strokeWidth = math.max(1.5, s * 0.055)
        ..strokeCap = StrokeCap.butt,
    );
  }

  @override
  bool shouldRepaint(KnobPainter old) =>
      old.value != value ||
      old.bipolar != bipolar ||
      old.arc != arc ||
      old.body != body ||
      old.rim != rim ||
      old.track != track ||
      old.pointer != pointer ||
      old.mark != mark;
}
