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
  String get transportCpuHint =>
      'Share of the audio deadline the engine uses. Available once the engine runs (stage 1).';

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
  String get settingsAudioLater => 'Audio device selection arrives with the engine in stage 1.';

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
}
