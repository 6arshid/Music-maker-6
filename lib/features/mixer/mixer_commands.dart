import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../model/project.dart' show masterInsert;
import '../../model/project_notifier.dart';
import '../shortcuts/commands.dart';
import '../shortcuts/editor_commands.dart';
import 'mixer_panel.dart' show renameInsertDialog;
import 'mixer_state.dart';

/// The mixer's commands: they work on the selected strip.
class MixerCommands implements EditorCommands {
  MixerCommands(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  int get _strip => ref.read(mixerSelectionProvider);

  @override
  bool can(AppCommand c) => switch (c) {
    AppCommand.muteInsert || AppCommand.renameInsert => true,
    AppCommand.soloInsert => _strip != masterInsert,
    _ => false,
  };

  @override
  void run(AppCommand c) {
    final pn = ref.read(projectProvider.notifier);
    switch (c) {
      case AppCommand.muteInsert:
        pn.toggleInsertMute(_strip);
      case AppCommand.soloInsert:
        pn.toggleInsertSolo(_strip);
      case AppCommand.renameInsert:
        renameInsertDialog(context, ref, _strip);
      default:
    }
  }
}
