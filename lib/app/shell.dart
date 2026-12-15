import 'package:flutter/material.dart' show Material, MaterialType;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings/app_settings.dart';
import '../core/theme/theme.dart';
import '../design/grain.dart';
import '../engine/engine_sync.dart';
import '../engine/live_input.dart';
import '../features/automation/automation_state.dart';
import '../features/narration/narration_state.dart';
import '../features/project/project_actions.dart';
import '../features/project/project_lifecycle.dart';
import '../features/recording/recording_state.dart';
import '../features/settings/settings_dialog.dart';
import '../features/transport/transport_bar.dart';
import '../features/transport/transport_state.dart';
import '../features/workspace/hint_bar.dart';
import '../features/workspace/workspace_state.dart';
import '../features/workspace/workspace_view.dart';
import '../model/project_notifier.dart';

/// Main window: transport on top, workspace, hint bar at the bottom.
class Shell extends ConsumerWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    ref.listen<bool>(narrationPrefsProvider.select((p) => p.enabled), (_, on) {
      if (!on && ref.read(narrationPreviewProvider).take != null) ref.read(narrationPreviewProvider.notifier).stop();
    });
    final pn = ref.read(projectProvider.notifier);
    final ws = ref.read(workspaceProvider.notifier);
    final settings = ref.read(settingsProvider.notifier);
    double scale() => ref.read(settingsProvider).uiScale;
    ProjectActions actions() => ProjectActions(context, ref);
    return ProjectLifecycle(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => actions().newProject(),
          const SingleActivator(LogicalKeyboardKey.keyO, control: true): () => actions().open(),
          const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => actions().save(),
          const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true): () => actions().saveAs(),
          const SingleActivator(LogicalKeyboardKey.keyR, control: true): () => actions().exportAudio(),
          for (final p in PanelId.values)
            if (p.key case final key?) SingleActivator(key): () => ws.toggle(p),
          const SingleActivator(LogicalKeyboardKey.space): ref.read(transportProvider.notifier).togglePlayStop,
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): pn.undo,
          const SingleActivator(LogicalKeyboardKey.keyY, control: true): pn.redo,
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): pn.redo,
          const SingleActivator(LogicalKeyboardKey.comma, control: true): () => showMm6SettingsDialog(context),
          const SingleActivator(LogicalKeyboardKey.equal, control: true): () => settings.setUiScale(scale() + 0.05),
          const SingleActivator(LogicalKeyboardKey.minus, control: true): () => settings.setUiScale(scale() - 0.05),
          const SingleActivator(LogicalKeyboardKey.digit0, control: true): () => settings.setUiScale(1.0),
          const SingleActivator(LogicalKeyboardKey.escape): () => ref.read(midiLearnProvider.notifier).cancel(),
        },
        // A scope of its own: a text field that is left (a click next to
        // it) hands the focus to the nearest scope. Inside the shortcuts,
        // they go on working.
        child: const FocusScope(
          autofocus: true,
          child: Material(
            type: MaterialType.transparency,
            child: GrainBackground(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TransportBar(),
                  Expanded(
                    child: Padding(padding: EdgeInsets.all(Sp.x1), child: WorkspaceView()),
                  ),
                  HintBar(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
