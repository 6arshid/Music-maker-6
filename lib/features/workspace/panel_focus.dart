import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/spoken.dart';

import 'workspace_state.dart';

/// The panel the keyboard was in last; null when it was in none (nothing
/// clicked yet, an effect's window).
final panelFocusProvider = NotifierProvider<PanelFocusNotifier, PanelId?>(PanelFocusNotifier.new);

/// The panel that keys and the Edit menu work on: the one used last, as
/// long as it can be seen.
final activePanelProvider = Provider<PanelId?>((ref) {
  final p = ref.watch(panelFocusProvider);
  return p != null && ref.watch(workspaceProvider.select((w) => w.isShown(p))) ? p : null;
});

/// Holds one focus node per panel. A panel puts its node around the part
/// that takes its arrow keys (a grid, a list), so other parts of the app
/// can send the keyboard there.
class PanelFocusNotifier extends Notifier<PanelId?> {
  late Map<PanelId, FocusNode> _nodes;

  /// Waits for its panel to come up.
  PanelId? _wanted;
  FocusNode? _on;

  /// The app has just sent the keyboard somewhere itself. The click that
  /// led to it must not fetch it back.
  bool get sent => _sent;
  bool _sent = false;

  @override
  PanelId? build() {
    final nodes = _nodes = {for (final p in PanelId.values) p: FocusNode(debugLabel: 'panel ${p.name}')};
    ref.onDispose(() {
      for (final n in nodes.values) {
        n.dispose();
      }
    });
    return null;
  }

  FocusNode nodeOf(PanelId p) => _nodes[p]!;

  /// The keyboard came to [p]; null = to a window that is no panel.
  void used(PanelId? p) => state = p;

  /// Gives [p] (the control [on] in it, or its editor) the keyboard, as
  /// soon as it is on the screen. A dialog that is open keeps it.
  void focus(PanelId p, {FocusNode? on}) {
    state = p;
    _wanted = p;
    _on = on;
    _sent = true;
    // Outlasts the microtasks of a click (see [_PanelFocusState._clicked]).
    scheduleMicrotask(() => scheduleMicrotask(() => scheduleMicrotask(() => _sent = false)));
    arrived(p);
  }

  /// [p] is on the screen.
  void arrived(PanelId p) {
    if (_wanted != p) return;
    final context = nodeOf(p).context;
    if (context == null || !context.mounted) return;
    _wanted = null;
    if (ModalRoute.isCurrentOf(context) ?? true) (_on ?? nodeOf(p)).requestFocus();
  }
}

/// Around a panel (or, with no [id], a window over the panels): a click
/// anywhere in it brings the keyboard there. A window has it from the
/// start; when it closes, it goes back to where it was.
class PanelFocus extends ConsumerStatefulWidget {
  const PanelFocus({super.key, required this.id, this.label, required this.child});

  final PanelId? id;

  /// The name of a window that is no panel, said when it opens.
  final String? label;
  final Widget child;

  @override
  ConsumerState<PanelFocus> createState() => _PanelFocusState();
}

class _PanelFocusState extends ConsumerState<PanelFocus> {
  final _area = FocusNode(debugLabel: 'panel area', canRequestFocus: false, skipTraversal: true);

  /// Where the keyboard goes in a window that is no panel.
  late final _window = FocusNode(debugLabel: 'window', skipTraversal: true);

  PanelFocusNotifier get _focus => ref.read(panelFocusProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.id case final id?) {
        _focus.arrived(id);
      } else if (!_area.hasFocus && (ModalRoute.isCurrentOf(context) ?? true)) {
        _window.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _area.dispose();
    if (widget.id == null) _window.dispose();
    super.dispose();
  }

  /// Waits until what was clicked (a text field, say) has had its chance
  /// to take the keyboard, and a field that was left to give it up: both
  /// happen in the microtasks of this pointer event.
  void _clicked(PointerDownEvent _) => scheduleMicrotask(
    () => scheduleMicrotask(() {
      if (!mounted || _area.hasFocus || _focus.sent) return;
      final id = widget.id;
      if (id == null) {
        _window.requestFocus();
      } else if (_focus.nodeOf(id).context != null) {
        _focus.nodeOf(id).requestFocus();
      } else {
        _focus.used(id);
      }
    }),
  );

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _area,
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (has) {
      if (has && mounted) _focus.used(widget.id);
    },
    child: Listener(
      onPointerDown: _clicked,
      child: FocusTraversalGroup(
        child: widget.id == null
            ? ListenableBuilder(
                listenable: _window,
                builder: (context, child) =>
                    SpokenGroup(label: widget.label ?? '', focused: _window.hasPrimaryFocus, child: child!),
                child: Focus(focusNode: _window, skipTraversal: true, includeSemantics: false, child: widget.child),
              )
            : widget.child,
      ),
    ),
  );
}
