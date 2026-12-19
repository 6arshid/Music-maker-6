import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/os.dart';
import '../core/theme/theme.dart';
import '../design/grain.dart';
import '../design/hint.dart';
import '../design/still.dart';
import '../engine/engine_sync.dart';
import '../engine/live_input.dart';
import '../features/assistant/assistant_chat.dart';
import '../features/assistant/mcp_state.dart';
import '../features/automation/automation_state.dart';
import '../features/browser/file_drop.dart';
import '../features/help/tour_spot.dart';
import '../features/narration/narration_state.dart';
import '../features/plugins/plugin_library.dart';
import '../features/plugins/plugin_state.dart';
import '../features/project/project_lifecycle.dart';
import '../features/recording/recording_state.dart';
import '../features/shortcuts/app_shortcuts.dart';
import '../features/transport/transport_bar.dart';
import '../features/workspace/hint_bar.dart';
import '../features/workspace/workspace_view.dart';

/// Main window: transport on top, workspace, hint bar at the bottom.
class Shell extends ConsumerWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Before the engine starts a plugin, it has to know which it must not.
    ref.watch(pluginLibraryProvider.select((x) => x.supported));
    ref.watch(pluginLinkProvider);
    // The engine follows the project for the whole lifetime of the shell.
    ref.watch(engineSyncProvider);
    // MIDI, computer keyboard and recording follow the selected channel.
    ref.watch(liveInputProvider);
    // Automation: MIDI-controller links, touch, recording, stop commits.
    ref.watch(automationProvider);
    ref.watch(recordingProvider);
    // Takes go on being made while the narration panel is closed. Switched
    // off, nothing of narration goes on in the background.
    ref.listen(narrationJobsProvider, (_, _) {});
    // The assistant goes on while its panel is closed, and AI programs can
    // connect while that is switched on.
    // Neither is in a web page.
    if (!onWeb) {
      ref.listen(assistantChatProvider, (_, _) {});
      ref.listen(mcpServerProvider, (_, _) {});
    }
    ref.listen<bool>(narrationPrefsProvider.select((p) => p.enabled), (_, on) {
      if (!on && ref.read(narrationPreviewProvider).take != null) ref.read(narrationPreviewProvider.notifier).stop();
    });
    return const ProjectLifecycle(
      child: AppShortcuts(
        // A scope of its own: a text field that is left (a click next to
        // it) hands the focus to the nearest scope. Inside the shortcuts,
        // they go on working.
        child: FocusScope(
          autofocus: true,
          child: Material(
            type: MaterialType.transparency,
            child: FocusHints(
              child: GrainBackground(
                child: FileDropArea(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TourSpot(spot: TourPlace.transport, child: TransportBar()),
                      Expanded(
                        child: Padding(padding: EdgeInsets.all(Sp.x1), child: WorkspaceView()),
                      ),
                      TourSpot(
                        spot: TourPlace.hints,
                        child: Still(child: HintBar()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
