import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../model/clipboard.dart';
import 'commands.dart';

export '../../model/clipboard.dart';

/// What an editor does when a key or a menu asks for a command of
/// [CommandScope.editors] or of its own scope.
abstract interface class EditorCommands {
  /// Whether [c] would do something right now; menus gray it out if not.
  bool can(AppCommand c);

  /// Does it. With nothing to do it on, it does nothing, or says what is
  /// missing in the hint bar.
  void run(AppCommand c);
}

/// What was cut or copied last, in any editor.
final clipboardProvider = NotifierProvider<ClipboardNotifier, Copied?>(ClipboardNotifier.new);

class ClipboardNotifier extends Notifier<Copied?> {
  @override
  Copied? build() => null;

  void put(Copied what) => state = what;
}
