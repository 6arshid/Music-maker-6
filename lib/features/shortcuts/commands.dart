import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/key_combo.dart';
import '../../l10n/app_localizations.dart';
import '../workspace/workspace_state.dart' show PanelId;

/// Where a command's keys work.
enum CommandScope {
  /// Everywhere in the main window.
  app({}),

  /// In whichever editor has the keyboard.
  editors({PanelId.pianoRoll, PanelId.playlist, PanelId.channelRack}),
  pianoRoll({PanelId.pianoRoll}),
  playlist({PanelId.playlist}),
  channelRack({PanelId.channelRack}),
  mixer({PanelId.mixer});

  const CommandScope(this._panels);
  final Set<PanelId> _panels;

  /// Whether the keys work while the keyboard is in [panel] (null = in
  /// none).
  bool worksIn(PanelId? panel) => this == app || _panels.contains(panel);

  /// Whether one key press could mean a command of this scope and one of
  /// [o]: the same key must not be given to both.
  bool overlaps(CommandScope o) => this == app || o == app || _panels.any(o._panels.contains);
}

/// The sections of the shortcut list.
enum CommandGroup {
  file(CommandScope.app),
  edit(CommandScope.app),
  view(CommandScope.app),
  transport(CommandScope.app),
  editors(CommandScope.editors),
  pianoRoll(CommandScope.pianoRoll),
  playlist(CommandScope.playlist),
  channelRack(CommandScope.channelRack),
  mixer(CommandScope.mixer);

  const CommandGroup(this.scope);
  final CommandScope scope;
}

/// Everything a key can be given to, with its keys out of the box.
/// The names are saved in the settings: do not rename them.
enum AppCommand {
  newProject(CommandGroup.file, [KeyCombo(LogicalKeyboardKey.keyN, control: true)]),
  openProject(CommandGroup.file, [KeyCombo(LogicalKeyboardKey.keyO, control: true)]),
  saveProject(CommandGroup.file, [KeyCombo(LogicalKeyboardKey.keyS, control: true)]),
  saveProjectAs(CommandGroup.file, [KeyCombo(LogicalKeyboardKey.keyS, control: true, shift: true)]),
  exportAudio(CommandGroup.file, [KeyCombo(LogicalKeyboardKey.keyR, control: true)]),
  importMidi(CommandGroup.file, []),
  exportMidi(CommandGroup.file, []),

  undo(CommandGroup.edit, [KeyCombo(LogicalKeyboardKey.keyZ, control: true)], repeats: true),
  redo(CommandGroup.edit, [
    KeyCombo(LogicalKeyboardKey.keyY, control: true),
    KeyCombo(LogicalKeyboardKey.keyZ, control: true, shift: true),
  ], repeats: true),
  history(CommandGroup.edit, [KeyCombo(LogicalKeyboardKey.keyH, control: true)]),

  panelPlaylist(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f5)]),
  panelChannelRack(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f6)]),
  panelPianoRoll(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f7)]),
  panelBrowser(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f8)]),
  panelMixer(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f9)]),
  panelNarration(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f10)]),
  panelAssistant(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f12)]),
  searchSounds(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.keyF, control: true)]),
  maximizePanel(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f11)]),
  nextPanel(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.tab, control: true)], repeats: true),
  previousPanel(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.tab, control: true, shift: true)], repeats: true),
  interfaceLarger(CommandGroup.view, [
    KeyCombo(LogicalKeyboardKey.equal, control: true),
    KeyCombo(LogicalKeyboardKey.numpadAdd, control: true),
  ], repeats: true),
  interfaceSmaller(CommandGroup.view, [
    KeyCombo(LogicalKeyboardKey.minus, control: true),
    KeyCombo(LogicalKeyboardKey.numpadSubtract, control: true),
  ], repeats: true),
  interfaceNormal(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.digit0, control: true)]),
  settings(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.comma, control: true)]),
  quickGuide(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.f1)]),
  shortcutList(CommandGroup.view, [KeyCombo(LogicalKeyboardKey.slash, control: true)]),

  playStop(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.space)]),
  playPause(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.space, control: true)]),
  record(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyR, control: true, shift: true)]),
  songMode(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyL, control: true)]),
  loop(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyL, control: true, shift: true)]),
  metronome(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyM, control: true)]),
  countIn(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyM, control: true, shift: true)]),
  tapTempo(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyT, control: true)]),
  typingKeyboard(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyK, control: true)]),
  nextPattern(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.pageDown, control: true)], repeats: true),
  previousPattern(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.pageUp, control: true)], repeats: true),
  newPattern(CommandGroup.transport, [KeyCombo(LogicalKeyboardKey.keyN, control: true, shift: true)]),

  cut(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.keyX, control: true)]),
  copy(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.keyC, control: true)]),
  paste(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.keyV, control: true)], repeats: true),
  duplicate(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.keyD, control: true)], repeats: true),
  delete(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.delete), KeyCombo(LogicalKeyboardKey.backspace)]),
  selectAll(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.keyA, control: true)]),
  selectNext(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.arrowRight, control: true)], repeats: true),
  selectPrevious(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.arrowLeft, control: true)], repeats: true),
  toolDraw(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.digit1, alt: true)]),
  toolPaint(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.digit2, alt: true)]),
  toolSelect(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.digit3, alt: true)]),
  toolErase(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.digit4, alt: true)]),
  toolSlice(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.digit5, alt: true)]),
  zoomIn(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.equal, alt: true)], repeats: true),
  zoomOut(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.minus, alt: true)], repeats: true),
  zoomFit(CommandGroup.editors, [KeyCombo(LogicalKeyboardKey.digit0, alt: true)]),

  quantize(CommandGroup.pianoRoll, [KeyCombo(LogicalKeyboardKey.keyQ, control: true)]),

  splitClips(CommandGroup.playlist, [KeyCombo(LogicalKeyboardKey.keyE, control: true)]),
  muteClips(CommandGroup.playlist, [KeyCombo(LogicalKeyboardKey.keyM, alt: true)]),
  addMarker(CommandGroup.playlist, [KeyCombo(LogicalKeyboardKey.keyK, alt: true)]),

  muteChannel(CommandGroup.channelRack, [KeyCombo(LogicalKeyboardKey.keyM, alt: true)]),
  soloChannel(CommandGroup.channelRack, [KeyCombo(LogicalKeyboardKey.keyS, alt: true)]),
  channelUp(CommandGroup.channelRack, [KeyCombo(LogicalKeyboardKey.arrowUp, alt: true)], repeats: true),
  channelDown(CommandGroup.channelRack, [KeyCombo(LogicalKeyboardKey.arrowDown, alt: true)], repeats: true),
  channelSettings(CommandGroup.channelRack, [KeyCombo(LogicalKeyboardKey.enter, alt: true)]),
  renameChannel(CommandGroup.channelRack, [KeyCombo(LogicalKeyboardKey.f2)]),

  muteInsert(CommandGroup.mixer, [KeyCombo(LogicalKeyboardKey.keyM, alt: true)]),
  soloInsert(CommandGroup.mixer, [KeyCombo(LogicalKeyboardKey.keyS, alt: true)]),
  renameInsert(CommandGroup.mixer, [KeyCombo(LogicalKeyboardKey.f2)]);

  const AppCommand(this.group, this._keys, {this.repeats = false});

  final CommandGroup group;
  final List<KeyCombo> _keys;

  /// Runs again while the key is held.
  final bool repeats;

  CommandScope get scope => group.scope;

  /// The keys out of the box. A Mac uses Command where the others use
  /// Ctrl.
  List<KeyCombo> get defaultKeys => defaultTargetPlatform == TargetPlatform.macOS
      ? [for (final k in _keys) k.control ? k.copyWith(control: false, meta: true) : k]
      : _keys;
}

/// The command that shows or hides a panel.
AppCommand panelCommand(PanelId p) => switch (p) {
  PanelId.channelRack => AppCommand.panelChannelRack,
  PanelId.pianoRoll => AppCommand.panelPianoRoll,
  PanelId.playlist => AppCommand.panelPlaylist,
  PanelId.mixer => AppCommand.panelMixer,
  PanelId.browser => AppCommand.panelBrowser,
  PanelId.narration => AppCommand.panelNarration,
  PanelId.assistant => AppCommand.panelAssistant,
};

String commandGroupTitle(L10n l, CommandGroup g) => switch (g) {
  CommandGroup.file => l.menuFile,
  CommandGroup.edit => l.menuEdit,
  CommandGroup.view => l.keysGroupView,
  CommandGroup.transport => l.keysGroupTransport,
  CommandGroup.editors => l.keysGroupEditors,
  CommandGroup.pianoRoll => l.panelPianoRoll,
  CommandGroup.playlist => l.panelPlaylist,
  CommandGroup.channelRack => l.panelChannelRack,
  CommandGroup.mixer => l.panelMixer,
};

String commandTitle(L10n l, AppCommand c) => switch (c) {
  AppCommand.newProject => l.cmdNewProject,
  AppCommand.openProject => l.cmdOpenProject,
  AppCommand.saveProject => l.cmdSaveProject,
  AppCommand.saveProjectAs => l.cmdSaveProjectAs,
  AppCommand.exportAudio => l.cmdExportAudio,
  AppCommand.importMidi => l.cmdImportMidi,
  AppCommand.exportMidi => l.cmdExportMidi,
  AppCommand.undo => l.menuUndo,
  AppCommand.redo => l.menuRedo,
  AppCommand.history => l.cmdHistory,
  AppCommand.panelPlaylist => l.panelPlaylist,
  AppCommand.panelChannelRack => l.panelChannelRack,
  AppCommand.panelPianoRoll => l.panelPianoRoll,
  AppCommand.panelBrowser => l.panelBrowser,
  AppCommand.panelMixer => l.panelMixer,
  AppCommand.panelNarration => l.panelNarration,
  AppCommand.panelAssistant => l.panelAssistant,
  AppCommand.searchSounds => l.cmdSearchSounds,
  AppCommand.maximizePanel => l.cmdMaximizePanel,
  AppCommand.nextPanel => l.cmdNextPanel,
  AppCommand.previousPanel => l.cmdPreviousPanel,
  AppCommand.interfaceLarger => l.cmdInterfaceLarger,
  AppCommand.interfaceSmaller => l.cmdInterfaceSmaller,
  AppCommand.interfaceNormal => l.cmdInterfaceNormal,
  AppCommand.settings => l.cmdSettings,
  AppCommand.quickGuide => l.cmdQuickGuide,
  AppCommand.shortcutList => l.keysTitle,
  AppCommand.playStop => l.cmdPlayStop,
  AppCommand.playPause => l.cmdPlayPause,
  AppCommand.record => l.cmdRecord,
  AppCommand.songMode => l.cmdSongMode,
  AppCommand.loop => l.transportLoop,
  AppCommand.metronome => l.transportMetronome,
  AppCommand.countIn => l.transportCountIn,
  AppCommand.tapTempo => l.cmdTapTempo,
  AppCommand.typingKeyboard => l.cmdTypingKeyboard,
  AppCommand.nextPattern => l.rackNextPattern,
  AppCommand.previousPattern => l.rackPrevPattern,
  AppCommand.newPattern => l.rackAddPattern,
  AppCommand.cut => l.cmdCut,
  AppCommand.copy => l.cmdCopy,
  AppCommand.paste => l.cmdPaste,
  AppCommand.duplicate => l.cmdDuplicate,
  AppCommand.delete => l.cmdDelete,
  AppCommand.selectAll => l.cmdSelectAll,
  AppCommand.selectNext => l.cmdSelectNext,
  AppCommand.selectPrevious => l.cmdSelectPrevious,
  AppCommand.toolDraw => l.cmdToolDraw,
  AppCommand.toolPaint => l.cmdToolPaint,
  AppCommand.toolSelect => l.cmdToolSelect,
  AppCommand.toolErase => l.cmdToolErase,
  AppCommand.toolSlice => l.cmdToolSlice,
  AppCommand.zoomIn => l.cmdZoomIn,
  AppCommand.zoomOut => l.cmdZoomOut,
  AppCommand.zoomFit => l.cmdZoomFit,
  AppCommand.quantize => l.prQuantize,
  AppCommand.splitClips => l.cmdSplitClips,
  AppCommand.muteClips => l.cmdMuteClips,
  AppCommand.addMarker => l.cmdAddMarker,
  AppCommand.muteChannel => l.cmdMuteChannel,
  AppCommand.soloChannel => l.cmdSoloChannel,
  AppCommand.channelUp => l.cmdChannelUp,
  AppCommand.channelDown => l.cmdChannelDown,
  AppCommand.channelSettings => l.cmdChannelSettings,
  AppCommand.renameChannel => l.cmdRenameChannel,
  AppCommand.muteInsert => l.cmdMuteInsert,
  AppCommand.soloInsert => l.cmdSoloInsert,
  AppCommand.renameInsert => l.cmdRenameInsert,
};
