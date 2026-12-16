import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/key_combo.dart';
import '../../design/dropdown.dart';
import '../../design/typing.dart';
import '../../engine/live_input.dart';
import '../automation/automation_state.dart';
import '../workspace/panel_focus.dart';
import 'commands.dart';
import 'run_command.dart';
import 'shortcuts_state.dart';

/// Runs the user's shortcuts for everything below it. Widgets further down
/// see each key first (arrow keys in an editor, a text field's own keys).
class AppShortcuts extends ConsumerWidget {
  const AppShortcuts({super.key, required this.child});

  final Widget child;

  KeyEventResult _onKey(BuildContext context, WidgetRef ref, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final combo = KeyCombo.pressed(e);
    if (combo == null || combo.typesInto(e) && isTyping) return KeyEventResult.ignored;
    if (isMenuKey(e)) return !isTyping && openFocusedMenu() ? KeyEventResult.handled : KeyEventResult.ignored;
    // Keys that play notes do nothing else.
    if (ref.read(keyboardPianoProvider).uses(e)) return KeyEventResult.ignored;
    final command = ref.read(shortcutsProvider).find(combo, ref.read(activePanelProvider));
    if (command == null) {
      if (combo == const KeyCombo(LogicalKeyboardKey.escape) && ref.read(midiLearnProvider) != null) {
        ref.read(midiLearnProvider.notifier).cancel();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // Ctrl+C in a text field is about the text.
    if (command.scope != CommandScope.app && isTyping) return KeyEventResult.ignored;
    if (e is KeyDownEvent || command.repeats) runCommand(context, ref, command);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: (_, e) => _onKey(context, ref, e), child: child);
}
