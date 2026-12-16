import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'spoken.dart';

/// Makes a drawing a button: the mouse clicks it, Tab stops at it, Enter
/// presses it, and screen readers call it by its [label].
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.label,
    required this.onPressed,
    required this.builder,
    this.value,
    this.hint,
    this.on,
    this.chosen,
    this.selected,
    this.expanded,
    this.onSecondaryPressed,
    this.onDoubleTap,
    this.focusNode,
    this.onKeyEvent,
  });

  /// See [Spoken].
  final String label;
  final String? value;
  final String? hint;
  final bool? on;
  final bool? chosen;
  final bool? selected;
  final bool? expanded;

  /// null = it cannot be pressed now.
  final VoidCallback? onPressed;

  /// The right mouse button, or Shift+Enter.
  final VoidCallback? onSecondaryPressed;
  final VoidCallback? onDoubleTap;
  final FocusNode? focusNode;

  /// Keys besides Enter, while the keyboard is on it.
  final FocusOnKeyEventCallback? onKeyEvent;

  /// Draws it: [hover] = the pointer is on it, [focused] = the keyboard is.
  final Widget Function(BuildContext context, bool hover, bool focused) builder;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false;
  bool _focused = false;

  void _press() => widget.onPressed?.call();

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final second = widget.onSecondaryPressed;
    if (second != null && isEnter(e) && HardwareKeyboard.instance.isShiftPressed) {
      if (e is KeyDownEvent) second();
      return KeyEventResult.handled;
    }
    return widget.onKeyEvent?.call(node, e) ?? KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    Widget body = FocusableActionDetector(
      enabled: enabled,
      focusNode: widget.focusNode,
      mouseCursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _press())},
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _press : null,
        onDoubleTap: widget.onDoubleTap,
        onSecondaryTap: widget.onSecondaryPressed,
        // Only what it is called and set to: not the texts in the drawing.
        child: ExcludeSemantics(child: widget.builder(context, _hover, _focused)),
      ),
    );
    if (widget.onKeyEvent != null || widget.onSecondaryPressed != null) {
      body = Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: _onKey,
        child: body,
      );
    }
    return Spoken(
      label: widget.label,
      value: widget.value,
      hint: widget.hint,
      enabled: enabled,
      on: widget.on,
      chosen: widget.chosen,
      selected: widget.selected,
      expanded: widget.expanded,
      child: body,
    );
  }
}

/// Enter, on either side of the keyboard.
bool isEnter(KeyEvent e) => e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;

/// Makes a drawing a button that works as long as it is held, like a pad
/// that sounds: by the mouse button, by Enter, and for a moment by the
/// press of a screen reader.
class Holdable extends StatefulWidget {
  const Holdable({
    super.key,
    required this.label,
    this.value,
    this.hint,
    this.selected,
    required this.onDown,
    required this.onUp,
    this.onDoubleTap,
    required this.builder,
  });

  /// See [Spoken].
  final String label;
  final String? value;
  final String? hint;
  final bool? selected;

  final VoidCallback onDown;
  final VoidCallback onUp;
  final VoidCallback? onDoubleTap;

  /// Draws it; [hover] = the pointer is on it, or it is held.
  final Widget Function(BuildContext context, bool hover, bool focused) builder;

  @override
  State<Holdable> createState() => _HoldableState();
}

class _HoldableState extends State<Holdable> {
  bool _hover = false;
  bool _focused = false;
  bool _down = false;
  Timer? _tapped;

  void _press() {
    if (_down) return;
    widget.onDown();
    setState(() => _down = true);
  }

  void _release() {
    if (!_down) return;
    _down = false;
    _tapped?.cancel();
    widget.onUp();
    if (mounted) setState(() {});
  }

  /// A screen reader presses and lets go at once: this can be heard.
  void _tap() {
    _press();
    _tapped?.cancel();
    _tapped = Timer(const Duration(milliseconds: 300), _release);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (!isEnter(e)) return KeyEventResult.ignored;
    if (e is KeyDownEvent) _press();
    if (e is KeyUpEvent) _release();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _tapped?.cancel();
    if (_down) widget.onUp();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Spoken(
    label: widget.label,
    value: widget.value,
    hint: widget.hint,
    selected: widget.selected,
    onTap: _tap,
    child: Focus(
      onKeyEvent: _onKey,
      onFocusChange: (has) {
        if (!has) _release();
        if (mounted) setState(() => _focused = has);
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) {
            if (e.buttons == kPrimaryButton) _press();
          },
          onPointerUp: (_) => _release(),
          onPointerCancel: (_) => _release(),
          child: GestureDetector(
            excludeFromSemantics: true,
            onDoubleTap: widget.onDoubleTap,
            child: ExcludeSemantics(child: widget.builder(context, _hover || _down, _focused)),
          ),
        ),
      ),
    ),
  );
}
