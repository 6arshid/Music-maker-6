import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/announce.dart';
import '../core/scrolling.dart';
import '../core/theme/theme.dart';
import 'spoken.dart';

/// A long list with one chosen row. Tab stops at it once; the arrow keys,
/// Page Up and Down, Home and End choose another row and say its name. The
/// mouse clicks rows.
class PickList extends StatefulWidget {
  const PickList({
    super.key,
    required this.label,
    required this.count,
    required this.chosen,
    required this.onChoose,
    required this.nameOf,
    required this.rowBuilder,
    this.rowHeight = 24,
    this.rowsAbove = 4,
    this.autofocus = false,
  });

  /// What the list is called.
  final String label;
  final int count;

  /// -1 = no row is.
  final int chosen;
  final ValueChanged<int> onChoose;

  /// What a row is called.
  final String Function(int index) nameOf;
  final Widget Function(BuildContext context, int index) rowBuilder;
  final double rowHeight;

  /// How many rows are shown before the chosen one at first.
  final int rowsAbove;
  final bool autofocus;

  @override
  State<PickList> createState() => _PickListState();
}

class _PickListState extends State<PickList> {
  late final _scroll = ScrollController(
    initialScrollOffset: widget.chosen <= widget.rowsAbove ? 0 : (widget.chosen - widget.rowsAbove) * widget.rowHeight,
  );
  bool _focused = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _choose(int index) {
    if (widget.count == 0) return;
    final to = index.clamp(0, widget.count - 1);
    if (to == widget.chosen) return;
    final name = widget.nameOf(to);
    widget.onChoose(to);
    announce(context, name);
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final top = to * widget.rowHeight;
    final at = scrollInto(top, top + widget.rowHeight, p.pixels, p.viewportDimension, air: widget.rowHeight);
    _scroll.jumpTo(at.clamp(0.0, p.maxScrollExtent));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (e is KeyUpEvent || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed || kb.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final page = _scroll.hasClients ? (_scroll.position.viewportDimension / widget.rowHeight).floor() - 1 : 10;
    final at = widget.chosen;
    final to = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowDown => at + 1,
      LogicalKeyboardKey.arrowUp => at - 1,
      LogicalKeyboardKey.pageDown => at + page,
      LogicalKeyboardKey.pageUp => at - page,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => widget.count - 1,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    _choose(to);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => SpokenArea(
    label: widget.label,
    child: Focus(
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      onFocusChange: (has) => setState(() => _focused = has),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: Radii.controlBr,
          border: Border.all(color: _focused ? context.colors.accent : const Color(0x00000000)),
        ),
        child: ListView.builder(
          controller: _scroll,
          itemCount: widget.count,
          itemExtent: widget.rowHeight,
          itemBuilder: (context, i) => Spoken(
            label: widget.nameOf(i),
            chosen: i == widget.chosen,
            onTap: () => _choose(i),
            child: MouseRegion(
              cursor: i == widget.chosen ? MouseCursor.defer : SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: () => _choose(i),
                child: ExcludeSemantics(child: widget.rowBuilder(context, i)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
