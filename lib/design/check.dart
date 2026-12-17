import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'hint.dart';
import 'icon.dart';
import 'spoken.dart';

/// A box to tick, with its text: for a choice that takes effect later. What
/// is switched on and off right away is a latching `Mm6Button`.
class Mm6Check extends StatefulWidget {
  const Mm6Check({super.key, required this.label, required this.value, required this.onChanged, this.hint});

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? hint;

  @override
  State<Mm6Check> createState() => _Mm6CheckState();
}

class _Mm6CheckState extends State<Mm6Check> {
  bool _hover = false;
  bool _focus = false;

  void _toggle() => widget.onChanged(!widget.value);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final box = AnimatedContainer(
      duration: context.motion(Motion.fast),
      curve: Motion.curve,
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: widget.value
            ? c.accent
            : _hover
            ? c.surface3
            : c.surface2,
        borderRadius: Radii.controlBr,
        border: Border.all(
          color: _focus
              ? (widget.value ? c.text1 : c.accent)
              : widget.value
              ? c.accent
              : c.text3,
        ),
      ),
      child: widget.value ? Mm6Icon(Mm6Icons.check, size: 12, color: c.onAccent) : null,
    );
    Widget body = Spoken(
      label: widget.label,
      hint: widget.hint,
      on: widget.value,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _toggle())},
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggle,
          child: ExcludeSemantics(
            child: SizedBox(
              height: 26,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  box,
                  const SizedBox(width: Sp.x2),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.sm.copyWith(color: _hover || _focus ? c.text1 : c.text2),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.hint != null) body = Hint(message: widget.hint!, child: body);
    return body;
  }
}
