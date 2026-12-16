import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// What a control is to a screen reader: its name, its state and what a
/// press does. The child brings the tap action and the focus; what it
/// draws is left out (see `ExcludeSemantics` in the controls).
///
/// It is the one place for what Flutter passes on to Windows
/// (`accessibility_bridge.cc` in the engine):
///  * A node marked as a button is a button and nothing else. A switch or
///    one of several options must not be marked as one, or its state is
///    lost.
///  * A hint is not passed on, a tooltip is.
///  * Changes of other nodes are not read out: see `announce`.
class Spoken extends StatelessWidget {
  const Spoken({
    super.key,
    required this.label,
    this.value,
    this.hint,
    this.enabled = true,
    this.on,
    this.chosen,
    this.selected,
    this.expanded,
    this.link = false,
    this.onTap,
    required this.child,
  });

  final String? label;
  final String? value;

  /// What it does or how it works, if the [label] does not say it.
  final String? hint;
  final bool enabled;

  /// On or off: makes it a switch.
  final bool? on;

  /// Whether it is the chosen one: makes it one of several options.
  final bool? chosen;

  /// Whether it belongs to what is selected.
  final bool? selected;

  /// Open or closed, for what opens a menu.
  final bool? expanded;
  final bool link;

  /// For a child without a tap action of its own.
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final how = hint == label ? null : hint;
    return Semantics(
      container: true,
      button: on == null && chosen == null && !link ? true : null,
      link: link ? true : null,
      enabled: enabled,
      toggled: on,
      checked: chosen,
      inMutuallyExclusiveGroup: chosen == null ? null : true,
      selected: selected,
      expanded: expanded,
      label: label,
      value: value,
      hint: _asTooltip ? null : how,
      tooltip: _asTooltip ? how : null,
      onTap: onTap,
      child: child,
    );
  }
}

bool get _asTooltip => defaultTargetPlatform == TargetPlatform.windows;

/// What a knob, a fader or a number is to a screen reader: a value that
/// goes up and down.
class SpokenValue extends StatelessWidget {
  const SpokenValue({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    required this.more,
    required this.less,
    required this.onMore,
    required this.onLess,
    required this.child,
  });

  final String? label;
  final String value;
  final String? hint;

  /// What it reads one step up and down.
  final String more;
  final String less;
  final VoidCallback onMore;
  final VoidCallback onLess;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final how = hint == label ? null : hint;
    return Semantics(
      container: true,
      slider: true,
      label: label,
      value: value,
      hint: _asTooltip ? null : how,
      tooltip: _asTooltip ? how : null,
      increasedValue: more,
      decreasedValue: less,
      onIncrease: onMore,
      onDecrease: onLess,
      child: child,
    );
  }
}

/// The part of a panel that has keys of its own (a grid, a list): the name
/// said when the keyboard comes to it. What its keys do is told by
/// `announce`.
class SpokenArea extends StatelessWidget {
  const SpokenArea({super.key, required this.label, this.hint, required this.child});

  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    hint: _asTooltip ? null : hint,
    tooltip: _asTooltip ? hint : null,
    child: child,
  );
}

/// Controls that belong together, under one name: a panel, a channel's row,
/// a line of the settings.
class SpokenGroup extends StatelessWidget {
  const SpokenGroup({super.key, required this.label, this.hint, this.selected, this.focused, required this.child});

  final String label;
  final String? hint;
  final bool? selected;

  /// Whether the keyboard is on the group itself, if it can be.
  final bool? focused;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    selected: selected,
    focusable: focused == null ? null : true,
    focused: focused,
    label: label,
    hint: _asTooltip ? null : hint,
    tooltip: _asTooltip ? hint : null,
    child: child,
  );
}
