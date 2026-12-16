import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'buttons.dart';
import 'hint.dart';
import 'icon.dart';
import 'knob.dart' show onWheel;
import 'pressable.dart' show isEnter;
import 'spoken.dart';

/// Makes a drawing a value that goes up and down in steps: Tab stops at it,
/// the arrow keys change it, Delete sets it back, and screen readers say
/// and change it. The wheel works as well; dragging is up to the drawing.
class Adjustable extends StatefulWidget {
  const Adjustable({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    required this.more,
    required this.less,
    required this.onStep,
    this.onReset,
    this.onEnter,
    required this.builder,
  });

  /// See [SpokenValue].
  final String label;
  final String value;
  final String? hint;
  final String more;
  final String less;

  /// One step up (1) or down (-1); [fine] = with Shift.
  final void Function(int dir, bool fine) onStep;
  final VoidCallback? onReset;

  /// Enter: types a value, or goes on to the next one.
  final VoidCallback? onEnter;
  final Widget Function(BuildContext context, bool focused) builder;

  @override
  State<Adjustable> createState() => _AdjustableState();
}

class _AdjustableState extends State<Adjustable> {
  bool _focused = false;

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowRight:
        widget.onStep(1, kb.isShiftPressed);
      case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowLeft:
        widget.onStep(-1, kb.isShiftPressed);
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace when widget.onReset != null:
        widget.onReset!();
      case _ when isEnter(e) && widget.onEnter != null:
        if (e is KeyDownEvent) widget.onEnter!();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => SpokenValue(
    label: widget.label,
    value: widget.value,
    hint: widget.hint,
    more: widget.more,
    less: widget.less,
    onMore: () => widget.onStep(1, false),
    onLess: () => widget.onStep(-1, false),
    child: Focus(
      onKeyEvent: _onKey,
      onFocusChange: (has) => setState(() => _focused = has),
      child: Listener(
        onPointerSignal: (e) => onWheel(e, (up) => widget.onStep(up ? 1 : -1, isShiftHeld)),
        child: ExcludeSemantics(child: widget.builder(context, _focused)),
      ),
    ),
  );
}

/// "− 16 +": a number with buttons beside it. The keyboard stops once, at
/// the number, and changes it with the arrow keys.
class Mm6Stepper extends StatelessWidget {
  const Mm6Stepper({
    super.key,
    required this.label,
    required this.value,
    required this.textOf,
    required this.next,
    required this.onChanged,
    this.hint,
    this.width = 64,
    this.buttonWidth = 26,
    this.iconSize = 14,
    this.gap = Sp.x1,
    this.onReset,
  });

  final String label;
  final double value;
  final String Function(double value) textOf;

  /// The value one step up (1) or down (-1) from [value]; the same one at
  /// the end of the range.
  final double Function(int dir) next;
  final ValueChanged<double> onChanged;
  final String? hint;
  final double width;
  final double buttonWidth;
  final double iconSize;
  final double gap;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (less, more) = (next(-1), next(1));
    Widget button(Mm6Icons icon, double to) => ExcludeFocus(
      child: ExcludeSemantics(
        child: Mm6Button(
          icon: icon,
          iconSize: iconSize,
          minWidth: buttonWidth,
          onPressed: to == value ? null : () => onChanged(to),
        ),
      ),
    );

    final stepper = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Mm6Icons.minus, less),
        SizedBox(width: gap),
        Adjustable(
          label: label,
          value: textOf(value),
          more: textOf(more),
          less: textOf(less),
          hint: hint,
          onStep: (dir, _) {
            final to = dir > 0 ? more : less;
            if (to != value) onChanged(to);
          },
          onReset: onReset,
          builder: (context, focused) => Container(
            width: width,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: Radii.controlBr,
              border: Border.all(color: focused ? c.accent : c.hairline),
            ),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Text(textOf(value), style: context.type.mono(12).copyWith(color: c.text1)),
            ),
          ),
        ),
        SizedBox(width: gap),
        button(Mm6Icons.plus, more),
      ],
    );
    return hint == null ? stepper : Hint(message: hint!, child: stepper);
  }
}
