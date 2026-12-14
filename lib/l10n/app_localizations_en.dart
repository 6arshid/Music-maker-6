// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class L10nEn extends L10n {
  L10nEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Music Maker 6';

  @override
  String get menuFile => 'File';

  @override
  String get menuEdit => 'Edit';

  @override
  String get menuView => 'View';

  @override
  String get menuOptions => 'Options';

  @override
  String get menuHelp => 'Help';

  @override
  String get menuSettings => 'Settings…';

  @override
  String get menuAbout => 'About Music Maker 6';

  @override
  String get menuDesignBoard => 'Design board (debug)';

  @override
  String get menuExit => 'Exit';

  @override
  String get menuResetLayout => 'Reset panel layout';

  @override
  String get panelChannelRack => 'Channel Rack';

  @override
  String get panelPianoRoll => 'Piano Roll';

  @override
  String get panelPlaylist => 'Playlist';

  @override
  String get panelMixer => 'Mixer';

  @override
  String get panelBrowser => 'Browser';

  @override
  String panelBuiltInStage(String stage) {
    return 'This editor is built in stage $stage of the roadmap.';
  }

  @override
  String get panelMaximize => 'Maximize';

  @override
  String get panelRestore => 'Restore';

  @override
  String get panelFloat => 'Float as window';

  @override
  String get panelDock => 'Dock back';

  @override
  String get panelClose => 'Close panel';

  @override
  String panelToggleHint(String panel, String key) {
    return 'Show or hide the $panel ($key)';
  }

  @override
  String get transportPlay => 'Play';

  @override
  String get transportStop => 'Stop';

  @override
  String get transportRecord => 'Record';

  @override
  String get transportPattern => 'PAT';

  @override
  String get transportSong => 'SONG';

  @override
  String get transportModeHint => 'Pattern mode plays the current pattern; Song mode plays the playlist.';

  @override
  String get transportPlayHint => 'Start or pause playback (Space).';

  @override
  String get transportStopHint => 'Stop and return to the start.';

  @override
  String get transportRecordHint => 'Arm recording. Playback then captures notes, automation and audio.';

  @override
  String get transportTempo => 'Tempo';

  @override
  String get transportTempoHint => 'Tempo in BPM, 20–400. Drag vertically, Shift for fine steps, double-click for 130.';

  @override
  String get transportTap => 'TAP';

  @override
  String get transportTapHint => 'Tap at least twice in time to set the tempo.';

  @override
  String get transportTimeHint => 'Song position. Click to switch between bar:beat:tick and minutes:seconds.';

  @override
  String get transportSignature => 'Time signature';

  @override
  String get transportSignatureHint => 'Time signature. Click the top or bottom number to change it.';

  @override
  String get transportMetronome => 'Metronome';

  @override
  String get transportMetronomeHint => 'Metronome click during playback and recording.';

  @override
  String get transportCountIn => 'Count-in';

  @override
  String get transportCountInHint => 'Count one bar in before recording starts.';

  @override
  String get transportLoop => 'Loop';

  @override
  String get transportLoopHint => 'Loop the selected range.';

  @override
  String get transportCpu => 'CPU';

  @override
  String get transportCpuHint => 'Share of the audio deadline the engine uses. Above 100% the sound drops out.';

  @override
  String get transportMemory => 'MEM';

  @override
  String get transportMemoryHint => 'Memory used by Music Maker 6.';

  @override
  String get transportThemeHint => 'Switch between dark and light theme.';

  @override
  String get transportSettingsHint => 'Open settings.';

  @override
  String get hintIdle => 'Point at any control to see what it does.';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsSectionAppearance => 'Appearance';

  @override
  String get settingsSectionAudio => 'Audio';

  @override
  String get settingsSectionNarration => 'VoiceStudio';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageHint => 'Interface language. Changes apply immediately.';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeSystem => 'Match system';

  @override
  String get settingsScale => 'Interface scale';

  @override
  String get settingsScaleHint => 'Scales the whole interface from 80% to 150%.';

  @override
  String get settingsDisplayDigits => 'Digits in time displays';

  @override
  String get settingsDisplayDigitsHint =>
      'Persian interface only: show transport and time readouts with Persian or Latin digits.';

  @override
  String get settingsDigitsPersian => 'Persian';

  @override
  String get settingsDigitsLatin => 'Latin';

  @override
  String get settingsNarrationLater => 'VoiceStudio integration arrives in stage 7.';

  @override
  String get settingsClose => 'Close';

  @override
  String get aboutTitle => 'About';

  @override
  String aboutVersion(String version) {
    return 'Version $version';
  }

  @override
  String get aboutDeveloper => 'Developer';

  @override
  String get aboutEmail => 'Email';

  @override
  String get aboutWebsite => 'Website';

  @override
  String get aboutEngine => 'Audio engine';

  @override
  String aboutEngineValue(String name, String version, String ppq) {
    return '$name $version · $ppq PPQ';
  }

  @override
  String get aboutEngineUnavailable => 'Not loaded';

  @override
  String get aboutLicenses => 'Open-source licenses';

  @override
  String get aboutVoiceStudioCredit =>
      'Narration can use VoiceStudio, a separate open-source project by its own authors. Music Maker 6 is not affiliated with or endorsed by it.';

  @override
  String get aboutVoiceStudioLink => 'VoiceStudio on GitHub';

  @override
  String get aboutCopyright => '© 2026 6arshid. All rights reserved.';

  @override
  String get boardTitle => 'Design board';

  @override
  String get boardColors => 'Colour tokens';

  @override
  String get boardType => 'Typography';

  @override
  String get boardControls => 'Controls';

  @override
  String get boardIcons => 'Icons';

  @override
  String get boardMeters => 'Meters and displays';

  @override
  String get boardPalette => 'Channel palette';

  @override
  String get boardSample => 'Tempo, mixer and pattern';

  @override
  String get langEnglish => 'English';

  @override
  String get langPersian => 'فارسی';

  @override
  String get menuNewProject => 'New project';

  @override
  String get menuUndo => 'Undo';

  @override
  String get menuRedo => 'Redo';

  @override
  String menuUndoWhat(String what) {
    return 'Undo $what';
  }

  @override
  String menuRedoWhat(String what) {
    return 'Redo $what';
  }

  @override
  String get dialogOk => 'OK';

  @override
  String get dialogCancel => 'Cancel';

  @override
  String get transportMasterMeterHint => 'Master output level (peak, RMS and peak hold).';

  @override
  String get audioDevice => 'Output device';

  @override
  String get audioDeviceHint => 'Sound card or output the engine plays through (WASAPI).';

  @override
  String get audioSystemDefault => 'System default';

  @override
  String get audioBufferSize => 'Buffer size';

  @override
  String get audioBufferSizeHint => 'Smaller buffers lower latency but need more CPU headroom.';

  @override
  String get audioBufferDefault => 'Default';

  @override
  String get audioStatus => 'Status';

  @override
  String get audioStarting => 'Starting…';

  @override
  String get audioEngineMissing => 'Audio engine not loaded';

  @override
  String audioRunning(String device, String rate, String latency) {
    return '$device · $rate Hz · $latency';
  }

  @override
  String get audioStopped => 'Stopped';

  @override
  String get audioRestart => 'Restart';

  @override
  String get audioStart => 'Start';

  @override
  String audioError(String error) {
    return 'Device error: $error';
  }

  @override
  String patternName(int n) {
    return 'Pattern $n';
  }

  @override
  String patternCopyName(String name) {
    return '$name copy';
  }

  @override
  String channelCopyName(String name) {
    return '$name copy';
  }

  @override
  String get histSteps => 'Edit steps';

  @override
  String get histStepGraph => 'Edit step values';

  @override
  String get histChannelParam => 'Change channel settings';

  @override
  String get histRenameChannel => 'Rename channel';

  @override
  String get histChannelColor => 'Change channel color';

  @override
  String get histChannelGroup => 'Change channel group';

  @override
  String get histChannelSample => 'Change sample';

  @override
  String get histAddChannel => 'Add channel';

  @override
  String get histCloneChannel => 'Clone channel';

  @override
  String get histDeleteChannel => 'Delete channel';

  @override
  String get histMoveChannel => 'Move channel';

  @override
  String get histFill => 'Fill steps';

  @override
  String get histClear => 'Clear steps';

  @override
  String get histShift => 'Shift steps';

  @override
  String get histAddPattern => 'Add pattern';

  @override
  String get histClonePattern => 'Clone pattern';

  @override
  String get histDeletePattern => 'Delete pattern';

  @override
  String get histRenamePattern => 'Rename pattern';

  @override
  String get histPatternLength => 'Change pattern length';

  @override
  String get histSwing => 'Change swing';

  @override
  String get soundKick => 'Kick';

  @override
  String get soundKickPunch => 'Kick Punch';

  @override
  String get soundSnare => 'Snare';

  @override
  String get soundClap => 'Clap';

  @override
  String get soundRim => 'Rim';

  @override
  String get soundHatClosed => 'Hat Closed';

  @override
  String get soundHatOpen => 'Hat Open';

  @override
  String get soundShaker => 'Shaker';

  @override
  String get soundTomLow => 'Tom Low';

  @override
  String get soundTomMid => 'Tom Mid';

  @override
  String get soundTomHigh => 'Tom High';

  @override
  String get soundCowbell => 'Cowbell';

  @override
  String get soundCrash => 'Crash';

  @override
  String get soundSubBass => 'Sub Bass';

  @override
  String get soundPluck => 'Pluck';

  @override
  String get rackEmpty => 'No channels yet. Add one with “+ Channel”.';

  @override
  String get rackPatternHint => 'Current pattern. The Channel Rack edits and plays this pattern.';

  @override
  String get rackPrevPattern => 'Previous pattern';

  @override
  String get rackNextPattern => 'Next pattern';

  @override
  String get rackAddPattern => 'New pattern';

  @override
  String get rackPatternMenu => 'Pattern options';

  @override
  String get rackRenamePattern => 'Rename pattern…';

  @override
  String get rackClonePattern => 'Clone pattern';

  @override
  String get rackDeletePattern => 'Delete pattern';

  @override
  String get rackSteps => 'Steps';

  @override
  String get rackStepsHint => 'Pattern length in 16th-note steps (scroll or use − / +).';

  @override
  String get rackSwing => 'Swing';

  @override
  String get rackSwingHint => 'Delays every second 16th for a shuffled groove.';

  @override
  String get rackGraphVelocity => 'VEL';

  @override
  String get rackGraphPan => 'PAN';

  @override
  String get rackGraphPitch => 'PITCH';

  @override
  String get rackGraphHint => 'Open the step graph to draw velocity, pan or pitch per step.';

  @override
  String get rackGroupAll => 'All channels';

  @override
  String get rackGroupHint => 'Show only the channels of one group.';

  @override
  String get rackAddChannel => 'Channel';

  @override
  String get rackAddChannelHint => 'Add a channel with a built-in sound or an audio file.';

  @override
  String get rackLoadFile => 'Load audio file…';

  @override
  String get rackBuiltinSounds => 'Built-in sounds';

  @override
  String get rackMuteHint => 'Click to mute, right-click to solo.';

  @override
  String get rackPanHint => 'Channel pan. Drag, Shift for fine, double-click to center.';

  @override
  String get rackVolumeHint => 'Channel volume. Drag, Shift for fine, double-click to reset.';

  @override
  String get rackInsertHint => 'Mixer insert this channel feeds. Drag or scroll; — is the master.';

  @override
  String get rackNameHint =>
      'Press to hear and select. Ctrl-click adds to the selection, double-click opens settings, right-click for options.';

  @override
  String get rackStepsGridHint => 'Click to toggle a step, drag to paint, right-drag to erase.';

  @override
  String rackLoadFailed(String file, String error) {
    return 'Could not load “$file”: $error';
  }

  @override
  String get chSettings => 'Channel settings…';

  @override
  String get chRename => 'Rename…';

  @override
  String get chColor => 'Color';

  @override
  String get chGroup => 'Group';

  @override
  String get chGroupNone => 'No group';

  @override
  String get chGroupNew => 'New group…';

  @override
  String get chFill => 'Fill steps';

  @override
  String get chShiftLeft => 'Shift steps left';

  @override
  String get chShiftRight => 'Shift steps right';

  @override
  String get chClear => 'Clear steps';

  @override
  String get chReplaceSample => 'Replace sample';

  @override
  String get chAddAfter => 'Insert channel below';

  @override
  String get chClone => 'Clone';

  @override
  String get chMoveUp => 'Move up';

  @override
  String get chMoveDown => 'Move down';

  @override
  String get chDelete => 'Delete';

  @override
  String chColorN(int n) {
    return 'Color $n';
  }

  @override
  String chFillEvery(int n) {
    return 'Every $n steps';
  }

  @override
  String chDeleteN(int n) {
    return 'Delete $n channels';
  }

  @override
  String chSettingsTitle(String name) {
    return '$name — channel';
  }

  @override
  String get csSample => 'Sample';

  @override
  String get csPlayback => 'Playback & envelope';

  @override
  String get csFilter => 'Filter';

  @override
  String get csMix => 'Mix';

  @override
  String get csOneShot => 'One-shot';

  @override
  String get csOneShotHint => 'Play the whole sample regardless of note length (drums).';

  @override
  String get csLoop => 'Loop';

  @override
  String get csLoopHint => 'Loop the sample while the note is held.';

  @override
  String get csReverse => 'Reverse';

  @override
  String get csRootKey => 'Root key';

  @override
  String get csRootKeyHint => 'The key at which the sample plays at its original pitch.';

  @override
  String get csPitch => 'Pitch';

  @override
  String get csAttack => 'Attack';

  @override
  String get csDecay => 'Decay';

  @override
  String get csSustain => 'Sustain';

  @override
  String get csRelease => 'Release';

  @override
  String get csCutoff => 'Cutoff';

  @override
  String get csResonance => 'Resonance';

  @override
  String get csVolume => 'Volume';

  @override
  String get csPan => 'Pan';

  @override
  String get csInsert => 'Insert';

  @override
  String get csNoSample => 'No sample';

  @override
  String get filterOff => 'Off';

  @override
  String get filterLp => 'LP';

  @override
  String get filterHp => 'HP';

  @override
  String get filterBp => 'BP';

  @override
  String get filterNotch => 'Notch';

  @override
  String get graphVelocity => 'Velocity';

  @override
  String get graphPan => 'Pan';

  @override
  String get graphPitch => 'Pitch';

  @override
  String get graphHint => 'Drag across the bars to draw values.';

  @override
  String csMissing(String id) {
    return 'Sample not found: $id';
  }

  @override
  String csSampleInfo(String rate, String channels, String seconds) {
    return '$rate Hz · $channels ch · $seconds s';
  }

  @override
  String get hintAudioOff => 'Audio off — open settings';

  @override
  String get hintAudioStatus => 'Audio engine and output device. Click to open audio settings.';
}
