import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Text shown in the hint bar at the bottom of the window.
final hintProvider = NotifierProvider<HintNotifier, String?>(HintNotifier.new);

class HintNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String text) => state = text;

  /// Takes [text] away, unless another hint has taken its place.
  void clear(String text) {
    if (ref.mounted && state == text) state = null;
  }

  /// [text] now reads [next]: the value in it has changed.
  void replace(String text, String next) {
    if (ref.mounted && state == text) state = next;
  }
}

/// Shows [message] in the hint bar while the pointer or the keyboard is on
/// [child] (for the keyboard see [FocusHints]). Screen readers get it from
/// the control itself (see `Spoken`).
class Hint extends ConsumerStatefulWidget {
  const Hint({super.key, required this.message, required this.child});

  final String message;
  final Widget child;

  @override
  ConsumerState<Hint> createState() => HintState();
}

class HintState extends ConsumerState<Hint> {
  late final HintNotifier _hints = ref.read(hintProvider.notifier);
  bool _hover = false;
  bool _focused = false;

  bool get _shown => _hover || _focused;

  void _set({bool? hover, bool? focused}) {
    _hover = hover ?? _hover;
    _focused = focused ?? _focused;
    _shown ? _hints.show(widget.message) : _hints.clear(widget.message);
  }

  @override
  void didUpdateWidget(Hint oldWidget) {
    super.didUpdateWidget(oldWidget);
    // It names the value of the control, and that is being changed.
    if (!_shown || oldWidget.message == widget.message) return;
    final (was, now) = (oldWidget.message, widget.message);
    scheduleMicrotask(() => _hints.replace(was, now));
  }

  @override
  void dispose() {
    // The control is gone, and the pointer was still on it.
    if (_shown) {
      final text = widget.message;
      scheduleMicrotask(() => _hints.clear(text));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      MouseRegion(onEnter: (_) => _set(hover: true), onExit: (_) => _set(hover: false), child: widget.child);
}

/// Shows the hint of the control that the keyboard is on.
class FocusHints extends StatefulWidget {
  const FocusHints({super.key, required this.child});

  final Widget child;

  @override
  State<FocusHints> createState() => _FocusHintsState();
}

class _FocusHintsState extends State<FocusHints> {
  HintState? _at;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_changed);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final focus = FocusManager.instance;
    final context = focus.highlightMode == FocusHighlightMode.traditional ? focus.primaryFocus?.context : null;
    final next = context != null && context.mounted ? context.findAncestorStateOfType<HintState>() : null;
    if (identical(next, _at)) return;
    if (_at case final last? when last.mounted) last._set(focused: false);
    _at = next?.._set(focused: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
