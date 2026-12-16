import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/announce.dart';
import '../../core/bidi.dart';
import '../../core/key_combo.dart';
import '../../core/theme/theme.dart';
import '../../design/buttons.dart';
import '../../design/dialog.dart';
import '../../design/icon.dart';
import '../../design/pressable.dart';
import '../../design/spoken.dart';
import '../../engine/live_input.dart' show pianoKeyMap;
import '../../l10n/app_localizations.dart';
import '../browser/browser_model.dart' show nameMatches, searchWords;
import '../narration/narration_prefs.dart';
import '../settings/settings_dialog.dart' show SettingsSection;
import 'commands.dart';
import 'mouse_list.dart';
import 'shortcuts_state.dart';

Future<void> showShortcutsDialog(BuildContext context) => showMm6Dialog<void>(context, (_) => const ShortcutsDialog());

/// All commands with their keys, to look up and to change; and what the
/// mouse does.
class ShortcutsDialog extends ConsumerStatefulWidget {
  const ShortcutsDialog({super.key});

  @override
  ConsumerState<ShortcutsDialog> createState() => _ShortcutsDialogState();
}

class _ShortcutsDialogState extends ConsumerState<ShortcutsDialog> {
  final _search = TextEditingController();
  bool _mouse = false;

  /// The command that waits for a key.
  AppCommand? _recording;

  /// The key just pressed for [_recording] belongs to another command.
  ({KeyCombo key, AppCommand owner})? _taken;

  /// What to say under a command after a key was pressed for it.
  ({AppCommand command, String text})? _note;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _record(AppCommand? c) => setState(() {
    _recording = c;
    _taken = null;
    _note = null;
  });

  void _pressed(AppCommand c, KeyCombo k, {required bool playsNotes}) {
    final l = L10n.of(context);
    if (!ShortcutsNotifier.allowed(k)) {
      final text = l.keysRefused(ownDirection(k.label));
      announce(context, text);
      setState(() {
        _taken = null;
        _note = (command: c, text: text);
      });
      return;
    }
    // Pressed once more: it is meant.
    if (_taken?.key == k) return _assign(c, k, playsNotes: playsNotes);
    var owner = ref.read(shortcutsProvider).ownerOf(k, c);
    // Switched off, narration is not mentioned anywhere.
    if (owner == AppCommand.panelNarration && !ref.read(narrationPrefsProvider).enabled) owner = null;
    if (owner != null) {
      announce(context, l.keysTaken(ownDirection(k.label), commandTitle(l, owner)));
      setState(() {
        _taken = (key: k, owner: owner!);
        _note = null;
      });
      return;
    }
    _assign(c, k, playsNotes: playsNotes);
  }

  void _assign(AppCommand c, KeyCombo k, {bool playsNotes = false}) {
    ref.read(shortcutsProvider.notifier).assign(c, k);
    final l = L10n.of(context);
    final plain = !k.control && !k.alt && !k.meta;
    final note = playsNotes && plain ? l.keysNeedsModifier(ownDirection(k.label)) : null;
    announce(context, note ?? '${commandTitle(l, c)}: ${k.label}');
    setState(() {
      _recording = null;
      _taken = null;
      _note = note == null ? null : (command: c, text: note);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final map = ref.watch(shortcutsProvider);
    final narration = ref.watch(narrationPrefsProvider.select((p) => p.enabled));
    final words = searchWords(_search.text);
    bool found(AppCommand x) {
      if (x == AppCommand.panelNarration && !narration) return false;
      if (words.isEmpty) return true;
      return nameMatches(
        '${commandTitle(l, x)} ${commandGroupTitle(l, x.group)} ${map.keysOf(x).map((k) => k.label).join(' ')}',
        words,
      );
    }

    final groups = [
      for (final g in CommandGroup.values)
        if ([
              for (final x in AppCommand.values)
                if (x.group == g && found(x)) x,
            ]
            case final list when list.isNotEmpty)
          (g, list),
    ];

    return Mm6Dialog(
      title: l.keysTitle,
      closeLabel: l.settingsClose,
      width: 720,
      top: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x3),
        child: Row(
          children: [
            Mm6Segmented<bool>(
              options: [(false, l.keysTabKeyboard), (true, l.keysTabMouse)],
              value: _mouse,
              onChanged: (v) => setState(() => _mouse = v),
            ),
            const SizedBox(width: Sp.x3),
            Expanded(
              child: Mm6TextField(
                controller: _search,
                autofocus: true,
                hintText: l.keysSearch,
                semanticLabel: l.keysSearch,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
      ),
      bottom: _mouse
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: Sp.x4, vertical: Sp.x2),
              child: Row(
                children: [
                  Mm6Button(
                    label: l.keysResetAll,
                    onPressed: map.anyChanged
                        ? () async {
                            final ok = await showConfirmDialog(
                              context,
                              title: l.keysResetAll,
                              message: l.keysResetAllConfirm,
                              okLabel: l.keysResetAll,
                              cancelLabel: l.dialogCancel,
                            );
                            if (!ok || !mounted) return;
                            ref.read(shortcutsProvider.notifier).resetAll();
                            _record(null);
                          }
                        : null,
                  ),
                ],
              ),
            ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Sp.x4, 0, Sp.x4, Sp.x4),
        child: _mouse
            ? MouseList(words: words)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Sp.x8),
                      child: Text(
                        l.keysNoMatch,
                        textAlign: TextAlign.center,
                        style: context.type.sm.copyWith(color: c.text3),
                      ),
                    ),
                  for (final (i, (group, list)) in groups.indexed) ...[
                    SettingsSection(number: i + 1, title: commandGroupTitle(l, group)),
                    for (final x in list)
                      _CommandRow(
                        command: x,
                        keys: map.keysOf(x),
                        changed: map.isChanged(x),
                        recording: _recording == x,
                        taken: _recording == x ? _taken : null,
                        note: _note?.command == x ? _note!.text : null,
                        onRecord: (on) => _record(on ? x : null),
                        onPressed: (k, playsNotes) => _pressed(x, k, playsNotes: playsNotes),
                        onTake: () => _assign(x, _taken!.key),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}

/// A command, its keys, and the buttons to change them.
class _CommandRow extends ConsumerStatefulWidget {
  const _CommandRow({
    required this.command,
    required this.keys,
    required this.changed,
    required this.recording,
    required this.taken,
    required this.note,
    required this.onRecord,
    required this.onPressed,
    required this.onTake,
  });

  final AppCommand command;
  final List<KeyCombo> keys;
  final bool changed;
  final bool recording;
  final ({KeyCombo key, AppCommand owner})? taken;
  final String? note;
  final ValueChanged<bool> onRecord;
  final void Function(KeyCombo key, bool playsNotes) onPressed;
  final VoidCallback onTake;

  @override
  ConsumerState<_CommandRow> createState() => _CommandRowState();
}

class _CommandRowState extends ConsumerState<_CommandRow> {
  final _add = FocusNode(debugLabel: 'add key');

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  /// A key ended the recording: the keyboard goes on where it began.
  void _back() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !widget.recording) _add.requestFocus();
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final c = context.colors;
    final t = context.type;
    final n = ref.read(shortcutsProvider.notifier);
    final _CommandRow(:command, :keys, :changed, :taken, :note, :onRecord) = widget;
    final title = commandTitle(l, command);
    return SpokenGroup(
      label: title,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 28),
              child: Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(title, style: t.body.copyWith(color: c.text1)),
                    ),
                  ),
                  const SizedBox(width: Sp.x2),
                  if (changed)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: Sp.x2),
                      child: Semantics(
                        label: l.keysChanged,
                        child: Container(width: 6, height: 6, color: c.accent),
                      ),
                    ),
                  if (widget.recording)
                    KeyRecorder(
                      onPressed: (k, playsNotes) {
                        widget.onPressed(k, playsNotes);
                        _back();
                      },
                      onCancel: (byKey) {
                        onRecord(false);
                        if (byKey) _back();
                      },
                    )
                  else ...[
                    if (keys.isEmpty) Text(l.keysNone, style: t.sm.copyWith(color: c.text3)),
                    // Keys read left to right, also in a Persian row.
                    for (final k in keys) ...[
                      _KeyChip(label: k.label, onRemove: () => n.remove(command, k)),
                      const SizedBox(width: Sp.x1),
                    ],
                    const SizedBox(width: Sp.x1),
                    Mm6Button(
                      focusNode: _add,
                      icon: Mm6Icons.plus,
                      iconSize: 12,
                      height: 22,
                      minWidth: 22,
                      hint: l.keysAddTo(title),
                      semanticLabel: l.keysAddTo(title),
                      onPressed: keys.length < ShortcutsNotifier.maxKeys ? () => onRecord(true) : null,
                    ),
                  ],
                  const SizedBox(width: Sp.x1),
                  Mm6Button(
                    icon: Mm6Icons.undo,
                    iconSize: 12,
                    height: 22,
                    minWidth: 22,
                    hint: l.keysReset,
                    semanticLabel: '${l.keysReset}: $title',
                    onPressed: changed ? () => n.reset(command) : null,
                  ),
                ],
              ),
            ),
            if (taken != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.x1),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(
                      child: Text(
                        l.keysTaken(ownDirection(taken.key.label), commandTitle(l, taken.owner)),
                        style: t.sm.copyWith(color: c.recordText),
                      ),
                    ),
                    const SizedBox(width: Sp.x2),
                    Mm6Button(
                      label: l.keysUseHere,
                      height: 22,
                      dense: true,
                      onPressed: () {
                        widget.onTake();
                        _back();
                      },
                    ),
                  ],
                ),
              )
            else if (note != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Sp.x1),
                child: Text(
                  note,
                  textAlign: TextAlign.end,
                  style: t.sm.copyWith(color: c.text2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A key as on the keyboard, with a button that takes it away.
class _KeyChip extends StatelessWidget {
  const _KeyChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        height: 22,
        padding: const EdgeInsets.only(left: Sp.x2),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: Radii.controlBr,
          border: Border.all(color: c.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: context.type.mono(11).copyWith(color: c.text1)),
            const SizedBox(width: 2),
            _RemoveKey(label: l.keysRemove(label), onPressed: onRemove),
          ],
        ),
      ),
    );
  }
}

class _RemoveKey extends StatelessWidget {
  const _RemoveKey({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      label: label,
      onPressed: onPressed,
      builder: (context, hover, focused) => Container(
        width: 18,
        height: 20,
        alignment: Alignment.center,
        decoration: focused
            ? BoxDecoration(
                borderRadius: Radii.controlBr,
                border: Border.all(color: c.accent),
              )
            : null,
        child: Mm6Icon(Mm6Icons.close, size: 10, color: hover || focused ? c.text1 : c.text3),
      ),
    );
  }
}

/// Waits for a key combination. While it has the keyboard, every key goes
/// to it: none runs a command or closes the dialog.
class KeyRecorder extends StatefulWidget {
  const KeyRecorder({super.key, required this.onPressed, required this.onCancel});

  /// The combination, and whether its key plays a note while the typing
  /// keys are on.
  final void Function(KeyCombo key, bool playsNotes) onPressed;

  /// Esc ([byKey]), or the keyboard went elsewhere.
  final void Function(bool byKey) onCancel;

  @override
  State<KeyRecorder> createState() => _KeyRecorderState();
}

class _KeyRecorderState extends State<KeyRecorder> {
  final _focus = FocusNode(debugLabel: 'key recorder');

  @override
  void initState() {
    super.initState();
    _focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) announce(context, L10n.of(context).keysPress);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    // Shows the modifiers held so far.
    setState(() {});
    if (e is! KeyDownEvent) return KeyEventResult.handled;
    final k = KeyCombo.pressed(e);
    if (k == null) return KeyEventResult.handled;
    if (k == const KeyCombo(LogicalKeyboardKey.escape)) {
      widget.onCancel(true);
    } else {
      widget.onPressed(k, pianoKeyMap.containsKey(e.physicalKey));
    }
    return KeyEventResult.handled;
  }

  String get _held {
    final kb = HardwareKeyboard.instance;
    return [
      if (kb.isControlPressed) 'Ctrl+',
      if (kb.isAltPressed) 'Alt+',
      if (kb.isShiftPressed) 'Shift+',
      if (kb.isMetaPressed) 'Win+',
    ].join();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = L10n.of(context);
    final held = _held;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      onFocusChange: (has) {
        if (!has) widget.onCancel(false);
      },
      child: Semantics(
        label: l.keysPress,
        excludeSemantics: true,
        child: Container(
          height: 22,
          padding: const EdgeInsets.symmetric(horizontal: Sp.x2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: Radii.controlBr,
            border: Border.all(color: c.accent),
          ),
          child: held.isEmpty
              ? Text(l.keysPress, style: context.type.sm.copyWith(color: c.text2))
              : Text(
                  '$held…',
                  textDirection: TextDirection.ltr,
                  style: context.type.mono(11).copyWith(color: c.text1),
                ),
        ),
      ),
    );
  }
}
