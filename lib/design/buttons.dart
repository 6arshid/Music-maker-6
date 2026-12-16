import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'hint.dart';
import 'icon.dart';
import 'spoken.dart';

enum Mm6ButtonTone { normal, accent, record }

/// The one button of the app: square-ish, hairline border, 3 px radius.
/// [selected] turns it into a latching (toggle) button with an accent LED
/// strip instead of a filled pill; [primary] fills the one that goes on.
class Mm6Button extends StatefulWidget {
  const Mm6Button({
    super.key,
    this.label,
    this.icon,
    this.onPressed,
    this.selected,
    this.primary = false,
    this.tone = Mm6ButtonTone.normal,
    this.hint,
    this.height = 26,
    this.minWidth = 26,
    this.semanticLabel,
    this.iconSize = 16,
    this.dense = false,
    this.mirrorIconInRtl = false,
    this.expanded,
    this.focusNode,
  });

  final String? label;
  final Mm6Icons? icon;
  final VoidCallback? onPressed;

  /// null = momentary button; true/false = latching button state.
  final bool? selected;

  /// What one came for: filled with its [tone], though it does not latch.
  final bool primary;
  final Mm6ButtonTone tone;
  final String? hint;
  final double height;
  final double minWidth;
  final String? semanticLabel;
  final double iconSize;
  final bool dense;
  final bool mirrorIconInRtl;

  /// For a button with a menu: whether it is open.
  final bool? expanded;
  final FocusNode? focusNode;

  /// What screen readers call it.
  String? get spokenLabel => semanticLabel ?? label ?? hint;

  @override
  State<Mm6Button> createState() => _Mm6ButtonState();
}

class _Mm6ButtonState extends State<Mm6Button> {
  bool _hover = false;
  bool _down = false;
  bool _focus = false;

  bool get _enabled => widget.onPressed != null;

  void _activate() {
    if (_enabled) widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = widget.selected ?? widget.primary;
    final fill = switch (widget.tone) {
      Mm6ButtonTone.accent when on => c.accent,
      Mm6ButtonTone.record when on => c.record,
      _ =>
        _down
            ? c.bg
            : _hover
            ? c.surface3
            : c.surface2,
    };
    final filled = on && widget.tone != Mm6ButtonTone.normal;
    final fg = !_enabled
        ? c.text3
        : filled
        ? c.onAccent
        : on
        ? c.accentText
        : c.text1;

    final children = <Widget>[
      if (widget.icon != null)
        Mm6Icon(widget.icon!, size: widget.iconSize, color: fg, mirrorInRtl: widget.mirrorIconInRtl),
      if (widget.icon != null && widget.label != null) const SizedBox(width: Sp.x1 + 2),
      if (widget.label != null)
        Text(
          widget.label!,
          style: context.type.sm.copyWith(color: fg, fontWeight: FontWeight.w500),
        ),
    ];

    Widget body = AnimatedContainer(
      duration: context.motion(Motion.fast),
      curve: Motion.curve,
      height: widget.height,
      constraints: BoxConstraints(minWidth: widget.minWidth),
      padding: EdgeInsets.symmetric(horizontal: widget.label == null ? 0 : (widget.dense ? Sp.x2 : Sp.x2 + 2)),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: Radii.controlBr,
        border: Border.all(color: _focus ? (filled ? c.text1 : c.accent) : (filled ? fill : c.hairline)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: children),
          // Latching normal-tone buttons show a small LED strip when on.
          if (widget.selected != null && widget.tone == Mm6ButtonTone.normal)
            Positioned(
              left: 5,
              right: 5,
              bottom: 2,
              child: AnimatedContainer(
                duration: context.motion(Motion.fast),
                height: 2,
                color: on ? c.accent : c.hairline.withValues(alpha: 0.0),
              ),
            ),
        ],
      ),
    );

    body = FocusableActionDetector(
      enabled: _enabled,
      focusNode: widget.focusNode,
      mouseCursor: _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _activate())},
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: _enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: _enabled ? () => setState(() => _down = false) : null,
        onTap: _enabled ? _activate : null,
        // The name and the state below say it all.
        child: ExcludeSemantics(child: body),
      ),
    );

    body = Spoken(
      label: widget.spokenLabel,
      hint: widget.hint,
      enabled: _enabled,
      on: widget.selected,
      expanded: widget.expanded,
      child: body,
    );
    if (widget.hint != null) body = Hint(message: widget.hint!, child: body);
    return body;
  }
}

/// Mutually exclusive options in one hairline-framed strip.
class Mm6Segmented<T> extends StatelessWidget {
  const Mm6Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = 26,
    this.hint,
    this.dense = false,
  });

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;
  final String? hint;

  /// Tighter segments for crowded panels (synth sections).
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget w = Container(
      height: height,
      decoration: BoxDecoration(
        color: c.surface2,
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) Container(width: 1, color: c.hairline),
            _Segment(
              label: options[i].$2,
              selected: options[i].$1 == value,
              dense: dense,
              onTap: () => onChanged(options[i].$1),
            ),
          ],
        ],
      ),
    );
    if (hint != null) w = Hint(message: hint!, child: w);
    return w;
  }
}

class _Segment extends StatefulWidget {
  const _Segment({required this.label, required this.selected, required this.onTap, this.dense = false});
  final String label;
  final bool selected;
  final bool dense;
  final VoidCallback onTap;

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final sel = widget.selected;
    return Spoken(
      label: widget.label,
      chosen: sel,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        child: GestureDetector(
          onTap: widget.onTap,
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: context.motion(Motion.fast),
              padding: EdgeInsets.symmetric(horizontal: widget.dense ? Sp.x2 : Sp.x3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sel ? c.surface1 : (_hover ? c.surface3 : const Color(0x00000000)),
                border: _focus ? Border.all(color: c.accent) : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    widget.label,
                    style: (widget.dense ? context.type.xs : context.type.sm).copyWith(
                      color: sel ? c.text1 : c.text2,
                      fontWeight: sel ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small key-cap that shows a shortcut, e.g. "F6".
class KeyCap extends StatelessWidget {
  const KeyCap(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
      decoration: BoxDecoration(
        borderRadius: Radii.controlBr,
        border: Border.all(color: c.hairline),
      ),
      child: Text(
        text,
        style: context.type.mono(10, weight: FontWeight.w500).copyWith(color: c.text2),
      ),
    );
  }
}

/// Returns true while Shift is held — used for fine control adjustments.
bool get isShiftHeld => HardwareKeyboard.instance.isShiftPressed;
