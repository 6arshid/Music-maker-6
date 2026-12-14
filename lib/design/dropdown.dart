import 'package:flutter/material.dart' show MenuAnchor, MenuController, MenuItemButton, SubmenuButton;
import 'package:flutter/widgets.dart';

import '../core/theme/theme.dart';
import 'buttons.dart';
import 'hint.dart';
import 'icon.dart';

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

List<Widget> buildMenuEntries(BuildContext context, List<Mm6MenuEntry> entries) {
  final c = context.colors;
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
    for (final e in entries)
      if (e.children != null)
        SubmenuButton(leadingIcon: lead(e), menuChildren: buildMenuEntries(context, e.children!), child: Text(e.label))
      else
        MenuItemButton(
          leadingIcon: lead(e),
          trailingIcon: e.shortcut == null
              ? null
              : Text(e.shortcut!, style: context.type.mono(11).copyWith(color: c.text3)),
          onPressed: e.onSelected,
          child: Text(e.label),
        ),
  ];
}

/// Flat select box: label + chevron, opens a hairline menu.
class Mm6Dropdown<T> extends StatelessWidget {
  const Mm6Dropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.width = 200,
    this.height = 26,
    this.hint,
    this.mono = false,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;
  final double width;
  final double height;
  final String? hint;

  /// Use the mono face (numbers such as buffer sizes).
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final current = options.where((o) => o.$1 == value).map((o) => o.$2).firstOrNull ?? '—';
    final enabled = onChanged != null && options.isNotEmpty;
    Widget box = MenuAnchor(
      menuChildren: buildMenuEntries(context, [
        for (final o in options)
          Mm6MenuEntry(label: o.$2, checked: o.$1 == value, onSelected: () => onChanged?.call(o.$1)),
      ]),
      builder: (context, controller, _) => Semantics(
        button: true,
        value: current,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: GestureDetector(
            onTap: enabled ? () => controller.isOpen ? controller.close() : controller.open() : null,
            child: Container(
              width: width,
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
              decoration: BoxDecoration(
                color: c.bg,
                borderRadius: Radii.controlBr,
                border: Border.all(color: c.hairline),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      current,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (mono ? t.mono(12) : t.sm).copyWith(color: enabled ? c.text1 : c.text3),
                    ),
                  ),
                  Mm6Icon(Mm6Icons.chevronDown, size: 14, color: c.text2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (hint != null) box = Hint(message: hint!, child: box);
    return box;
  }
}

/// Wraps [child] so a secondary click (or long press) opens a menu at the
/// pointer.
class Mm6ContextMenu extends StatefulWidget {
  const Mm6ContextMenu({super.key, required this.entries, required this.child, this.enabled = true});

  final List<Mm6MenuEntry> Function() entries;
  final Widget child;
  final bool enabled;

  @override
  State<Mm6ContextMenu> createState() => _Mm6ContextMenuState();
}

class _Mm6ContextMenuState extends State<Mm6ContextMenu> {
  final _controller = MenuController();
  List<Mm6MenuEntry> _entries = const [];

  /// Entries are built when the menu opens, so they show the current state.
  void _open(Offset local) {
    setState(() => _entries = widget.entries());
    _controller.open(position: local);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return MenuAnchor(
      controller: _controller,
      menuChildren: buildMenuEntries(context, _entries),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (d) => _open(d.localPosition),
        onLongPressStart: (d) => _open(d.localPosition),
        child: widget.child,
      ),
    );
  }
}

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

  /// Entries are built when the menu opens, so they show the current state.
  void _toggle() {
    if (_controller.isOpen) {
      _controller.close();
      return;
    }
    setState(() => _entries = widget.entries());
    _controller.open();
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
    controller: _controller,
    menuChildren: buildMenuEntries(context, _entries),
    builder: (context, controller, _) => Mm6Button(
      icon: widget.icon,
      label: widget.label,
      hint: widget.hint,
      semanticLabel: widget.semanticLabel ?? widget.label,
      height: widget.height,
      minWidth: widget.minWidth,
      dense: true,
      onPressed: _toggle,
    ),
  );
}
