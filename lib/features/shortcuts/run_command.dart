import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notice.dart';
import '../../core/settings/app_settings.dart';
import '../../engine/live_input.dart';
import '../../l10n/app_localizations.dart';
import '../../model/project_notifier.dart';
import '../browser/browser_state.dart' show browserSearchFocusProvider;
import '../channel_rack/rack_commands.dart';
import '../help/quick_guide.dart';
import '../mixer/mixer_commands.dart';
import '../narration/narration_prefs.dart';
import '../piano_roll/piano_roll_commands.dart';
import '../playlist/playlist_commands.dart';
import '../project/history_dialog.dart';
import '../project/project_actions.dart';
import '../settings/settings_dialog.dart';
import '../transport/transport_state.dart';
import '../workspace/panel_focus.dart';
import '../workspace/workspace_state.dart';
import 'commands.dart';
import 'editor_commands.dart';
import 'shortcuts_dialog.dart';
import 'shortcuts_state.dart';

/// The commands of the editor in [panel]; null = it has none.
EditorCommands? editorIn(PanelId? panel, BuildContext context, WidgetRef ref) => switch (panel) {
  PanelId.pianoRoll => PianoRollCommands(ref, L10n.of(context)),
  PanelId.playlist => PlaylistCommands(ref, L10n.of(context)),
  PanelId.channelRack => RackCommands(context, ref),
  PanelId.mixer => MixerCommands(context, ref),
  _ => null,
};

/// Does [c]: the one place behind the keys and the menus.
void runCommand(BuildContext context, WidgetRef ref, AppCommand c) {
  final l = L10n.of(context);
  final transport = ref.read(transportProvider.notifier);
  final project = ref.read(projectProvider.notifier);
  final workspace = ref.read(workspaceProvider.notifier);
  final settings = ref.read(settingsProvider.notifier);
  final notice = ref.read(appNoticeProvider.notifier);
  ProjectActions files() => ProjectActions(context, ref);
  void scaleBy(double d) => settings.setUiScale(ref.read(settingsProvider).uiScale + d);

  switch (c) {
    case AppCommand.newProject:
      files().newProject();
    case AppCommand.openProject:
      files().open();
    case AppCommand.saveProject:
      files().save();
    case AppCommand.saveProjectAs:
      files().saveAs();
    case AppCommand.exportAudio:
      files().exportAudio();
    case AppCommand.importMidi:
      files().importMidi();
    case AppCommand.exportMidi:
      files().exportMidi();

    case AppCommand.undo:
      final what = project.history.undoLabel;
      if (project.undo() && what != null) notice.show(l.menuUndoWhat(what), lasting: AppNotice.brief);
    case AppCommand.redo:
      final what = project.history.redoLabel;
      if (project.redo() && what != null) notice.show(l.menuRedoWhat(what), lasting: AppNotice.brief);
    case AppCommand.history:
      showHistoryDialog(context);

    case AppCommand.panelPlaylist:
      workspace.toggle(PanelId.playlist);
    case AppCommand.panelChannelRack:
      workspace.toggle(PanelId.channelRack);
    case AppCommand.panelPianoRoll:
      workspace.toggle(PanelId.pianoRoll);
    case AppCommand.panelBrowser:
      workspace.toggle(PanelId.browser);
    case AppCommand.panelMixer:
      workspace.toggle(PanelId.mixer);
    case AppCommand.panelAssistant:
      workspace.toggle(PanelId.assistant);
    case AppCommand.panelNarration:
      if (ref.read(narrationPrefsProvider).enabled) workspace.toggle(PanelId.narration);
    case AppCommand.searchSounds:
      workspace.show(PanelId.browser, on: ref.read(browserSearchFocusProvider));
    case AppCommand.maximizePanel:
      final ws = ref.read(workspaceProvider);
      final p = ref.read(activePanelProvider) ?? ws.filling ?? ws.frontTab;
      if (p != null) workspace.toggleMaximize(p);
    case AppCommand.nextPanel:
      workspace.showNext(ref.read(activePanelProvider));
    case AppCommand.previousPanel:
      workspace.showNext(ref.read(activePanelProvider), back: true);
    case AppCommand.interfaceLarger:
      scaleBy(0.05);
    case AppCommand.interfaceSmaller:
      scaleBy(-0.05);
    case AppCommand.interfaceNormal:
      settings.setUiScale(1);
    case AppCommand.settings:
      showMm6SettingsDialog(context);
    case AppCommand.quickGuide:
      showQuickGuide(context);
    case AppCommand.shortcutList:
      showShortcutsDialog(context);

    case AppCommand.playStop:
      transport.togglePlayStop();
    case AppCommand.playPause:
      transport.togglePlay();
    case AppCommand.record:
      transport.toggleRecord();
    case AppCommand.songMode:
      transport.setSongMode(!ref.read(transportProvider).songMode);
    case AppCommand.loop:
      transport.toggleLoop();
    case AppCommand.metronome:
      transport.toggleMetronome();
    case AppCommand.countIn:
      transport.toggleCountIn();
    case AppCommand.tapTempo:
      transport.tap();
    case AppCommand.typingKeyboard:
      ref.read(keyboardPianoProvider.notifier).toggle();
      final on = ref.read(keyboardPianoProvider).enabled;
      final key = ref.read(shortcutsProvider).label(c);
      notice.show(on ? (key == null ? l.typingKeysOn : l.typingKeysOnKey(key)) : l.typingKeysOff);
    case AppCommand.nextPattern || AppCommand.previousPattern:
      project.selectPattern(ref.read(projectProvider).currentPattern + (c == AppCommand.nextPattern ? 1 : -1));
      notice.show(ref.read(projectProvider).pattern.name, lasting: AppNotice.brief);
    case AppCommand.newPattern:
      project.addPattern();
      notice.show(ref.read(projectProvider).pattern.name, lasting: AppNotice.brief);

    default:
      editorIn(ref.read(activePanelProvider), context, ref)?.run(c);
  }
}
