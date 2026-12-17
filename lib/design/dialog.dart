import 'dart:async';

import 'package:flutter/material.dart'
    show InputDecoration, Material, MaterialLocalizations, MaterialType, OutlineInputBorder, TextField;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/announce.dart';
import '../core/theme/theme.dart';
import 'buttons.dart';
import 'icon.dart';
import 'spoken.dart';
import 'typing.dart';

/// Opens [builder] as a modal sheet with a short fade (no scale bounce).
Future<T?> showMm6Dialog<T>(BuildContext context, WidgetBuilder builder) {
  final c = context.colors;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: c.bg.withValues(alpha: 0.72),
    transitionDuration: context.motion(Motion.normal),
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: anim, curve: Motion.curve),
      child: child,
    ),
  );
}

/// Dialog frame: surface, 6 px radius, hairline, editorial title row.
class Mm6Dialog extends StatelessWidget {
  const Mm6Dialog({
    super.key,
    required this.title,
    required this.child,
    this.width = 560,
    this.closeLabel = 'Close',
    this.top,
    this.bottom,
  });

  final String title;

  /// Scrolls when it is too long for the window.
  final Widget child;
  final double width;
  final String closeLabel;

  /// Stay in place above and below [child].
  final Widget? top;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    // What is typed stays in sight above the keyboard of a phone.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final room = MediaQuery.sizeOf(context).height - keyboard - (keyboard > 0 ? Sp.x4 : 64);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop()},
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: Center(
          child: SpokenGroup(
            label: title,
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                width: width,
                // On a phone it is as wide as the screen.
                margin: const EdgeInsets.symmetric(horizontal: Sp.x2),
                constraints: BoxConstraints(maxHeight: room < 120 ? 120 : room),
                decoration: BoxDecoration(
                  color: c.surface1,
                  borderRadius: Radii.panelBr,
                  border: Border.all(color: c.hairline),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 40,
                      padding: const EdgeInsetsDirectional.only(start: Sp.x4, end: Sp.x2),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: c.hairline)),
                      ),
                      child: Row(
                        children: [
                          Container(width: 8, height: 8, color: c.accent),
                          const SizedBox(width: Sp.x3),
                          Expanded(
                            child: ExcludeSemantics(
                              child: Text(
                                t.isPersian ? title : title.toUpperCase(),
                                style: t.label.copyWith(color: c.text2, fontSize: 12),
                              ),
                            ),
                          ),
                          Mm6Button(
                            icon: Mm6Icons.close,
                            semanticLabel: closeLabel,
                            hint: closeLabel,
                            iconSize: 14,
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                        ],
                      ),
                    ),
                    if (top != null)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: c.hairline)),
                        ),
                        child: top,
                      ),
                    Flexible(child: SingleChildScrollView(child: child)),
                    if (bottom != null)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(top: BorderSide(color: c.hairline)),
                        ),
                        child: bottom,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Text link: accent text, underline on hover.
class Mm6Link extends StatefulWidget {
  const Mm6Link({super.key, required this.text, required this.onTap, this.style});
  final String text;
  final VoidCallback onTap;
  final TextStyle? style;

  @override
  State<Mm6Link> createState() => _Mm6LinkState();
}

class _Mm6LinkState extends State<Mm6Link> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final base = widget.style ?? context.type.body;
    return Spoken(
      label: null,
      link: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        child: GestureDetector(
          onTap: widget.onTap,
          child: Text(
            widget.text,
            style: base.copyWith(
              color: c.accentText,
              decoration: _hover || _focus ? TextDecoration.underline : TextDecoration.none,
              decorationColor: c.accentText,
            ),
          ),
        ),
      ),
    );
  }
}

/// Text field in the console style: one line by default, more with
/// [maxLines] (null = grows with its text).
class Mm6TextField extends StatelessWidget {
  const Mm6TextField({
    super.key,
    required this.controller,
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
    this.width,
    this.focusNode,
    this.maxLines = 1,
    this.minLines,
    this.textDirection,
    this.hintText,
    this.obscureText = false,
    this.mono = false,
    this.enabled = true,
    this.semanticLabel,
    this.onKey,
  });

  final TextEditingController controller;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final double? width;
  final FocusNode? focusNode;
  final int? maxLines;
  final int? minLines;

  /// Null = the surrounding direction.
  final TextDirection? textDirection;
  final String? hintText;

  /// Hides what is typed (keys, passwords).
  final bool obscureText;

  /// Monospaced (addresses, numbers).
  final bool mono;
  final bool enabled;
  final String? semanticLabel;

  /// Sees the keys before they edit the text (Enter that sends a message).
  final FocusOnKeyEventCallback? onKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: Radii.controlBr,
      borderSide: BorderSide(color: color),
    );
    final style = (mono ? t.mono(12) : t.body).copyWith(color: enabled ? c.text1 : c.text3);
    final multiline = maxLines != 1;
    Widget field = TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      enabled: enabled,
      maxLines: obscureText ? 1 : maxLines,
      minLines: minLines,
      obscureText: obscureText,
      keyboardType: multiline ? TextInputType.multiline : null,
      textInputAction: multiline ? TextInputAction.newline : null,
      textDirection: textDirection,
      cursorColor: c.accent,
      cursorWidth: 1.5,
      style: style,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: c.bg,
        hintText: hintText,
        hintTextDirection: textDirection,
        hintStyle: style.copyWith(color: c.text3),
        contentPadding: const EdgeInsets.symmetric(horizontal: Sp.x2, vertical: Sp.x2),
        enabledBorder: border(c.hairline),
        disabledBorder: border(c.hairline),
        focusedBorder: border(c.accent),
        border: border(c.hairline),
      ),
    );
    if (semanticLabel != null) {
      // One node with the name: the field makes one of its own.
      field = MergeSemantics(
        child: Semantics(label: semanticLabel, textField: true, child: field),
      );
    }
    if (onKey != null) {
      field = Focus(onKeyEvent: onKey, canRequestFocus: false, skipTraversal: true, child: field);
    }
    return SizedBox(
      width: width,
      child: TypingKeys(child: field),
    );
  }
}

/// Asks for one line of text (rename, new group…). Returns null on cancel.
Future<String?> showTextInputDialog(
  BuildContext context, {
  required String title,
  required String initial,
  required String okLabel,
  required String cancelLabel,
  TextDirection? textDirection,
  String? Function(String text)? problem,
}) => showMm6Dialog<String>(
  context,
  (ctx) => _TextInputDialog(
    title: title,
    initial: initial,
    okLabel: okLabel,
    cancelLabel: cancelLabel,
    textDirection: textDirection,
    problem: problem,
  ),
);

/// Owns its text controller, so the field stays valid while the dialog
/// fades out.
class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initial,
    required this.okLabel,
    required this.cancelLabel,
    this.textDirection,
    this.problem,
  });

  final String title;
  final String initial;
  final String okLabel;
  final String cancelLabel;
  final TextDirection? textDirection;

  /// What is wrong with a text; it is shown and the dialog stays open.
  final String? Function(String text)? problem;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final _controller = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  final _field = FocusNode();
  bool _done = false;
  String? _problem;

  @override
  void dispose() {
    _controller.dispose();
    _field.dispose();
    super.dispose();
  }

  void _close([String? value]) {
    if (_done) return;
    if (value != null) {
      if (widget.problem?.call(value) case final problem?) {
        setState(() => _problem = problem);
        announce(context, problem);
        _field.requestFocus();
        return;
      }
    }
    _done = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) => Mm6Dialog(
    title: widget.title,
    closeLabel: widget.cancelLabel,
    width: 380,
    child: Padding(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Mm6TextField(
            controller: _controller,
            focusNode: _field,
            autofocus: true,
            textDirection: widget.textDirection,
            semanticLabel: widget.title,
            onSubmitted: _close,
          ),
          if (_problem case final problem?)
            Padding(
              padding: const EdgeInsets.only(top: Sp.x1),
              child: Text(problem, style: context.type.sm.copyWith(color: context.colors.recordText)),
            ),
          const SizedBox(height: Sp.x3),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Mm6Button(label: widget.cancelLabel, onPressed: _close),
              const SizedBox(width: Sp.x2),
              Mm6Button(
                label: widget.okLabel,
                primary: true,
                tone: Mm6ButtonTone.accent,
                onPressed: () => _close(_controller.text),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// A plain message with one button.
Future<void> showMessageDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String okLabel,
}) => showMm6Dialog<void>(
  context,
  (ctx) => Mm6Dialog(
    title: title,
    closeLabel: okLabel,
    width: 440,
    child: Padding(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: ctx.type.body.copyWith(color: ctx.colors.text1)),
          const SizedBox(height: Sp.x4),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Mm6Button(label: okLabel, onPressed: () => Navigator.of(ctx).pop()),
          ),
        ],
      ),
    ),
  ),
);

/// Asks before a destructive action. Resolves to true when confirmed.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String okLabel,
  required String cancelLabel,
}) async {
  final ok = await showMm6Dialog<bool>(
    context,
    (ctx) => Mm6Dialog(
      title: title,
      closeLabel: cancelLabel,
      width: 440,
      child: Padding(
        padding: const EdgeInsets.all(Sp.x4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message, style: ctx.type.body.copyWith(color: ctx.colors.text1)),
            const SizedBox(height: Sp.x4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Mm6Button(label: cancelLabel, onPressed: () => Navigator.of(ctx).pop(false)),
                const SizedBox(width: Sp.x2),
                Mm6Button(
                  label: okLabel,
                  primary: true,
                  tone: Mm6ButtonTone.record,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return ok ?? false;
}

/// One answer of [showChoiceDialog].
class Choice<T> {
  const Choice(this.value, this.label, {this.primary = false, this.leading = false});

  final T value;
  final String label;

  /// The suggested answer (accent, latched look).
  final bool primary;

  /// Set apart at the start of the button row (e.g. "Don't save").
  final bool leading;
}

/// A message with several answers. Resolves to the chosen value, or null
/// when the dialog is dismissed.
Future<T?> showChoiceDialog<T>(
  BuildContext context, {
  required String title,
  required String message,
  required List<Choice<T>> choices,
  required String closeLabel,
  Widget? details,
}) => showMm6Dialog<T>(context, (ctx) {
  Widget button(Choice<T> c) => Mm6Button(
    label: c.label,
    primary: c.primary,
    tone: c.primary ? Mm6ButtonTone.accent : Mm6ButtonTone.normal,
    onPressed: () => Navigator.of(ctx).pop(c.value),
  );
  final leading = choices.where((c) => c.leading).toList();
  final trailing = choices.where((c) => !c.leading).toList();
  return Mm6Dialog(
    title: title,
    closeLabel: closeLabel,
    width: 460,
    child: Padding(
      padding: const EdgeInsets.all(Sp.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: ctx.type.body.copyWith(color: ctx.colors.text1)),
          if (details != null) ...[const SizedBox(height: Sp.x3), details],
          const SizedBox(height: Sp.x4),
          Row(
            children: [
              for (final c in leading) ...[button(c), const SizedBox(width: Sp.x2)],
              const Spacer(),
              for (final (i, c) in trailing.indexed) ...[if (i > 0) const SizedBox(width: Sp.x2), button(c)],
            ],
          ),
        ],
      ),
    ),
  );
});

/// Runs [task]; if it takes longer than [delay], a small box with [label]
/// covers the window (and blocks input) until it is done.
Future<T> runWithProgress<T>(
  BuildContext context,
  String label,
  Future<T> Function() task, {
  Duration delay = const Duration(milliseconds: 250),
}) async {
  final navigator = Navigator.of(context);
  var shown = false;
  var done = false;
  final timer = Timer(delay, () {
    if (done || !context.mounted) return;
    shown = true;
    final c = context.colors;
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: c.bg.withValues(alpha: 0.5),
      transitionDuration: context.motion(Motion.fast),
      pageBuilder: (ctx, _, _) => PopScope(canPop: false, child: _ProgressBox(label: label)),
    );
  });
  try {
    return await task();
  } finally {
    done = true;
    timer.cancel();
    if (shown) navigator.pop();
  }
}

class _ProgressBox extends StatelessWidget {
  const _ProgressBox({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x3),
        decoration: BoxDecoration(
          color: c.surface1,
          borderRadius: Radii.panelBr,
          border: Border.all(color: c.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, color: c.accent),
            const SizedBox(width: Sp.x3),
            Text(
              label,
              style: context.type.body.copyWith(color: c.text1, decoration: TextDecoration.none),
            ),
          ],
        ),
      ),
    );
  }
}
