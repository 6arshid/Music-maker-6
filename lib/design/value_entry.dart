import 'package:flutter/widgets.dart';

import '../core/typed_value.dart';
import '../l10n/app_localizations.dart';
import 'dialog.dart';

/// Asks for a number: [name] is what it is for, [now] what it reads. Text
/// that [accept] has no value for keeps the dialog open.
Future<T?> askForValue<T>(
  BuildContext context, {
  required String name,
  required String now,
  required T? Function(String typed) accept,
}) async {
  final l = L10n.of(context);
  final typed = await showTextInputDialog(
    context,
    title: name,
    initial: now,
    okLabel: l.dialogOk,
    cancelLabel: l.dialogCancel,
    textDirection: TextDirection.ltr,
    problem: (text) => accept(text) == null ? l.typeValueBad : null,
  );
  return typed == null ? null : accept(typed);
}

/// Asks for the value of a control that stands at [position] (0..1) and
/// reads [textOf] there; resolves to its new position.
Future<double?> askForPosition(
  BuildContext context, {
  required String name,
  required double position,
  required String Function(double position) textOf,
}) => askForValue(
  context,
  name: name,
  now: textOf(position),
  accept: (typed) => positionOf(typed, textOf, now: position),
);
