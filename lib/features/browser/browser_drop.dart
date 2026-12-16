import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme.dart';
import '../../design/hint.dart';
import 'browser_model.dart';

/// Takes browser rows, and files from outside the app (see `FileDropArea`),
/// dropped on [child]. [accept] picks which entries;
/// while one hovers, the hint bar says what dropping does and (with
/// [frame]) an accent hairline marks the zone. [onHover] follows the
/// pointer (null when it leaves); points are local to [child].
///
/// Several files at once only go to a target with [onDropAll].
class BrowserDropTarget extends ConsumerStatefulWidget {
  const BrowserDropTarget({
    super.key,
    required this.child,
    required this.accept,
    required this.hint,
    required this.onDrop,
    this.onDropAll,
    this.onHover,
    this.frame = true,
  });

  final Widget child;
  final bool Function(BrowserEntry entry) accept;
  final String Function(BrowserEntry entry) hint;
  final void Function(BrowserEntry entry, Offset local) onDrop;
  final void Function(List<BrowserEntry> entries, Offset local)? onDropAll;
  final void Function(BrowserEntry entry, Offset? local)? onHover;
  final bool frame;

  @override
  ConsumerState<BrowserDropTarget> createState() => BrowserDropTargetState();
}

class BrowserDropTargetState extends ConsumerState<BrowserDropTarget> {
  final _key = GlobalKey();
  String? _hint;
  HintNotifier? _hints;

  /// The first of the files from outside that are over this target.
  BrowserEntry? _outside;

  /// Those of [entries] dropping them here would take.
  List<BrowserEntry> wanted(List<BrowserEntry> entries) {
    final taken = entries.where(widget.accept).toList();
    return taken.length > 1 && widget.onDropAll == null ? const [] : taken;
  }

  /// Files from outside are over this target, at [global].
  void offer(List<BrowserEntry> entries, Offset global) {
    final first = entries.first;
    if (_outside != first) {
      setState(() => _outside = first);
      _setHint(widget.hint(first));
    }
    widget.onHover?.call(first, _local(global));
  }

  /// They have left it.
  void withdraw() {
    final was = _outside;
    if (was == null || !mounted) return;
    setState(() => _outside = null);
    _setHint(null);
    widget.onHover?.call(was, null);
  }

  void take(List<BrowserEntry> entries, Offset global) {
    withdraw();
    final at = _local(global);
    if (at == null || entries.isEmpty) return;
    if (entries.length == 1) return widget.onDrop(entries.single, at);
    widget.onDropAll?.call(entries, at);
  }

  Offset? _local(Offset global) {
    final box = _key.currentContext?.findRenderObject() as RenderBox?;
    return box?.globalToLocal(global);
  }

  void _setHint(String? text) {
    final HintNotifier hints = _hints ?? ref.read(hintProvider.notifier);
    _hints = hints;
    if (_hint != null) hints.clear(_hint!);
    _hint = text;
    if (text != null) hints.show(text);
  }

  @override
  void dispose() {
    final text = _hint;
    final hints = _hints;
    if (text != null && hints != null) {
      // The hint bar outlives the zone.
      WidgetsBinding.instance.addPostFrameCallback((_) => hints.clear(text));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DragTarget<BrowserEntry>(
      onWillAcceptWithDetails: (d) {
        final ok = widget.accept(d.data);
        if (ok) _setHint(widget.hint(d.data));
        return ok;
      },
      onMove: (d) {
        if (widget.onHover == null || !widget.accept(d.data)) return;
        widget.onHover!(d.data, _local(d.offset));
      },
      onLeave: (data) {
        _setHint(null);
        if (data != null) widget.onHover?.call(data, null);
      },
      onAcceptWithDetails: (d) {
        _setHint(null);
        widget.onHover?.call(d.data, null);
        final at = _local(d.offset);
        if (at != null) widget.onDrop(d.data, at);
      },
      builder: (context, candidates, _) => MetaData(
        metaData: this,
        behavior: HitTestBehavior.translucent,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            KeyedSubtree(key: _key, child: widget.child),
            if (widget.frame && (candidates.isNotEmpty || _outside != null))
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(border: Border.all(color: c.accent)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
