import 'dart:math' as math;

import 'package:flutter/material.dart' show MenuAnchor, MenuController, MenuItemButton, SubmenuButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'buttons.dart';
import 'hint.dart';
import 'icon.dart';
import 'pressable.dart';

/// One entry of a [Mm6Dropdown] or [Mm6ContextMenu].
class Mm6MenuEntry {
  const Mm6MenuEntry({
    required this.label,
    this.onSelected,
    this.checked = false,
    this.children,
    this.shortcut,
    this.swatch,
  });

  /// A divider-free group header is not supported on purpose: menus stay
  /// flat and scannable.
  final String label;
  final VoidCallback? onSelected;
  final bool checked;

  /// Non-null = submenu.
  final List<Mm6MenuEntry>? children;

  /// Shortcut text shown on the trailing side (display only).
  final String? shortcut;

  /// Colour chip shown instead of the check mark (colour pickers).
  final Color? swatch;
}

/// The widgets of a menu. One that was opened with the [keyboard] has the
/// focus on its checked or first entry.
List<Widget> buildMenuEntries(BuildContext context, List<Mm6MenuEntry> entries, {bool keyboard = false}) {
  final c = context.colors;
  bool usable(Mm6MenuEntry e) => e.children != null || e.onSelected != null;
  final start = math.max(0, entries.indexWhere((e) => e.checked && usable(e)));
  Widget lead(Mm6MenuEntry e) => SizedBox(
    width: 16,
    child: e.swatch != null
        ? Center(
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: e.swatch,
                borderRadius: BorderRadius.circular(2),
                border: e.checked ? Border.all(color: c.text1, width: 1.5) : null,
              ),
            ),
          )
        : e.checked
        ? Mm6Icon(Mm6Icons.check, size: 14, color: c.accentText)
        : null,
  );
  return [
    if (keyboard) _MenuStart(entries.take(start).where(usable).length),
    for (final e in entries)
      if (e.children != null)
        SubmenuButton(leadingIcon: lead(e), menuChildren: buildMenuEntries(context, e.children!), child: Text(e.label))
      else
        MenuItemButton(
          leadingIcon: lead(e),
          trailingIcon: e.shortcut == null
              ? null
              : Text(
                  e.shortcut!,
                  textDirection: TextDirection.ltr,
                  style: context.type.mono(11).copyWith(color: c.text3),
                ),
          onPressed: e.onSelected,
          child: Text(e.label),
        ),
  ];
}

/// Takes the keyboard to the entry with the number [index] when the menu
/// around it opens.
class _MenuStart extends StatefulWidget {
  const _MenuStart(this.index);
  final int index;

  @override
  State<_MenuStart> createState() => _MenuStartState();
}

class _MenuStartState extends State<_MenuStart> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) FocusScope.of(context).traversalDescendants.elementAtOrNull(widget.index)?.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Where a menu opened with the keyboard appears: under the control that
/// has it, in the coordinates of [context].
Offset? focusedCorner(BuildContext context) {
  final at = FocusManager.instance.primaryFocus?.context?.findRenderObject();
  final here = context.findRenderObject();
  if (at is! RenderBox || here is! RenderBox || !at.hasSize) return null;
  final rtl = Directionality.of(context) == TextDirection.rtl;
  return here.globalToLocal(at.localToGlobal(rtl ? at.size.bottomRight(Offset.zero) : at.size.bottomLeft(Offset.zero)));
}

/// Flat select box: label + chevron, opens a hairline menu. With the
/// keyboard on it, Enter opens the menu and up and down go through the
/// options.
class Mm6Dropdown<T> extends StatefulWidget {
  const Mm6Dropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.width = 200,
    this.height = 26,
    this.hint,
    this.mono = false,
    this.semanticLabel,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;
  final double width;
  final double height;
  final String? hint;

  /// Use the mono face (numbers such as buffer sizes).
  final bool mono;

  /// What screen readers call it (default: the hint).
  final String? semanticLabel;

  @override
  State<Mm6Dropdown<T>> createState() => _Mm6DropdownState<T>();
}

class _Mm6DropdownState<T> extends State<Mm6Dropdown<T>> {
  final _menu = MenuController();
  bool _open = false;
  bool _keyboard = false;

  void _toggle({bool keyboard = false}) {
    if (_menu.isOpen) return _menu.close();
    setState(() => _keyboard = keyboard);
    _menu.open();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final step = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0 || e is KeyUpEvent || _menu.isOpen) return KeyEventResult.ignored;
    final options = widget.options;
    final next = options.indexWhere((o) => o.$1 == widget.value) + step;
    if (next >= 0 && next < options.length) widget.onChanged?.call(options[next].$1);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final Widget box;
    final options = widget.options;
    final current = options.where((o) => o.$1 == widget.value).map((o) => o.$2).firstOrNull ?? '—';
    final enabled = widget.onChanged != null && options.isNotEmpty;
    final hint = widget.hint;
    final name = widget.semanticLabel ?? hint ?? '';
    box = MenuAnchor(
      controller: _menu,
      onOpen: () => setState(() => _open = true),
      onClose: () => setState(() => _open = false),
      menuChildren: buildMenuEntries(context, keyboard: _keyboard, [
        for (final o in options)
          Mm6MenuEntry(label: o.$2, checked: o.$1 == widget.value, onSelected: () => widget.onChanged?.call(o.$1)),
      ]),
      child: Pressable(
        label: name,
        value: current,
        hint: hint == name ? null : hint,
        expanded: _open,
        onPressed: enabled ? () => _toggle(keyboard: pressedByKey) : null,
        onKeyEvent: enabled ? _onKey : null,
        builder: (context, _, focused) => Container(
          width: widget.width,
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: Radii.controlBr,
            border: Border.all(color: focused ? c.accent : c.hairline),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  current,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (widget.mono ? t.mono(12) : t.sm).copyWith(color: enabled ? c.text1 : c.text3),
                ),
              ),
              Mm6Icon(Mm6Icons.chevronDown, size: 14, color: c.text2),
            ],
          ),
        ),
      ),
    );
    return hint == null ? box : Hint(message: hint, child: box);
  }
}

/// Whether the button press that is being handled came from a key.
bool get pressedByKey {
  bool down(LogicalKeyboardKey key) => HardwareKeyboard.instance.isLogicalKeyPressed(key);
  return down(LogicalKeyboardKey.enter) || down(LogicalKeyboardKey.numpadEnter) || down(LogicalKeyboardKey.space);
}

/// Wraps [child] so a secondary click (or long press) opens a menu at the
/// pointer, and the menu key or Shift+F10 opens it at the control in it
/// that has the keyboard.
class Mm6ContextMenu extends StatefulWidget {
  const Mm6ContextMenu({super.key, required this.entries, required this.child, this.enabled = true});

  final List<Mm6MenuEntry> Function() entries;
  final Widget child;
  final bool enabled;

  @override
  State<Mm6ContextMenu> createState() => _Mm6ContextMenuState();
}

/// For what has a menu that the menu key opens: the nearest one around the
/// control with the keyboard gets the key.
mixin KeyMenu<T extends StatefulWidget> on State<T> {
  /// false = there is none right now: the next one around it gets the key.
  bool openKeyMenu();
}

/// Opens the menu of what has the keyboard. false = it has none.
bool openFocusedMenu() {
  final at = FocusManager.instance.primaryFocus?.context;
  if (at == null || !at.mounted) return false;
  var opened = false;
  at.visitAncestorElements((e) {
    if (e is StatefulElement && e.state is KeyMenu) opened = (e.state as KeyMenu).openKeyMenu();
    return !opened;
  });
  return opened;
}

class _Mm6ContextMenuState extends State<Mm6ContextMenu> with KeyMenu {
  final _controller = MenuController();
  List<Mm6MenuEntry> _entries = const [];
  bool _keyboard = false;

  @override
  bool openKeyMenu() {
    if (!widget.enabled) return false;
    _open(focusedCorner(context) ?? Offset.zero, keyboard: true);
    return true;
  }

  /// Entries are built when the menu opens, so they show the current state.
  void _open(Offset local, {bool keyboard = false}) {
    setState(() {
      _entries = widget.entries();
      _keyboard = keyboard;
    });
    _controller.open(position: local);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return MenuAnchor(
      controller: _controller,
      menuChildren: buildMenuEntries(context, _entries, keyboard: _keyboard),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onSecondaryTapUp: (d) => _open(d.localPosition),
        onLongPressStart: (d) => _open(d.localPosition),
        child: widget.child,
      ),
    );
  }
}

/// Opens menus for a list or an editor that draws its own rows: hold its
/// state with a key and call [MenuHostState.open].
class MenuHost extends StatefulWidget {
  const MenuHost({super.key, required this.child});

  final Widget child;

  @override
  State<MenuHost> createState() => MenuHostState();
}

class MenuHostState extends State<MenuHost> {
  final _controller = MenuController();
  List<Mm6MenuEntry> _entries = const [];
  bool _keyboard = false;

  void open(Offset local, List<Mm6MenuEntry> entries, {bool keyboard = false}) {
    if (entries.isEmpty) return;
    setState(() {
      _entries = entries;
      _keyboard = keyboard;
    });
    _controller.open(position: local);
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
    controller: _controller,
    menuChildren: buildMenuEntries(context, _entries, keyboard: _keyboard),
    child: widget.child,
  );
}

/// The key next to the right Ctrl key, and what keyboards without it use.
bool isMenuKey(KeyEvent e) =>
    e is KeyDownEvent &&
    (e.logicalKey == LogicalKeyboardKey.contextMenu ||
        e.logicalKey == LogicalKeyboardKey.f10 && HardwareKeyboard.instance.isShiftPressed);

/// A button that opens a menu on click (toolbar "more" / "add" buttons).
class Mm6MenuButton extends StatefulWidget {
  const Mm6MenuButton({
    super.key,
    required this.entries,
    this.icon,
    this.label,
    this.hint,
    this.semanticLabel,
    this.height = 26,
    this.minWidth = 26,
  });

  final List<Mm6MenuEntry> Function() entries;
  final Mm6Icons? icon;
  final String? label;
  final String? hint;
  final String? semanticLabel;
  final double height;
  final double minWidth;

  @override
  State<Mm6MenuButton> createState() => _Mm6MenuButtonState();
}

class _Mm6MenuButtonState extends State<Mm6MenuButton> {
  final _controller = MenuController();
  List<Mm6MenuEntry> _entries = const [];
  bool _open = false;
  bool _keyboard = false;

  /// Entries are built when the menu opens, so they show the current state.
  void _toggle() {
    if (_controller.isOpen) {
      _controller.close();
      return;
    }
    setState(() {
      _entries = widget.entries();
      _keyboard = pressedByKey;
    });
    _controller.open();
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
    controller: _controller,
    onOpen: () => setState(() => _open = true),
    onClose: () => setState(() => _open = false),
    menuChildren: buildMenuEntries(context, _entries, keyboard: _keyboard),
    child: Mm6Button(
      icon: widget.icon,
      label: widget.label,
      hint: widget.hint,
      semanticLabel: widget.semanticLabel ?? widget.label,
      height: widget.height,
      minWidth: widget.minWidth,
      dense: true,
      expanded: _open,
      onPressed: _toggle,
    ),
  );
}
