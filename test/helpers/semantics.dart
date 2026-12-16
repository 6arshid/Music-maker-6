import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every node a screen reader can reach, from the top.
Iterable<SemanticsNode> spokenNodes(WidgetTester tester) sync* {
  final todo = [tester.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!];
  while (todo.isNotEmpty) {
    final n = todo.removeLast();
    if (n.isInvisible) continue;
    if (!n.isMergedIntoParent) yield n;
    final children = <SemanticsNode>[];
    n.visitChildren((c) {
      children.add(c);
      return true;
    });
    todo.addAll(children.reversed);
  }
}

/// The names a screen reader says, in order.
List<String> spokenNames(WidgetTester tester) => [
  for (final n in spokenNodes(tester))
    if (n.getSemanticsData() case final d when d.label.isNotEmpty) d.label,
];

const _pressed = [SemanticsAction.tap, SemanticsAction.longPress, SemanticsAction.increase, SemanticsAction.decrease];

/// What is wrong with what a screen reader gets on Windows; see
/// `lib/design/spoken.dart` for the rules.
List<String> spokenProblems(WidgetTester tester) {
  final out = <String>[];
  for (final n in spokenNodes(tester)) {
    final d = n.getSemanticsData();
    final f = d.flagsCollection;
    String about(String what) {
      final path = <String>[];
      for (SemanticsNode? p = n; p != null; p = p.parent) {
        final label = p.getSemanticsData().label;
        if (label.isNotEmpty) path.add(label.replaceAll('\n', '|'));
      }
      return '$what: #${n.id} ${n.rect.size} "${d.label.replaceAll('\n', '|')}" in ${path.reversed.join(' › ')}';
    }

    final usable = _pressed.any(d.hasAction);
    final named = d.label.isNotEmpty || (f.isTextField && (d.hint.isNotEmpty || d.value.isNotEmpty));
    if ((usable || f.isFocused != Tristate.none) && !named) out.add(about('no name'));
    // Texts of a drawing that came along with the name.
    if (usable && !f.isTextField && d.label.contains('\n')) out.add(about('several names'));
    // A button is a button and nothing else there: its state is lost.
    if (f.isButton && (f.isToggled != Tristate.none || f.isChecked != CheckedState.none)) out.add(about('state lost'));
  }
  return out;
}
