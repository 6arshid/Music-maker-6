// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class L10nEn extends L10n {
  L10nEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Edner records 6';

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
  String get menuAbout => 'About Edner records 6';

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
  String panelToggleHint(String panel) {
    return 'Show or hide the $panel.';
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
  String get transportPlayHint => 'Start or pause playback.';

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
  String get transportMemoryHint => 'Memory used by Edner records 6.';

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
  String get settingsSectionNarration => 'Narration';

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
  String get aboutThanks => 'Special thanks to Edner Magby for supporting this software.';

  @override
  String get aboutContribute =>
      'Edner records 6 is open source. If you would like to help develop it, you are welcome to work with us in this repository:';

  @override
  String get aboutVoiceStudioCredit =>
      'Narration can use VoiceStudio, a separate open-source project by its own authors. Edner records 6 is not affiliated with or endorsed by it.';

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

  @override
  String get chPianoRoll => 'Piano roll';

  @override
  String get histInstrument => 'Change instrument';

  @override
  String get histNotes => 'Edit notes';

  @override
  String get histRecord => 'Record notes';

  @override
  String get instEdited => 'Edited';

  @override
  String get instSampler => 'Sampler';

  @override
  String get instTrio => 'Trio synth';

  @override
  String get instOrbit => 'Orbit FM';

  @override
  String get instKit => 'Kitbox drums';

  @override
  String get instSoundFont => 'SoundFont player';

  @override
  String get instSoundFontLoad => 'SoundFont player…';

  @override
  String get instPreset => 'Preset';

  @override
  String get instPresetHint => 'Factory sounds. Turning any knob makes the patch your own.';

  @override
  String get kitChoke => 'Choke group';

  @override
  String get kitChokeHint => 'Pads in the same group cut each other (closed hat stops the open hat).';

  @override
  String get kitChokeNone => 'None';

  @override
  String get kitClearPad => 'Empty pad';

  @override
  String get kitEmpty => 'Empty';

  @override
  String get kitSoundHint => 'Sound of the selected pad.';

  @override
  String kitPad(String number, String key) {
    return 'Pad $number · $key';
  }

  @override
  String get lfoOff => 'Off';

  @override
  String get lfoPitch => 'Pitch';

  @override
  String get lfoCutoff => 'Cutoff';

  @override
  String get lfoAmp => 'Volume';

  @override
  String get lfoPan => 'Pan';

  @override
  String get orbitAlgorithm => 'Algorithm';

  @override
  String get orbitFeedback => 'Feedback';

  @override
  String get orbitRatio => 'Ratio';

  @override
  String orbitCarrier(int n) {
    return 'Operator $n · carrier';
  }

  @override
  String orbitModulator(int n) {
    return 'Operator $n · modulator';
  }

  @override
  String get paramAmount => 'Amount';

  @override
  String get paramDetune => 'Detune';

  @override
  String get paramEnvAmount => 'Env amt';

  @override
  String get paramFine => 'Fine';

  @override
  String get paramGain => 'Gain';

  @override
  String get paramGlide => 'Glide';

  @override
  String get paramKeyTrack => 'Key track';

  @override
  String get paramLevel => 'Level';

  @override
  String get paramOctave => 'Octave';

  @override
  String get paramPulseWidth => 'Pulse width';

  @override
  String get paramRate => 'Rate';

  @override
  String get paramSemi => 'Semi';

  @override
  String get paramSpread => 'Spread';

  @override
  String get paramTune => 'Tune';

  @override
  String get paramVelocity => 'Velocity';

  @override
  String get paramVoices => 'Voices';

  @override
  String trioOsc(int n) {
    return 'Oscillator $n';
  }

  @override
  String trioLfo(int n) {
    return 'LFO $n';
  }

  @override
  String get trioUnison => 'Unison';

  @override
  String get trioFilterEnv => 'Filter envelope';

  @override
  String get trioAmpEnv => 'Amp envelope';

  @override
  String get trioOutput => 'Output';

  @override
  String get waveSine => 'Sine';

  @override
  String get waveSaw => 'Saw';

  @override
  String get waveSquare => 'Square';

  @override
  String get waveTriangle => 'Triangle';

  @override
  String get waveNoise => 'Noise';

  @override
  String get waveSampleHold => 'S&H';

  @override
  String get prNoChannel => 'Add a channel to write notes.';

  @override
  String get prTargetHint => 'Channel being edited. MIDI and computer keys play it too.';

  @override
  String get prToolDraw => 'Draw';

  @override
  String get prToolPaint => 'Paint';

  @override
  String get prToolSelect => 'Select';

  @override
  String get prToolErase => 'Erase';

  @override
  String get prToolHint => 'Draw: click adds, drag moves, right edge resizes. Right-click deletes. Ctrl-drag selects.';

  @override
  String get prSnapHint => 'Grid for drawing and moving notes.';

  @override
  String get prSlide => 'Slide';

  @override
  String get prSlideHint => 'New notes glide the sounding note to their pitch instead of starting a new one.';

  @override
  String get prChordHint => 'Chord stamp: each click writes a whole chord.';

  @override
  String get prChordOff => 'Single';

  @override
  String get prScaleHint => 'Highlights the notes of a scale.';

  @override
  String get prGhosts => 'Ghosts';

  @override
  String get prGhostsHint => 'Shows other channels’ notes of this pattern faintly.';

  @override
  String get prTools => 'Tools';

  @override
  String get prToolsHint => 'Work on the selected notes (or all notes).';

  @override
  String get prZoomIn => 'Zoom in (Ctrl+wheel)';

  @override
  String get prZoomOut => 'Zoom out (Ctrl+wheel)';

  @override
  String get prTypingKeys => 'Typing keys';

  @override
  String get prTypingKeysHint =>
      'Play the channel with the computer keyboard: Z–M and Q–U rows, [ and ] change octave.';

  @override
  String prOctave(int n) {
    return 'Oct $n';
  }

  @override
  String get prQuantize => 'Quantize';

  @override
  String get prQuantizeEnds => 'Quantize starts and lengths';

  @override
  String get prQuantizeHalf => 'Quantize 50%';

  @override
  String get prHumanize => 'Humanize';

  @override
  String get prStrumUp => 'Strum up';

  @override
  String get prStrumDown => 'Strum down';

  @override
  String get prArpeggiate => 'Arpeggiate';

  @override
  String get prArpUp => 'Up';

  @override
  String get prArpDown => 'Down';

  @override
  String get prArpUpDown => 'Up and down';

  @override
  String get prArpRandom => 'Random';

  @override
  String get prLegato => 'Legato';

  @override
  String get prOctaveUp => 'Octave up';

  @override
  String get prOctaveDown => 'Octave down';

  @override
  String get prTranspose => 'Transpose notes';

  @override
  String get prToggleSlide => 'Toggle slide';

  @override
  String get prSelectAll => 'Select all';

  @override
  String get prDeleteSelection => 'Delete selected';

  @override
  String get prDeleteNotes => 'Delete notes';

  @override
  String get prDrawNotes => 'Draw notes';

  @override
  String get prMoveNotes => 'Move notes';

  @override
  String get prResizeNotes => 'Resize notes';

  @override
  String get prDuplicate => 'Duplicate notes';

  @override
  String get prEditLane => 'Edit note values';

  @override
  String get prLaneVelocity => 'Vel';

  @override
  String get prLanePan => 'Pan';

  @override
  String get rackMiniRollHint => 'Notes from the piano roll. Click to edit them.';

  @override
  String get scaleChromatic => 'No scale';

  @override
  String get scaleMajor => 'Major';

  @override
  String get scaleMinor => 'Minor';

  @override
  String get scaleHarmonicMinor => 'Harmonic minor';

  @override
  String get scaleDorian => 'Dorian';

  @override
  String get scalePhrygian => 'Phrygian';

  @override
  String get scaleLydian => 'Lydian';

  @override
  String get scaleMixolydian => 'Mixolydian';

  @override
  String get scaleMajorPenta => 'Major pentatonic';

  @override
  String get scaleMinorPenta => 'Minor pentatonic';

  @override
  String get scaleBlues => 'Blues';

  @override
  String get sfLoad => 'Load SoundFont…';

  @override
  String sfLoadFailed(String file, String error) {
    return 'Could not load “$file”: $error';
  }

  @override
  String get sfNone => 'No SoundFont loaded';

  @override
  String sfPresets(String count) {
    return 'Presets ($count)';
  }

  @override
  String get sfLicenseNote =>
      'SoundFonts are your own files; check each font’s license before publishing music made with it.';

  @override
  String get snapNone => 'No snap';

  @override
  String get snapBar => 'Bar';

  @override
  String get snapBeat => 'Beat';

  @override
  String get snapHalfBeat => '1/2 beat';

  @override
  String get snapStep => 'Step';

  @override
  String get snapHalfStep => '1/2 step';

  @override
  String get snapTripletBeat => '1/3 beat';

  @override
  String get snapTripletStep => '1/6 beat';

  @override
  String get midiInput => 'MIDI input';

  @override
  String get midiInputHint => 'Notes play on the channel selected in the rack and record while recording.';

  @override
  String get midiNone => 'None';

  @override
  String get midiRefresh => 'Refresh';

  @override
  String midiOpen(String name) {
    return 'Listening to $name';
  }

  @override
  String get midiClosed => 'No input open';

  @override
  String get midiNoDevices => 'No MIDI devices found';

  @override
  String midiError(String error) {
    return 'MIDI error: $error';
  }

  @override
  String get histAddTrack => 'Add track';

  @override
  String get histDeleteTrack => 'Delete track';

  @override
  String get histRenameTrack => 'Rename track';

  @override
  String get histTrackColor => 'Change track color';

  @override
  String get histTrackSettings => 'Change track settings';

  @override
  String get histMoveTrack => 'Move track';

  @override
  String get histAddClips => 'Add clips';

  @override
  String get histPaintClips => 'Paint clips';

  @override
  String get histMoveClips => 'Move clips';

  @override
  String get histCopyClips => 'Copy clips';

  @override
  String get histResizeClips => 'Resize clips';

  @override
  String get histStretchClips => 'Stretch audio';

  @override
  String get histFadeClips => 'Change fades';

  @override
  String get histDeleteClips => 'Delete clips';

  @override
  String get histSplitClips => 'Split clips';

  @override
  String get histDuplicateClips => 'Duplicate clips';

  @override
  String get histMakeUnique => 'Make clip unique';

  @override
  String get histClipColor => 'Change clip color';

  @override
  String get histMuteClips => 'Mute clips';

  @override
  String get histClipSettings => 'Change clip settings';

  @override
  String get histAddMarker => 'Add marker';

  @override
  String get histRenameMarker => 'Rename marker';

  @override
  String get histMoveMarker => 'Move marker';

  @override
  String get histDeleteMarker => 'Delete marker';

  @override
  String get histLoopRange => 'Set loop range';

  @override
  String trackName(int n) {
    return 'Track $n';
  }

  @override
  String markerName(int n) {
    return 'Marker $n';
  }

  @override
  String get plToolDraw => 'Draw';

  @override
  String get plToolPaint => 'Paint';

  @override
  String get plToolSelect => 'Select';

  @override
  String get plToolSlice => 'Slice';

  @override
  String get plToolErase => 'Erase';

  @override
  String get plToolHint =>
      'Draw: click places the source, drag moves (Shift copies), edges resize, Alt + right edge stretches audio. Paint: drag to repeat. Slice: click cuts. Right-click opens the clip menu.';

  @override
  String get plSnapHint => 'Grid for placing, moving and cutting clips.';

  @override
  String get plSourceHint => 'What a click on a track places: a pattern or an audio file.';

  @override
  String get plSourcePatterns => 'Patterns';

  @override
  String get plSourceAudio => 'Audio files';

  @override
  String get plImportAudio => 'Import audio file…';

  @override
  String get plAddTrack => 'Track';

  @override
  String get plAddTrackHint => 'Add a track at the bottom of the playlist.';

  @override
  String get plAddMarker => 'Marker';

  @override
  String get plAddMarkerHint => 'Add a marker at the play position.';

  @override
  String get plFollow => 'Follow';

  @override
  String get plFollowHint => 'Scroll the view with the play position.';

  @override
  String get plRulerHint =>
      'Click: play from here in song mode. Drag: set the loop range. Right-click: markers and loop.';

  @override
  String get plClearLoop => 'Clear loop range';

  @override
  String get plLoopSelection => 'Loop the selected clips';

  @override
  String get plMarkerHere => 'Add marker here';

  @override
  String get plMarkerRename => 'Rename marker…';

  @override
  String get plMarkerDelete => 'Delete marker';

  @override
  String get plTrackMuteHint => 'Mute this track.';

  @override
  String get plTrackSoloHint => 'Solo this track (other tracks go silent).';

  @override
  String get plTrackHint => 'Double-click to rename, right-click for options.';

  @override
  String get plTrackRename => 'Rename track…';

  @override
  String get plTrackColor => 'Color';

  @override
  String get plTrackInsert => 'Mixer insert (audio clips)';

  @override
  String get plInsertMaster => 'Master';

  @override
  String get plTrackAddBelow => 'Add track below';

  @override
  String get plTrackMoveUp => 'Move up';

  @override
  String get plTrackMoveDown => 'Move down';

  @override
  String get plTrackDelete => 'Delete track';

  @override
  String plTrackDeleteConfirm(String name, String count) {
    return 'Delete “$name” and its $count clips?';
  }

  @override
  String get plDelete => 'Delete';

  @override
  String get plClipProperties => 'Properties…';

  @override
  String get plClipOpenPattern => 'Edit pattern';

  @override
  String get plClipMakeUnique => 'Make unique';

  @override
  String get plClipSplit => 'Split here';

  @override
  String get plClipMute => 'Mute';

  @override
  String get plClipUnmute => 'Unmute';

  @override
  String get plClipColor => 'Color';

  @override
  String get plClipTrackColor => 'Track color';

  @override
  String get plClipDuplicate => 'Duplicate';

  @override
  String get plClipDelete => 'Delete';

  @override
  String get plSelectAll => 'Select all';

  @override
  String get plEmpty =>
      'Choose a pattern or an audio file in the toolbar, then click a track to place it, or drag a sound here from the browser.';

  @override
  String get plAudioTitle => 'Audio clip';

  @override
  String get plAudioFile => 'File';

  @override
  String get plAudioMissing => 'The audio file is missing.';

  @override
  String get plAudioGain => 'Gain';

  @override
  String get plAudioFadeIn => 'Fade in';

  @override
  String get plAudioFadeOut => 'Fade out';

  @override
  String get plAudioPitch => 'Pitch';

  @override
  String get plAudioMode => 'Speed';

  @override
  String get plModeOff => 'Original';

  @override
  String get plModeResample => 'Varispeed';

  @override
  String get plModeStretch => 'Stretch';

  @override
  String get plModeHint =>
      'Original: plays at the recorded speed; pitch changes keep the timing. Varispeed: speed and pitch change together. Stretch: the time ratio changes the length, not the pitch.';

  @override
  String get plAudioRatio => 'Time ratio';

  @override
  String get plAudioTempoLock => 'Follow tempo';

  @override
  String get plAudioTempoLockHint =>
      'Stretches the clip when the project tempo changes. Enter the tempo the audio was recorded at.';

  @override
  String get plAudioSourceBpm => 'Recorded at';

  @override
  String get plAudioNaturalLength => 'Fit length';

  @override
  String get plAudioNaturalLengthHint => 'Sets the clip length to the rest of the recording.';

  @override
  String get plAudioReset => 'Reset';

  @override
  String get plAudioRendering => 'Preparing the stretched audio…';

  @override
  String plAudioInfo(String rate, String channels, String secs) {
    return '$rate Hz · $channels ch · $secs s';
  }

  @override
  String get plUnitDb => 'dB';

  @override
  String get plUnitSemitones => 'st';

  @override
  String get plUnitMs => 'ms';

  @override
  String get plUnitBpm => 'BPM';

  @override
  String get histMixerLevel => 'Change mixer level';

  @override
  String get histMixerSwitch => 'Change mixer switch';

  @override
  String get histMixerRename => 'Rename insert';

  @override
  String get histMixerColor => 'Change insert color';

  @override
  String get histRouting => 'Change routing';

  @override
  String get histAddEffect => 'Add effect';

  @override
  String get histRemoveEffect => 'Remove effect';

  @override
  String get histMoveEffect => 'Move effect';

  @override
  String get histEffectParam => 'Change effect setting';

  @override
  String get histEffectBypass => 'Turn effect on or off';

  @override
  String get mixMaster => 'Master';

  @override
  String mixInsertN(String n) {
    return 'Insert $n';
  }

  @override
  String mixInsertRange(String from, String to) {
    return 'Inserts $from–$to';
  }

  @override
  String get mixFaderHint => 'Fader. Drag or scroll; Shift for fine steps; double-click for 0 dB.';

  @override
  String get mixPan => 'Pan';

  @override
  String get mixWidth => 'Stereo width';

  @override
  String get mixMute => 'Mute';

  @override
  String get mixSolo => 'Solo. Ctrl-click adds to the solo group.';

  @override
  String get mixInvert => 'Invert polarity';

  @override
  String get mixSelectHint => 'Click to select. Double-click to rename. Right-click for more.';

  @override
  String mixRouteHint(String source, String target) {
    return 'Route $source to $target. Right-click: sidechain, route only.';
  }

  @override
  String mixRouteBlocked(String source, String target) {
    return '$target already feeds $source: this route would make a loop.';
  }

  @override
  String get mixSendLevel => 'Send level';

  @override
  String get mixSidechainTo => 'Sidechain to this insert';

  @override
  String get mixAudioTo => 'Send audio to this insert';

  @override
  String get mixRouteOnly => 'Route to this insert only';

  @override
  String get mixRemoveRoute => 'Remove route';

  @override
  String get mixRename => 'Rename…';

  @override
  String get mixRenameTitle => 'Rename insert';

  @override
  String get mixColor => 'Color';

  @override
  String get mixNoColor => 'No color';

  @override
  String get mixEffects => 'Effects';

  @override
  String get mixSlotEmpty => 'Empty';

  @override
  String mixSlotHint(String n) {
    return 'Effect slot $n. Click an empty slot to add an effect; click an effect to open it.';
  }

  @override
  String get mixAddEffect => 'Add effect';

  @override
  String get mixReplaceEffect => 'Replace with';

  @override
  String get mixRemoveEffect => 'Remove';

  @override
  String get mixMoveUp => 'Move up';

  @override
  String get mixMoveDown => 'Move down';

  @override
  String get mixOpenEditor => 'Open editor';

  @override
  String get mixResetEffect => 'Reset to defaults';

  @override
  String get mixEffectPower => 'On / bypass';

  @override
  String get mixSlotMix => 'Slot mix (dry/wet)';

  @override
  String get mixRouting => 'Routing';

  @override
  String get mixSendsTo => 'Sends to';

  @override
  String get mixReceivesFrom => 'Receives from';

  @override
  String get mixNothing => 'Nothing';

  @override
  String get mixNotRouted => 'Not routed: this insert is silent.';

  @override
  String get mixAddRoute => 'Add route';

  @override
  String get mixSidechainTag => 'SC';

  @override
  String get mixSidechainShort => 'sidechain';

  @override
  String get mixMasterNoRoutes => 'The master goes to the audio output.';

  @override
  String get fxCatEqFilter => 'EQ and filter';

  @override
  String get fxCatDynamics => 'Dynamics';

  @override
  String get fxCatSpace => 'Space';

  @override
  String get fxCatModulation => 'Modulation';

  @override
  String get fxCatColor => 'Color';

  @override
  String get fxCatStereo => 'Stereo';

  @override
  String get fxCatAnalysis => 'Analysis';

  @override
  String get fxOn => 'On';

  @override
  String get fxOff => 'Off';

  @override
  String get fxIn => 'In';

  @override
  String get fxOut => 'Out';

  @override
  String get fxKey => 'Key';

  @override
  String get fxGateOpen => 'Open';

  @override
  String get fxGateClosed => 'Closed';

  @override
  String get fxEqHint => 'Drag a point to set frequency and gain; wheel sets Q; double-click turns the band on or off.';

  @override
  String fxBandN(String n) {
    return 'Band $n';
  }

  @override
  String get fxNoSidechain =>
      'No sidechain input. Right-click another insert\'s route button and choose \"Sidechain to this insert\".';

  @override
  String fxSidechainFrom(String names) {
    return 'Sidechain from $names';
  }

  @override
  String get fxTunerNoPitch => 'No clear pitch';

  @override
  String fxTunerCents(String cents) {
    return '$cents cents';
  }

  @override
  String fxLatency(String n) {
    return 'Adds $n samples of latency (oversampled).';
  }

  @override
  String fxWindowHint(String effect, String insert) {
    return '$effect on $insert';
  }

  @override
  String get histAddAutomation => 'Create automation clip';

  @override
  String get histRecordAutomation => 'Record automation';

  @override
  String get histEditAutomation => 'Edit automation';

  @override
  String get histMidiControl => 'MIDI control';

  @override
  String get histMidiLearn => 'Link MIDI controller';

  @override
  String get histMidiForget => 'Remove MIDI link';

  @override
  String get autoCreateClip => 'Create automation clip';

  @override
  String get autoMidiLearn => 'MIDI learn';

  @override
  String autoMidiForget(String source) {
    return 'Forget MIDI link ($source)';
  }

  @override
  String autoMidiCc(String number) {
    return 'CC $number';
  }

  @override
  String get autoMidiPitchBend => 'Pitch bend';

  @override
  String autoMidiLearning(String name) {
    return 'MIDI learn: move a knob, fader or wheel on your MIDI device to control $name.';
  }

  @override
  String get autoMidiCancel => 'Cancel';

  @override
  String autoEditorTitle(String name) {
    return 'Automation · $name';
  }

  @override
  String get autoEditorHint =>
      'Double-click adds a point. Drag points to move them; right-click a point to change its curve or delete it.';

  @override
  String get autoCurveLinear => 'Linear';

  @override
  String get autoCurveStep => 'Step';

  @override
  String get autoCurveSmooth => 'Smooth';

  @override
  String get autoDeletePoint => 'Delete point';

  @override
  String get autoTargetMissing => 'The parameter this clip controlled no longer exists.';

  @override
  String get playlistEditAutomation => 'Edit automation…';

  @override
  String get recFilterHint => 'What recording captures, and punch in/out.';

  @override
  String get recNotes => 'Notes (pattern mode)';

  @override
  String get recAutomation => 'Automation (song mode)';

  @override
  String get recAudio => 'Audio (song mode)';

  @override
  String get recPunch => 'Punch in/out at the loop range';

  @override
  String get histRecordAudio => 'Record audio';

  @override
  String recTakeName(String insert, String n) {
    return '$insert take $n';
  }

  @override
  String get recNoArmed => 'Arm a mixer insert that has an input to record audio.';

  @override
  String get recInputClosed => 'No input device is open. Choose one in Settings › Recording.';

  @override
  String recWriteError(String error) {
    return 'Could not save the recording: $error';
  }

  @override
  String recLostAudio(String ms) {
    return '$ms ms of the recording was lost because saving fell behind; that part is silent.';
  }

  @override
  String get mixInput => 'Input';

  @override
  String get mixInputHint => 'Audio input this insert records and monitors.';

  @override
  String get mixInputNone => 'No input';

  @override
  String mixInputMono(String n) {
    return 'In $n';
  }

  @override
  String mixInputStereo(String a, String b) {
    return 'In $a–$b';
  }

  @override
  String get mixArm => 'Arm for recording';

  @override
  String get mixArmHint => 'Record this insert\'s input into the playlist when recording in song mode.';

  @override
  String get mixMonitor => 'Monitor input';

  @override
  String get mixMonitorHint => 'Hear the input through this insert. Use headphones to avoid feedback.';

  @override
  String get setRecording => 'Recording';

  @override
  String get setInputDevice => 'Input device';

  @override
  String get setInputDeviceHint =>
      'Microphone or audio interface for recording and monitoring. It opens when an insert has an input.';

  @override
  String get setInputNone => 'None';

  @override
  String setInputStatus(String name, String rate, String channels) {
    return '$name · $rate Hz · $channels ch';
  }

  @override
  String get setInputIdle => 'Closed until an insert has an input.';

  @override
  String setInputError(String error) {
    return 'Input error: $error';
  }

  @override
  String get setRecordingsFolder => 'Recordings folder';

  @override
  String get setChooseFolder => 'Choose…';

  @override
  String get setLatency => 'Latency compensation';

  @override
  String setLatencyMeasured(String input, String output) {
    return 'Measured: input $input ms + output $output ms';
  }

  @override
  String get setLatencyUnknown => 'Measured when the input is open.';

  @override
  String get setLatencyOffset => 'Manual offset';

  @override
  String get setLatencyOffsetHint =>
      'Added to the measured latency. Raise it if recordings land late, lower it if early.';

  @override
  String get fileKindAudio => 'Audio files';

  @override
  String get fileKindSoundFont => 'SoundFont';

  @override
  String get fileKindProject => 'Edner records 6 project';

  @override
  String get fileKindMidi => 'MIDI file';

  @override
  String get tplBasic => 'Basic: four drum channels';

  @override
  String get tplEmpty => 'Empty';

  @override
  String get tplBeat => 'Starter beat';

  @override
  String get tplSynths => 'Synths and drums';

  @override
  String get tplVocal => 'Vocal recording';

  @override
  String get tplBass => 'Bass';

  @override
  String get tplKeys => 'Keys';

  @override
  String get tplPad => 'Pad';

  @override
  String get tplLead => 'Lead';

  @override
  String get tplVocalName => 'Vocal';

  @override
  String get tplReverb => 'Reverb';

  @override
  String get tplSaveTitle => 'Save as template';

  @override
  String tplSaved(String name) {
    return 'Template “$name” saved.';
  }

  @override
  String get docUntitled => 'Untitled';

  @override
  String get docUnsavedTitle => 'Unsaved changes';

  @override
  String docUnsavedMessage(String name) {
    return 'Save the changes to “$name” first?';
  }

  @override
  String get docDontSave => 'Don\'t save';

  @override
  String get docSave => 'Save';

  @override
  String get docOpening => 'Opening…';

  @override
  String get docSaving => 'Saving…';

  @override
  String docOpened(String name) {
    return 'Opened “$name”.';
  }

  @override
  String docSaved(String name) {
    return 'Saved “$name”.';
  }

  @override
  String docSavedMissing(String name, String count) {
    return 'Saved “$name”. $count missing files are kept as references only.';
  }

  @override
  String get docReplaceTitle => 'Replace file';

  @override
  String docReplaceMessage(String name) {
    return '“$name” already exists. Replace it?';
  }

  @override
  String get docReplace => 'Replace';

  @override
  String get docOpenFailed => 'Could not open the project';

  @override
  String get docSaveFailed => 'Could not save the project';

  @override
  String docErrNotFound(String path) {
    return 'The file was not found:\n$path';
  }

  @override
  String docErrUnreadable(String name) {
    return '“$name” is damaged or is not a Edner records 6 project.';
  }

  @override
  String docErrNotAProject(String name) {
    return '“$name” is not a Edner records 6 project.';
  }

  @override
  String docErrNewer(String name) {
    return '“$name” was saved by a newer version of Edner records 6. Update the app to open it.';
  }

  @override
  String docErrWrite(String path, String detail) {
    return '$path could not be written.\n$detail';
  }

  @override
  String get missingTitle => 'Missing files';

  @override
  String missingMessage(String count) {
    return '$count files this project uses were not found. Channels and clips that use them stay silent until the files are found.';
  }

  @override
  String get missingNone => 'All files were found.';

  @override
  String get missingSearch => 'Search a folder…';

  @override
  String get missingSearching => 'Searching…';

  @override
  String missingFound(String found, String total) {
    return 'Found $found of $total.';
  }

  @override
  String get historyTitle => 'History';

  @override
  String get historyStart => 'Start';

  @override
  String get historyOlder => 'Older steps (not kept)';

  @override
  String get histRelinkFiles => 'Relink files';

  @override
  String get recoverTitle => 'Recover unsaved work';

  @override
  String recoverMessage(String name, String time) {
    return 'Edner records 6 did not close normally. Unsaved changes to “$name” from $time can be recovered.';
  }

  @override
  String get recoverRecover => 'Recover';

  @override
  String get recoverDiscard => 'Discard';

  @override
  String get recoverLater => 'Not now';

  @override
  String recoverDone(String name) {
    return 'Recovered “$name”. Save it to keep it.';
  }

  @override
  String recoverFailed(String error) {
    return 'The recovered work could not be read: $error';
  }

  @override
  String get menuNewFromTemplate => 'New from template';

  @override
  String get menuOpen => 'Open…';

  @override
  String get menuOpenRecent => 'Open recent';

  @override
  String get menuRecentEmpty => 'No recent projects';

  @override
  String get menuRecentClear => 'Clear list';

  @override
  String get menuSave => 'Save';

  @override
  String get menuSaveAs => 'Save as…';

  @override
  String get menuSaveAsTemplate => 'Save as template…';

  @override
  String get menuDownloadProject => 'Download project';

  @override
  String get webDownload => 'Download';

  @override
  String get webUploadSounds => 'Upload sounds…';

  @override
  String get webUploadSoundsHint => 'Put sounds and SoundFonts from this computer into the browser (under Uploads)';

  @override
  String get menuHistory => 'History…';

  @override
  String get settingsAutosave => 'Autosave';

  @override
  String get settingsAutosaveHint => 'How often unsaved work is kept for recovery after a crash.';

  @override
  String get settingsAutosaveOff => 'Off';

  @override
  String settingsAutosaveMinutes(String n) {
    return '$n min';
  }

  @override
  String get histImportMidi => 'Import MIDI';

  @override
  String get midiDrums => 'Drums';

  @override
  String midiPartName(String n) {
    return 'MIDI channel $n';
  }

  @override
  String get menuImportMidi => 'Import MIDI…';

  @override
  String get menuExportMidi => 'Export MIDI…';

  @override
  String get midiImportTitle => 'Import MIDI';

  @override
  String midiImportSummary(String name, String parts, String notes, String bars) {
    return '“$name”: $parts parts, $notes notes, $bars bars. Each part becomes a channel; all notes go into a new pattern, placed on the playlist.';
  }

  @override
  String midiUseTempo(String tempo) {
    return 'Use the file\'s tempo ($tempo BPM) and time signature';
  }

  @override
  String get midiImport => 'Import';

  @override
  String midiImported(String parts, String notes, String name) {
    return 'Imported $parts parts and $notes notes from “$name”.';
  }

  @override
  String midiReadFailed(String name, String error) {
    return '“$name” could not be read as a MIDI file: $error';
  }

  @override
  String midiNoNotes(String name) {
    return '“$name” has no notes.';
  }

  @override
  String get midiExportTitle => 'Export MIDI';

  @override
  String get midiExportWhat => 'Export the whole song (the playlist) or only the current pattern?';

  @override
  String get midiExportSong => 'Whole song';

  @override
  String midiExportPattern(String name) {
    return 'Pattern “$name”';
  }

  @override
  String midiExported(String name) {
    return 'MIDI file saved: “$name”.';
  }

  @override
  String get midiNothing => 'There are no notes to export (muted channels and tracks are left out).';

  @override
  String midiWriteFailed(String path, String error) {
    return '$path could not be written: $error';
  }

  @override
  String get menuExportAudio => 'Export audio…';

  @override
  String get exportTitle => 'Export audio';

  @override
  String get exportSectionRange => 'Range';

  @override
  String get exportSectionFormat => 'Format';

  @override
  String get exportSectionOptions => 'Options';

  @override
  String get exportSectionOutput => 'Output';

  @override
  String get exportWholeSong => 'Whole song';

  @override
  String get exportLoopRange => 'Loop range';

  @override
  String exportPattern(String name) {
    return 'Pattern “$name”';
  }

  @override
  String get exportEmptySong => 'The playlist is empty, so only the pattern can be exported.';

  @override
  String get exportRepeats => 'Repeats';

  @override
  String exportTimes(String n) {
    return '×$n';
  }

  @override
  String exportLength(String time) {
    return 'Length $time';
  }

  @override
  String exportLengthTail(String time) {
    return 'Length $time, plus the tail';
  }

  @override
  String exportBits(String n) {
    return '$n-bit';
  }

  @override
  String exportBitsFloat(String n) {
    return '$n-bit float';
  }

  @override
  String exportKbps(String n) {
    return '$n kbps';
  }

  @override
  String exportKhz(String n) {
    return '$n kHz';
  }

  @override
  String get exportSampleRate => 'Sample rate';

  @override
  String get exportMp3Checking => 'Looking for ffmpeg…';

  @override
  String get exportMp3Missing => 'MP3 needs ffmpeg, which was not found on this computer.';

  @override
  String get exportNormalize => 'Normalize';

  @override
  String get exportNormalizeHint => 'Sets the level so the loudest peak sits at −0.1 dBFS (−1 dBFS for MP3).';

  @override
  String get exportTail => 'Keep the tail';

  @override
  String get exportTailHint => 'Lets note releases, reverbs and delays ring out after the end.';

  @override
  String get exportStems => 'Stems';

  @override
  String exportStemsHint(String count) {
    return 'Also writes one file per mixer insert in use ($count).';
  }

  @override
  String get exportFolder => 'Folder';

  @override
  String get exportChooseFolder => 'Choose…';

  @override
  String get exportFileName => 'File name';

  @override
  String exportFiles(String list) {
    return 'Files: $list';
  }

  @override
  String exportMoreFiles(String list, String count) {
    return '$list and $count more';
  }

  @override
  String get exportStart => 'Export';

  @override
  String get exportNoFormat => 'Choose at least one format.';

  @override
  String get exportNoName => 'Enter a file name.';

  @override
  String get exportRendering => 'Rendering…';

  @override
  String get exportRenderingTail => 'Rendering the tail…';

  @override
  String get exportEncoding => 'Writing files…';

  @override
  String get exportDone => 'Export finished';

  @override
  String exportDoneSummary(String count, String time, String peak) {
    return '$count files · $time · peak $peak dBFS';
  }

  @override
  String exportGain(String gain) {
    return 'Normalization gain $gain dB.';
  }

  @override
  String get exportClipped => 'The audio went over 0 dBFS and clipped. Turn on Normalize or lower the master.';

  @override
  String get exportSilent => 'The export is silent: nothing played in this range.';

  @override
  String exportFailed(String error) {
    return 'The export failed: $error';
  }

  @override
  String get exportCancelled => 'The export was cancelled.';

  @override
  String get exportShowFolder => 'Show in folder';

  @override
  String get exportReplaceTitle => 'Replace files';

  @override
  String exportReplaceMessage(String names) {
    return 'These files already exist and will be replaced: $names';
  }

  @override
  String get exportEngineMissing => 'The audio engine is not loaded, so nothing can be exported.';

  @override
  String get exportClose => 'Close';

  @override
  String exportNotice(String name) {
    return 'Exported “$name”.';
  }

  @override
  String get browserSearchHint => 'Search';

  @override
  String get browserKeysHint =>
      'Type to search · ↓ to the list · Enter adds · Space previews · drag onto the Channel Rack or the Playlist';

  @override
  String get browserRootBuiltin => 'Built-in sounds';

  @override
  String get browserRootFavorites => 'Favorites';

  @override
  String get browserRootRecordings => 'Recordings';

  @override
  String get browserRootProjects => 'Projects';

  @override
  String get browserAddFolder => 'Add folder…';

  @override
  String get browserAddFolderHint => 'Add a folder of sounds to the browser';

  @override
  String browserFolderExists(String name) {
    return '“$name” is already in the browser';
  }

  @override
  String get browserRemoveFolder => 'Remove from browser';

  @override
  String get browserRefresh => 'Refresh';

  @override
  String get browserCollapseAll => 'Collapse all';

  @override
  String get browserMore => 'More browser commands';

  @override
  String get browserAutoPreview => 'Auto preview';

  @override
  String get browserAutoPreviewHint => 'Auto preview: a click on a sound plays it';

  @override
  String get browserPreview => 'Preview';

  @override
  String get browserPreviewHint => 'Press play to hear it';

  @override
  String get browserStop => 'Stop preview';

  @override
  String get browserVolume => 'Preview volume';

  @override
  String get browserAddToRack => 'Add to Channel Rack';

  @override
  String browserReplaceSample(String name) {
    return 'Replace the sound of “$name”';
  }

  @override
  String get browserUseInPlaylist => 'Place in Playlist';

  @override
  String browserUseInPlaylistNotice(String name) {
    return 'Click in the Playlist to place “$name”';
  }

  @override
  String get browserAddFavorite => 'Add to favorites';

  @override
  String get browserRemoveFavorite => 'Remove from favorites';

  @override
  String get browserShowInFolder => 'Show in folder';

  @override
  String get browserShowInTree => 'Show in browser tree';

  @override
  String get browserOpenProject => 'Open project';

  @override
  String get browserImportMidi => 'Import MIDI';

  @override
  String get browserEmpty => 'Nothing usable here';

  @override
  String get browserNoFavorites => 'Star a file or folder to keep it here';

  @override
  String get browserLoading => 'Reading…';

  @override
  String get browserFolderMissing => 'Folder not found';

  @override
  String browserFolderError(String error) {
    return 'Cannot read: $error';
  }

  @override
  String get browserSearching => 'Searching…';

  @override
  String browserNoResults(String query) {
    return 'Nothing matches “$query”';
  }

  @override
  String browserResults(String count) {
    return '$count found';
  }

  @override
  String browserResultsCapped(String count) {
    return 'First $count shown: type more to narrow it down';
  }

  @override
  String get browserNothingSelected => 'Click a sound to hear it';

  @override
  String browserPreviewFailed(String error) {
    return 'Cannot play: $error';
  }

  @override
  String browserPreviewCut(String duration) {
    return 'first $duration';
  }

  @override
  String get browserMono => 'mono';

  @override
  String get browserStereo => 'stereo';

  @override
  String get browserKindProject => 'Project: double-click to open';

  @override
  String get browserKindMidi => 'MIDI file: double-click to import';

  @override
  String get browserKindSoundFont => 'SoundFont: double-click or drag to add a channel';

  @override
  String get browserBuiltinHint => 'Built-in sound, synthesized by the engine';

  @override
  String browserChannelAdded(String name) {
    return 'Added “$name” to the Channel Rack';
  }

  @override
  String get browserDropAdd => 'Drop to add a channel';

  @override
  String browserDropReplace(String name) {
    return 'Drop to replace the sound of “$name”';
  }

  @override
  String get browserDropPlace => 'Drop to place it on the Playlist';

  @override
  String get panelNarration => 'Narration';

  @override
  String get histNarrationSettings => 'Narration settings';

  @override
  String get histNarrationAddLines => 'Add narration lines';

  @override
  String get histNarrationText => 'Edit narration text';

  @override
  String get histNarrationDeleteLines => 'Delete narration lines';

  @override
  String get histNarrationMoveLine => 'Move narration line';

  @override
  String get histNarrationTake => 'New narration take';

  @override
  String get histNarrationChooseTake => 'Choose narration take';

  @override
  String get histNarrationDeleteTake => 'Delete narration take';

  @override
  String get histNarrationInsert => 'Place narration';

  @override
  String get histNarrationDucking => 'Narration ducking';

  @override
  String get narrTrackName => 'Narrator';

  @override
  String get narrInsertName => 'Narrator';

  @override
  String get narrMusicBusName => 'Music';

  @override
  String get narrEnable => 'Narration panel';

  @override
  String get narrEnableHint =>
      'Speaks your text and places it on a Narrator track. Off: nothing about it shows in the app.';

  @override
  String get narrOff => 'Off';

  @override
  String get narrOn => 'On';

  @override
  String get narrChecking => 'Checking…';

  @override
  String get narrRunning => 'Running';

  @override
  String get narrInstalledOff => 'Installed, not running';

  @override
  String get narrNotInstalled => 'Not installed on this computer';

  @override
  String get narrStartingUp => 'Loading';

  @override
  String narrLaunching(String secs) {
    return 'Starting VoiceStudio… $secs s';
  }

  @override
  String get narrDenied => 'Refuses the API key';

  @override
  String narrNoAnswer(String address) {
    return 'No answer from $address';
  }

  @override
  String get narrStartFailed => 'VoiceStudio did not get ready in time. Its own window may say why.';

  @override
  String get narrStart => 'Start VoiceStudio';

  @override
  String get narrStartShort => 'Start';

  @override
  String get narrStopWaiting => 'Stop waiting';

  @override
  String get narrInstall => 'Install VoiceStudio…';

  @override
  String get narrInstallShort => 'Install…';

  @override
  String get narrCheckAgain => 'Check again';

  @override
  String get narrProgram => 'Program';

  @override
  String get narrProgramHint => 'What Start runs. Found from the installer\'s registry entry and the usual folders.';

  @override
  String get narrProgramNone => 'Not found';

  @override
  String get narrProgramChoose => 'Choose…';

  @override
  String get narrProgramAuto => 'Find automatically';

  @override
  String get narrProgramKind => 'VoiceStudio program';

  @override
  String get narrAddress => 'Address';

  @override
  String get narrAddressHint => 'Where VoiceStudio answers. Empty means this computer, port 3900.';

  @override
  String narrAddressBad(String example) {
    return 'Write an http or https address, for example $example.';
  }

  @override
  String get narrApply => 'Apply';

  @override
  String get narrThisComputer => 'This computer';

  @override
  String get narrApiKey => 'API key';

  @override
  String get narrApiKeyHint =>
      'Only needed when VoiceStudio runs on another computer. Kept in this app\'s settings, on Windows encrypted for your account.';

  @override
  String get narrAboutService =>
      'VoiceStudio is a separate program with its own license (AGPL-3.0). Edner records 6 contains none of it and only talks to it over HTTP.';

  @override
  String narrCatalogInfo(String voices, String presets) {
    return 'Voices: $voices · effect presets: $presets';
  }

  @override
  String narrCatalogFailed(String error) {
    return 'The voices could not be read: $error';
  }

  @override
  String get narrInstTitle => 'Install VoiceStudio';

  @override
  String get narrInstIntro =>
      'VoiceStudio is a separate program by its own authors. Nothing is downloaded or installed until you choose a way below; its own installer does the rest.';

  @override
  String get narrInstSize => 'Disk space';

  @override
  String get narrInstSizeValue => 'About 5 GB; up to 9 GB with an NVIDIA GPU';

  @override
  String get narrInstLicense => 'License';

  @override
  String get narrInstModel => 'Voice model';

  @override
  String get narrInstModelValue =>
      'The default model is for non-commercial use only. Check its license before you publish or sell speech made with it.';

  @override
  String get narrInstSource => 'Source code';

  @override
  String get narrInstAgree => 'I have read this and want to install it';

  @override
  String get narrInstAgreeFirst => 'First confirm what is written above.';

  @override
  String get narrInstMethodInstaller => 'Official installer';

  @override
  String get narrInstAsking => 'Asking GitHub for the latest release…';

  @override
  String narrInstReleaseInfo(String version, String size) {
    return 'Version $version, $size MB. It is checked against the published SHA-256 before you open it.';
  }

  @override
  String narrInstReleaseFailed(String error) {
    return 'GitHub did not give the latest release: $error';
  }

  @override
  String get narrInstDownload => 'Download';

  @override
  String narrInstDownloading(String done, String total) {
    return 'Downloading: $done of $total MB';
  }

  @override
  String get narrInstDownloaded => 'Downloaded and checked:';

  @override
  String get narrInstOpen => 'Open the installer';

  @override
  String get narrInstOpened => 'Follow the installer, then press “Check again”.';

  @override
  String narrInstErrNetwork(String error) {
    return 'The download stopped: $error';
  }

  @override
  String get narrInstErrChecksum => 'The file does not match the published SHA-256, so it was deleted.';

  @override
  String narrInstErrWrite(String error) {
    return 'The file could not be saved: $error';
  }

  @override
  String narrInstErrRun(String error) {
    return 'It could not be started: $error';
  }

  @override
  String get narrInstMethodScript => 'Official script';

  @override
  String get narrInstScriptInfo => 'Runs in a PowerShell window you can see, without administrator rights.';

  @override
  String get narrInstScriptRun => 'Run in PowerShell';

  @override
  String get narrInstScriptAdmin => 'Edner records 6 is running as administrator. Open it normally to run the script.';

  @override
  String get narrInstMethodStore => 'Microsoft Store';

  @override
  String get narrInstStoreInfo => 'The Store downloads and updates it.';

  @override
  String get narrInstStoreOpen => 'Open the Store page';

  @override
  String get narrInstMethodBrew => 'Homebrew';

  @override
  String get narrInstCommands => 'Run this in a terminal:';

  @override
  String get narrInstCopy => 'Copy';

  @override
  String get narrInstCopied => 'Copied';

  @override
  String get narrInstFound => 'VoiceStudio is already on this computer, so there is no need to install it again.';

  @override
  String get narrInstNotYet => 'Not found yet.';

  @override
  String get narrVoice => 'Voice';

  @override
  String get narrVoiceHint => 'The voices of VoiceStudio, your own first. New ones are made there.';

  @override
  String get narrVoiceDefault => 'Default voice';

  @override
  String narrVoiceSample(String name) {
    return '$name (sample)';
  }

  @override
  String narrVoiceMissing(String service, String name) {
    return '$name (not in $service)';
  }

  @override
  String get narrLanguage => 'Language';

  @override
  String get narrLangAuto => 'Auto';

  @override
  String narrLangUnknown(String service, String language) {
    return '$service does not list $language among its languages.';
  }

  @override
  String get narrEffect => 'Effect';

  @override
  String get narrEffectHint =>
      'The effect chain VoiceStudio puts on the speech. The mixer chain of the Narrator insert comes on top.';

  @override
  String get narrFxBroadcast => 'Broadcast';

  @override
  String get narrFxCinematic => 'Cinematic';

  @override
  String get narrFxPodcast => 'Podcast';

  @override
  String get narrFxRaw => 'None (raw)';

  @override
  String get narrFxWarm => 'Warm';

  @override
  String get narrFxBright => 'Bright';

  @override
  String get narrSpeed => 'Speed';

  @override
  String get narrQuality => 'Quality';

  @override
  String get narrQualityHint => 'Steps of the speech model: more is cleaner and slower. 32 is the usual value.';

  @override
  String get narrSeed => 'Seed';

  @override
  String get narrSeedHint => 'The same seed, text and settings give the same reading.';

  @override
  String get narrSeedRandom => 'Random';

  @override
  String get narrSeedFixed => 'Fixed';

  @override
  String narrUnsupported(String service) {
    return '$service does not take this setting.';
  }

  @override
  String get narrScript => 'Text';

  @override
  String get narrScriptPlaceholder => 'Write or paste what the narrator says…';

  @override
  String get narrSplitLines => 'Each line';

  @override
  String get narrSplitSentences => 'Each sentence';

  @override
  String get narrSplitWhole => 'One piece';

  @override
  String get narrSplitHint => 'What becomes a clip of its own.';

  @override
  String get narrAddLines => 'Add to the script';

  @override
  String get narrAddLinesHint => 'Ctrl+Enter adds it too.';

  @override
  String narrPieces(String n) {
    return 'Clips: $n';
  }

  @override
  String get narrEmpty => 'No lines yet. Add text above: every piece becomes one clip with takes of its own.';

  @override
  String narrLineN(String n) {
    return 'Line $n';
  }

  @override
  String get narrGenerate => 'Generate';

  @override
  String get narrGenerateHint => 'Speak this line with the settings above.';

  @override
  String get narrNewTake => 'New take';

  @override
  String get narrNewTakeHint => 'Speaks the line again; the earlier takes stay.';

  @override
  String get narrPlay => 'Play the take';

  @override
  String get narrStop => 'Stop';

  @override
  String get narrPlace => 'Place on the playlist';

  @override
  String get narrPlaceHint => 'Puts the chosen take on the Narrator track, at the playhead or on the next free marker.';

  @override
  String get narrShowPlaced => 'Show on the playlist';

  @override
  String get narrPlacedHint => 'It is on the playlist: another take takes its place there. Click to show it.';

  @override
  String narrTakeN(String n) {
    return 'Take $n';
  }

  @override
  String narrSecs(String n) {
    return '$n s';
  }

  @override
  String narrSeedN(String n) {
    return 'seed $n';
  }

  @override
  String get narrOutdated => 'The text changed after this take.';

  @override
  String narrTooLong(String service, String n) {
    return 'Longer than $n characters: $service refuses it. Split it.';
  }

  @override
  String get narrLineMenu => 'Line options';

  @override
  String get narrMoveUp => 'Move up';

  @override
  String get narrMoveDown => 'Move down';

  @override
  String get narrDeleteLine => 'Delete the line';

  @override
  String get narrUseSeed => 'Use this take\'s seed';

  @override
  String narrDeleteTakeN(String n) {
    return 'Delete take $n';
  }

  @override
  String get narrQueued => 'Waiting in line';

  @override
  String get narrConnecting => 'Sending…';

  @override
  String get narrGenerating => 'Speaking…';

  @override
  String get narrReceiving => 'Receiving…';

  @override
  String narrBusyRetry(String service, String n, String secs) {
    return '$service is busy; attempt $n in $secs s';
  }

  @override
  String narrRemaining(String secs) {
    return 'about $secs s left';
  }

  @override
  String get narrRetry => 'Try again';

  @override
  String get narrDismiss => 'Dismiss';

  @override
  String narrErrOffline(String service) {
    return '$service does not answer.';
  }

  @override
  String narrErrUnauthorized(String service) {
    return '$service refuses the API key. Check it in the settings.';
  }

  @override
  String narrErrRejected(String service, String error) {
    return '$service refused this line: $error';
  }

  @override
  String narrErrBusy(String service) {
    return '$service stayed busy for too long.';
  }

  @override
  String narrErrTimeout(String service) {
    return '$service did not finish in time.';
  }

  @override
  String narrErrBadAudio(String service, String error) {
    return '$service sent something that is not a WAV file ($error).';
  }

  @override
  String narrErrServer(String service, String error) {
    return '$service reported an error: $error';
  }

  @override
  String narrErrSave(String error) {
    return 'The take could not be saved: $error';
  }

  @override
  String narrGenerateAll(String n) {
    return 'Generate all ($n)';
  }

  @override
  String get narrGenerateAllHint => 'Speaks every line that has no take yet or whose text changed since.';

  @override
  String narrPlaceAll(String n) {
    return 'Place all ($n)';
  }

  @override
  String get narrPlaceAllHint => 'Puts every finished line that is not on the playlist yet on the Narrator track.';

  @override
  String narrCancelAll(String n) {
    return 'Cancel all ($n)';
  }

  @override
  String get narrAtPlayhead => 'At the playhead';

  @override
  String get narrAtMarkers => 'On markers';

  @override
  String get narrPlacementHint => 'Where lines go: one after another from the playhead, or one per marker.';

  @override
  String get narrGap => 'Gap';

  @override
  String get narrGapHint => 'Silence between lines placed one after another.';

  @override
  String get narrMore => 'More narration commands';

  @override
  String get narrNewTakesAll => 'New take for every line';

  @override
  String get narrClearScript => 'Delete all lines';

  @override
  String get narrOpenSettings => 'Narration settings…';

  @override
  String narrPlaced(String n, String position) {
    return 'Placed $n from $position';
  }

  @override
  String get narrNoInsert => 'Every mixer insert is in use: there is none free for the narrator or the music bus.';

  @override
  String get narrTakeMissing => 'The file of this take cannot be played.';

  @override
  String get narrDuck => 'Duck the music';

  @override
  String get narrDuckHint => 'While the narrator speaks the music goes down by this amount, and comes back after.';

  @override
  String get narrDuckAmount => 'Ducking amount';

  @override
  String narrDuckBypass(String n) {
    return 'Sources that play straight into the master are not ducked: $n';
  }

  @override
  String get narrDuckFix => 'Send them through the music bus';

  @override
  String get narrShowMixer => 'Show the narrator in the mixer';

  @override
  String get narrTrackHint => 'Narrator track: spoken lines are placed here.';

  @override
  String get narrStartTitle => 'VoiceStudio is not running';

  @override
  String get narrStartMessage =>
      'Start it now? The lines are made as soon as it is ready. It loads its models first, which can take a few minutes.';

  @override
  String get narrStartGo => 'Start and generate';

  @override
  String get menuAll => 'Menu';

  @override
  String get keysTitle => 'Keyboard shortcuts';

  @override
  String get keysGroupView => 'View';

  @override
  String get keysGroupTransport => 'Transport';

  @override
  String get keysGroupEditors => 'In the editors';

  @override
  String get cmdNewProject => 'New project';

  @override
  String get cmdOpenProject => 'Open a project';

  @override
  String get cmdSaveProject => 'Save the project';

  @override
  String get cmdSaveProjectAs => 'Save the project as';

  @override
  String get cmdExportAudio => 'Export audio';

  @override
  String get cmdImportMidi => 'Import MIDI';

  @override
  String get cmdExportMidi => 'Export MIDI';

  @override
  String get cmdHistory => 'History';

  @override
  String get cmdMaximizePanel => 'Maximize or restore the panel';

  @override
  String get cmdNextPanel => 'Next panel';

  @override
  String get cmdPreviousPanel => 'Previous panel';

  @override
  String get cmdInterfaceLarger => 'Larger interface';

  @override
  String get cmdInterfaceSmaller => 'Smaller interface';

  @override
  String get cmdInterfaceNormal => 'Interface at 100%';

  @override
  String get cmdSettings => 'Settings';

  @override
  String get cmdQuickGuide => 'Quick guide';

  @override
  String get cmdPlayStop => 'Play, or stop and rewind';

  @override
  String get cmdPlayPause => 'Play or pause';

  @override
  String get cmdRecord => 'Arm recording';

  @override
  String get cmdSongMode => 'Pattern or song mode';

  @override
  String get cmdTapTempo => 'Tap tempo';

  @override
  String get cmdTypingKeyboard => 'Play notes with the typing keys';

  @override
  String get cmdCut => 'Cut';

  @override
  String get cmdCopy => 'Copy';

  @override
  String get cmdPaste => 'Paste';

  @override
  String get cmdDuplicate => 'Duplicate';

  @override
  String get cmdDelete => 'Delete';

  @override
  String get cmdSelectAll => 'Select all';

  @override
  String get cmdSelectNext => 'Select the next one';

  @override
  String get cmdSelectPrevious => 'Select the previous one';

  @override
  String get cmdToolDraw => 'Draw tool';

  @override
  String get cmdToolPaint => 'Paint tool';

  @override
  String get cmdToolSelect => 'Select tool';

  @override
  String get cmdToolErase => 'Erase tool';

  @override
  String get cmdToolSlice => 'Slice tool';

  @override
  String get cmdZoomIn => 'Zoom in';

  @override
  String get cmdZoomOut => 'Zoom out';

  @override
  String get cmdZoomFit => 'Show everything';

  @override
  String get cmdSplitClips => 'Split at the play position';

  @override
  String get cmdMuteClips => 'Mute or unmute the clips';

  @override
  String get cmdAddMarker => 'Add a marker at the play position';

  @override
  String get cmdMuteChannel => 'Mute the channel';

  @override
  String get cmdSoloChannel => 'Solo the channel';

  @override
  String get cmdChannelUp => 'Move the channel up';

  @override
  String get cmdChannelDown => 'Move the channel down';

  @override
  String get cmdChannelSettings => 'Channel settings';

  @override
  String get menuKeys => 'Keyboard shortcuts…';

  @override
  String get settingsKeys => 'Keyboard shortcuts';

  @override
  String get settingsKeysHint => 'Every command can have keys of your own.';

  @override
  String get settingsKeysOpen => 'Open the list';

  @override
  String get keysTabKeyboard => 'Keyboard';

  @override
  String get keysTabMouse => 'Mouse and fixed keys';

  @override
  String get keysSearch => 'Find a command or a key';

  @override
  String get keysNoMatch => 'Nothing matches.';

  @override
  String get keysNone => 'no key';

  @override
  String keysAddTo(String command) {
    return 'Add a key to “$command”';
  }

  @override
  String keysRemove(String key) {
    return 'Remove $key';
  }

  @override
  String get keysPress => 'Press the keys… (Esc cancels)';

  @override
  String keysTaken(String key, String command) {
    return '$key belongs to “$command”. Press it once more to use it here.';
  }

  @override
  String get keysUseHere => 'Use it here';

  @override
  String keysRefused(String key) {
    return '$key cannot be given to a command: the system or the program itself needs it.';
  }

  @override
  String keysNeedsModifier(String key) {
    return '$key alone plays notes while the typing keys are on. Add Ctrl or Alt to be safe.';
  }

  @override
  String get keysReset => 'Back to the original keys';

  @override
  String get keysResetAll => 'Reset all';

  @override
  String get keysResetAllConfirm => 'Every command goes back to its original keys.';

  @override
  String get keysChanged => 'changed';

  @override
  String get histCutNotes => 'Cut notes';

  @override
  String get histPasteNotes => 'Paste notes';

  @override
  String get histCutClips => 'Cut clips';

  @override
  String get histPasteClips => 'Paste clips';

  @override
  String copiedNotes(String count) {
    return 'Copied: $count notes.';
  }

  @override
  String copiedClips(String count) {
    return 'Copied: $count clips.';
  }

  @override
  String get pasteNothing => 'Nothing has been copied yet.';

  @override
  String get pasteNeedsNotes => 'The clipboard holds playlist clips. Copy notes to paste them here.';

  @override
  String get pasteNeedsClips => 'The clipboard holds notes. Copy clips to paste them here.';

  @override
  String get pasteOtherProject => 'These clips were copied in another project, so they cannot be pasted here.';

  @override
  String get pasteNoRoom => 'There is no room left in this pattern.';

  @override
  String get splitNothing => 'No clip lies under the play position.';

  @override
  String get mouseGroupControls => 'Knobs, faders and buttons';

  @override
  String get mouseGroupEverywhere => 'In every time editor';

  @override
  String get mouseGroupKeys => 'Fixed keys';

  @override
  String get gestureDrag => 'Drag';

  @override
  String get gestureDragUpDown => 'Drag up or down';

  @override
  String get gestureDragEdge => 'Drag the right edge';

  @override
  String get gestureDragEdges => 'Drag an edge';

  @override
  String get gestureWheel => 'Wheel';

  @override
  String get gestureClick => 'Click';

  @override
  String get gestureDoubleClick => 'Double-click';

  @override
  String get gestureRightClick => 'Right-click';

  @override
  String get gestureRightDrag => 'Right-drag';

  @override
  String get gestureMiddleDrag => 'Middle-button drag';

  @override
  String gestureWith(String key, String gesture) {
    return '$key + $gesture';
  }

  @override
  String get gestureRuler => 'Click the ruler';

  @override
  String get gestureRulerDrag => 'Drag on the ruler';

  @override
  String get gestureLed => 'Click the light';

  @override
  String get gestureLedRight => 'Right-click the light';

  @override
  String get gestureName => 'Click the name';

  @override
  String get gestureNameDouble => 'Double-click the name';

  @override
  String get gestureArrows => 'Arrow keys';

  @override
  String get mouseChange => 'Change the value';

  @override
  String get mouseFine => 'Change it in fine steps';

  @override
  String get mouseDefault => 'Back to the default';

  @override
  String get mouseAutomate => 'Automate it or link a MIDI controller';

  @override
  String get mouseScroll => 'Scroll';

  @override
  String get mouseScrollSideways => 'Scroll sideways';

  @override
  String get mouseZoomTime => 'Zoom in and out in time';

  @override
  String get mouseZoomRows => 'Change the height of the rows';

  @override
  String get mousePan => 'Move the view';

  @override
  String get mouseLocate => 'Set the play position';

  @override
  String get mouseLoopRange => 'Set the loop range';

  @override
  String get mouseAddNote => 'Add a note; drag on to place it';

  @override
  String get mouseLength => 'Change the length';

  @override
  String get mouseDeleteNotes => 'Delete notes';

  @override
  String get mouseSelectRegion => 'Select a region';

  @override
  String get mouseAddToSelection => 'Add to the selection';

  @override
  String get mousePlaceClip => 'Place the pattern or sound chosen in the toolbar';

  @override
  String get mouseCopyClip => 'Drag out a copy';

  @override
  String get mouseStretch => 'Stretch the audio';

  @override
  String get mouseOpenClip => 'Open what the clip holds';

  @override
  String get mouseMenu => 'Open its menu';

  @override
  String get mouseSteps => 'Turn a step on or off; drag paints';

  @override
  String get mouseStepsErase => 'Erase steps';

  @override
  String get mouseMute => 'Mute';

  @override
  String get mouseSolo => 'Solo';

  @override
  String get mousePlayChannel => 'Select the channel and hear it';

  @override
  String get mouseOpenInstrument => 'Open the instrument';

  @override
  String get keyMoveSelection => 'Move the selected notes or clips; up and down change the key or the track';

  @override
  String get keyOctave => 'Move the selected notes by an octave';

  @override
  String get keyEscape => 'Drop the selection, cancel, close a window';

  @override
  String get keyTab => 'Next or previous control';

  @override
  String get keyEnter => 'Press the control that has the keyboard';

  @override
  String get keyPiano => 'Play notes while the typing keys are on; [ and ] change the octave';

  @override
  String get selectChannelFirst => 'Select a channel first.';

  @override
  String get typingKeysOn => 'The typing keys play notes now.';

  @override
  String typingKeysOnKey(String key) {
    return 'The typing keys play notes now. $key turns that off.';
  }

  @override
  String get typingKeysOff => 'The typing keys no longer play notes.';

  @override
  String get menuGuide => 'Quick guide';

  @override
  String get guideIntro => 'From silence to a finished track. Every step shows where things are.';

  @override
  String get guideShow => 'Show me';

  @override
  String get guideStart => 'Start';

  @override
  String get guideBeat => 'Make a beat';

  @override
  String guideBeatText(String key) {
    return 'Every row in the Channel Rack is a sound. Click its steps to turn them on, then press $key to play and to stop.';
  }

  @override
  String get guideSounds => 'Add sounds';

  @override
  String get guideSoundsText =>
      '“Channel” in the Channel Rack adds two synths, a drum machine or a built-in sound. Your own files are in the Browser: click one to hear it, then drag it into the Channel Rack or the Playlist.';

  @override
  String get guideMelody => 'Write a melody';

  @override
  String get guideMelodyText =>
      'Select a channel and open the Piano Roll. A click adds a note, its right edge sets the length, a right-click deletes it.';

  @override
  String get guideSong => 'Arrange the song';

  @override
  String get guideSongText =>
      'Place your patterns on the tracks of the Playlist. The first one switches playback from PAT to SONG; PAT plays a single pattern again.';

  @override
  String get guideMix => 'Mix it';

  @override
  String get guideMixText =>
      'Give each channel an insert number in the Channel Rack (drag the small display). In the Mixer that insert gets its level, its pan and up to ten effects.';

  @override
  String get guideMove => 'Make it move, record yourself';

  @override
  String get guideMoveText =>
      'Right-click any knob to automate it. Arm the red button and play: notes, knob moves and the microphone are recorded.';

  @override
  String get guideNarration => 'Let a voice speak';

  @override
  String get guideNarrationText =>
      'Write the text in the Narration panel, choose a voice and generate. The takes go to the Narrator track, and the music steps back by itself.';

  @override
  String get guideSave => 'Save and export';

  @override
  String guideSaveText(String key) {
    return '$key keeps everything in one file, sounds included. “Export audio” in the File menu makes WAV, FLAC or MP3 of it.';
  }

  @override
  String get guideHelp => 'The bar at the bottom explains whatever the pointer is on.';

  @override
  String get zoomFitHint => 'Show everything';

  @override
  String get plPasteHere => 'Paste here';

  @override
  String get chCopyNotes => 'Copy notes';

  @override
  String get windowClose => 'Close window';

  @override
  String get windowCloseHint => 'Close the window (Esc).';

  @override
  String get chPianoRollHint => 'Open the notes of this channel in the piano roll.';

  @override
  String get cmdSearchSounds => 'Search the sounds';

  @override
  String get cmdRenameChannel => 'Rename the channel';

  @override
  String get cmdMuteInsert => 'Mute the insert';

  @override
  String get cmdSoloInsert => 'Solo the insert';

  @override
  String get cmdRenameInsert => 'Rename the insert';

  @override
  String get keyRackChannel => 'Select the channel above or below (with Shift as well)';

  @override
  String get keyRackStep => 'Go to a step of the selected channels';

  @override
  String get keyRackToggle => 'Turn that step on or off';

  @override
  String get gestureRoute => 'Click the route button of another insert';

  @override
  String get gestureRouteRight => 'Right-click it';

  @override
  String get mouseSelectStrip => 'Select the insert';

  @override
  String get mouseRename => 'Rename it';

  @override
  String get mouseRoute => 'Send the selected insert there';

  @override
  String get mouseSidechain => 'Sidechain, or only this route';

  @override
  String get keyStrip => 'Select the insert beside it';

  @override
  String get keyStripVolume => 'Move its fader (with Shift in fine steps)';

  @override
  String get mouseBrowserPlay => 'Play the sound; open or close a folder';

  @override
  String get mouseBrowserDrag => 'Put the sound into the Channel Rack or the Playlist';

  @override
  String get mouseBrowserUse => 'Add the sound to the Channel Rack; open a project';

  @override
  String get keyBrowserPlay => 'Play or stop the sound';

  @override
  String get keyBrowserTree => 'Go through the list; left and right close and open folders';

  @override
  String get paramPulseWidthShort => 'Pulse w.';

  @override
  String get paramResonanceShort => 'Reso';

  @override
  String get typeValue => 'Type a value…';

  @override
  String get typeValueBad => 'That is not a number this control understands.';

  @override
  String get spokenAudible => 'Audible';

  @override
  String get spokenAudibleSolo => 'Audible, solo';

  @override
  String get transportPosition => 'Position';

  @override
  String get transportBeatsPerBar => 'Beats per bar';

  @override
  String get transportBeatUnit => 'Beat unit';

  @override
  String mixSlotName(String n) {
    return 'Effect slot $n';
  }

  @override
  String get spokenChannels => 'Channels';

  @override
  String get spokenStrips => 'Mixer strips';

  @override
  String get spokenTransport => 'Transport';

  @override
  String get spokenStatus => 'Status';

  @override
  String spokenMuted(String name) {
    return '$name, muted';
  }

  @override
  String spokenMissing(String name) {
    return '$name, file not found';
  }

  @override
  String spokenNotes(String n) {
    return '$n notes';
  }

  @override
  String stepN(String n) {
    return 'Step $n';
  }

  @override
  String mixSlotMenu(String n) {
    return 'Menu of effect slot $n';
  }

  @override
  String get plTrackSolo => 'Solo';

  @override
  String get spokenSounds => 'Sounds and files';

  @override
  String spokenOpen(String name) {
    return '$name, open';
  }

  @override
  String spokenClosed(String name) {
    return '$name, closed';
  }

  @override
  String get browserClearSearch => 'Clear the search';

  @override
  String get settingsContrast => 'Contrast';

  @override
  String get settingsContrastHint =>
      'High: stronger texts and lines. It is always on while Windows uses a contrast theme.';

  @override
  String get settingsContrastNormal => 'Normal';

  @override
  String get settingsContrastHigh => 'High';

  @override
  String get spokenClips => 'Clips';

  @override
  String spokenNotesOf(String name) {
    return 'Notes of $name';
  }

  @override
  String get spokenCurve => 'Points of the curve';

  @override
  String spokenBar(String bar) {
    return 'bar $bar';
  }

  @override
  String spokenBeat(String bar, String beat) {
    return 'bar $bar, beat $beat';
  }

  @override
  String spokenStep(String bar, String beat, String step) {
    return 'bar $bar, beat $beat, step $step';
  }

  @override
  String spokenLengthBars(String n) {
    return '$n bars long';
  }

  @override
  String spokenLengthSteps(String n) {
    return '$n steps long';
  }

  @override
  String get spokenSlide => 'slide';

  @override
  String spokenClipCount(String n) {
    return '$n clips';
  }

  @override
  String spokenFrom(String what, String where) {
    return '$what, from $where';
  }

  @override
  String spokenPoint(String n, String what) {
    return 'Point $n: $what';
  }

  @override
  String get spokenPointDeleted => 'Point deleted';

  @override
  String get keyTypeValue => 'Type a value (knobs and faders)';

  @override
  String get keyChange => 'Change the value of the control that has the keyboard';

  @override
  String get keyDefault => 'Back to the default value';

  @override
  String get keyMenuKey => 'Menu key / Shift+F10';

  @override
  String get keyMenuOpen => 'Open the menu of what has the keyboard or is selected';

  @override
  String get keySoloLight => 'Solo, with the keyboard on the mute light';

  @override
  String get autoKeysHint =>
      'Left and right go through the points, with Shift they move the point. Up and down change the value, Enter adds a point, Delete removes it.';

  @override
  String get keyPointSelect => 'Previous or next point';

  @override
  String get keyPointValue => 'Change the value of the point';

  @override
  String get keyPointAdd => 'Add a point after it';

  @override
  String get mousePointAdd => 'Add or delete a point';

  @override
  String get mousePointMove => 'Move a point';

  @override
  String get keyPointMove => 'Move the point in time';

  @override
  String get keyOpenClip => 'Open the selected clip';

  @override
  String get mouseGroupAutomation => 'Automation window';

  @override
  String get nameSnap => 'Snap';

  @override
  String get nameTarget => 'Channel';

  @override
  String get nameChord => 'Chord';

  @override
  String get nameScaleRoot => 'Root of the scale';

  @override
  String get nameScale => 'Scale';

  @override
  String get menuSampleSong => 'Open the sample song';

  @override
  String get tplSong => 'Sample song';

  @override
  String get tplDrums => 'Drums';

  @override
  String get tplArp => 'Arpeggio';

  @override
  String get tplMelody => 'Melody';

  @override
  String get tplBell => 'Bell';

  @override
  String get tplEcho => 'Echo';

  @override
  String get songBeat => 'Beat';

  @override
  String get songFill => 'Drum fill';

  @override
  String songPart(String part, String section) {
    return '$part: $section';
  }

  @override
  String get songIntro => 'Intro';

  @override
  String get songVerse => 'Verse';

  @override
  String get songTheme => 'Theme';

  @override
  String get songBreak => 'Break';

  @override
  String get songFinale => 'Finale';

  @override
  String get songEnding => 'Ending';

  @override
  String get songFilterOpens => 'Pad: filter opens';

  @override
  String get songAutomation => 'Automation';

  @override
  String songOpened(String key) {
    return 'The sample song is open. $key plays it.';
  }

  @override
  String get guideSampleHint => 'A finished song made only with this app: hear it, take it apart, change it';

  @override
  String get setStorage => 'Storage';

  @override
  String get setStorageMedia => 'Sounds from opened projects';

  @override
  String get setStorageMediaHint =>
      'Copies taken out of project files. They come back when the project is opened again.';

  @override
  String get setStorageTakes => 'Narration takes';

  @override
  String get setStorageTakesHint => 'Voice files that were generated. Only those that no project uses are deleted.';

  @override
  String get setStorageMeasuring => 'Measuring…';

  @override
  String setStorageAllUsed(String size) {
    return '$size, all in use';
  }

  @override
  String setStorageUnused(String size, String unused) {
    return '$size, $unused not needed';
  }

  @override
  String get setStorageEmpty => 'Nothing stored';

  @override
  String get setStorageClear => 'Delete what is not needed';

  @override
  String setStorageFreed(String size) {
    return '$size freed.';
  }

  @override
  String get setStorageOther => 'Another window of Edner records 6 is open. Close it to free space.';

  @override
  String setStorageUnreadable(String name) {
    return '“$name” cannot be read, so the files it may use are kept.';
  }

  @override
  String get setStorageTakesTitle => 'Delete unused takes?';

  @override
  String setStorageTakesMessage(String count, String size) {
    return '$count takes ($size) are in no project that Edner records 6 knows: not in the open one, its undo steps, the recent ones or the projects folder. They cannot be brought back.';
  }

  @override
  String get setStorageDelete => 'Delete';

  @override
  String fileDropOpen(String name) {
    return 'Drop to open the project “$name”';
  }

  @override
  String fileDropMidi(String name) {
    return 'Drop to import the MIDI file “$name”';
  }

  @override
  String get setErrorLog => 'Error log';

  @override
  String get setErrorLogHint => 'Errors of the app are noted in a file on this computer. Nothing is sent anywhere.';

  @override
  String get setErrorLogEmpty => 'No errors';

  @override
  String get instPlugin => 'Plug-in';

  @override
  String get plugInstall => 'Install a plug-in';

  @override
  String get plugInstallHint =>
      'VST3, CLAP and VST2 files (.vst3, .clap, .dll), or the ZIP file they came in. You can also drop them on the window.';

  @override
  String get plugInstallPick => 'Choose file…';

  @override
  String get fileKindPlugin => 'Plug-ins and installers';

  @override
  String get plugInstalling => 'Installing…';

  @override
  String plugInstallDone(String names) {
    return 'Installed: $names';
  }

  @override
  String get plugInstallFailed => 'Not everything was installed';

  @override
  String plugInstallNothing(String file) {
    return '$file: there is no plug-in for Windows in it.';
  }

  @override
  String plugInstallArchive(String file) {
    return '$file could not be unpacked. It is damaged, or protected with a password.';
  }

  @override
  String plugInstallWrite(String file, String why) {
    return '$file could not be copied: $why If the plug-in is in use, restart the app and try again.';
  }

  @override
  String get plugOld => 'a 32-bit plug-in. Only 64-bit ones can be used; its maker may have a newer version.';

  @override
  String get plugInstallerTitle => 'This is an installer';

  @override
  String plugInstallerMessage(String file) {
    return '$file is a program that installs a plug-in by itself. Start it only if you trust where it came from. When it has finished, choose “Look for plug-ins”.';
  }

  @override
  String get plugInstallerStart => 'Start the installer';

  @override
  String get plugInstallerRunning => 'When the installer has finished: Settings › Plug-ins › Look for plug-ins.';

  @override
  String plugInstallerFailed(String file) {
    return '$file could not be started.';
  }

  @override
  String fileDropPlugin(String name) {
    return 'Drop to install the plug-in “$name”';
  }

  @override
  String get listSeparator => ', ';

  @override
  String get plugTitle => 'Plug-ins';

  @override
  String get plugOpenWindow => 'Open its window';

  @override
  String get plugOpenWindowHint => 'The plug-in\'s own window, next to the app.';

  @override
  String plugWindowFailed(String name, String why) {
    return '$name could not open its window: $why';
  }

  @override
  String get plugParameters => 'Plug-in parameters';

  @override
  String get plugTryAgain => 'Try again';

  @override
  String get plugStartAnyway => 'Start it anyway';

  @override
  String get plugLoading => 'Starting…';

  @override
  String get plugMissing => 'This plug-in is not installed on this computer. The project keeps its settings.';

  @override
  String get plugBlocked => 'The app went down while this plug-in was being started, so it was not started again.';

  @override
  String plugFailed(String why) {
    return 'The plug-in did not start: $why';
  }

  @override
  String plugLatency(String samples) {
    return 'Latency: $samples samples';
  }

  @override
  String plugLatencyMs(String samples, String ms) {
    return 'Latency: $samples samples ($ms ms)';
  }

  @override
  String get plugLatencyHint => 'What the plug-in needs to look ahead. The mixer delays everything else to match.';

  @override
  String get plugSearch => 'Find a parameter';

  @override
  String get plugNoParams => 'This plug-in has no parameters to show.';

  @override
  String get plugNoMatch => 'No parameter has that name.';

  @override
  String get plugMenuNone => 'No plug-ins found';

  @override
  String get plugMenuScan => 'Look for plug-ins';

  @override
  String get plugLooking => 'Looking for plug-ins…';

  @override
  String plugFound(String count) {
    return 'Plug-ins found: $count';
  }

  @override
  String get plugNever => 'Not looked for yet';

  @override
  String get plugScan => 'Look for plug-ins';

  @override
  String get plugScanHint => 'A process of its own opens each file, so a broken plug-in cannot harm the app.';

  @override
  String get plugScanAll => 'Look at every file again';

  @override
  String plugScanning(String done, String total, String file) {
    return '$done of $total: $file';
  }

  @override
  String get plugStop => 'Stop';

  @override
  String get plugFolders => 'Standard folders';

  @override
  String get plugFoldersHint => 'Where installers put plug-ins.';

  @override
  String get plugMyFolders => 'Other folders';

  @override
  String get plugAddFolder => 'Add folder…';

  @override
  String get plugRemoveFolder => 'Remove';

  @override
  String plugUnreadable(String count) {
    return 'Files that could not be read: $count';
  }

  @override
  String get plugSwitchedOff => 'Switched off';

  @override
  String get plugSwitchedOffHint => 'The app went down while it was being started.';

  @override
  String get plugAllow => 'Allow again';

  @override
  String plugBlockedNotice(String name) {
    return 'The app went down while $name was being started, so it is switched off. Settings › Plug-ins allows it again.';
  }

  @override
  String docSavedPlugins(String name, String plugins) {
    return 'Saved “$name”, but these plug-ins did not answer and keep their earlier settings: $plugins';
  }

  @override
  String exportSkipped(String names) {
    return 'These plug-ins did not take part, because they did not start: $names';
  }

  @override
  String get plugInstalled => 'Installed plug-ins';

  @override
  String get fileKindProjects => 'Projects';

  @override
  String importTitle(String program) {
    return 'Opened from $program';
  }

  @override
  String importDone(String name, String program) {
    return 'Opened “$name” from $program.';
  }

  @override
  String importIntro(String name) {
    return '“$name” is now a new Edner records 6 project; save it to keep it. The original file was not changed. These things are different from the original:';
  }

  @override
  String get importMissingPlugin => 'Plug-ins that are not installed';

  @override
  String get importMissingPluginText =>
      'They stay in the song, with their settings, but make no sound. Install them, find them in Settings › Plug-ins, and open the file again.';

  @override
  String get importFreshPlugin => 'Plug-ins in another format';

  @override
  String get importFreshPluginText =>
      'The settings in the song are for another format than the one installed here, so these start from their defaults.';

  @override
  String get importReplaced => 'Replaced by our own';

  @override
  String get importReplacedText =>
      'These are part of the other program and only run there. The nearest ones here took their place, so they sound different.';

  @override
  String get importSound => 'Built-in sounds in their place';

  @override
  String get importSoundText => 'These sounds come with the other program and were not found on this computer.';

  @override
  String get importDropped => 'Left out';

  @override
  String get importDroppedText => 'Nothing here does the same.';

  @override
  String get importAutomation => 'Automation left out';

  @override
  String get importAutomationText => 'The parameters these moved do not exist here.';

  @override
  String get importSignature => 'Time signature';

  @override
  String get importSignatureText =>
      'A song has one time signature here, so these changes were left out. The notes are where they were.';

  @override
  String get importSession => 'Session view';

  @override
  String get importSessionText =>
      'Nothing was arranged in this set, so its scenes were placed one after another in the Playlist.';

  @override
  String get importMerged => 'Mixer channels';

  @override
  String importMergedText(String count, String limit) {
    return '$count channels were joined with the ones they led to: the mixer here has $limit.';
  }

  @override
  String importErrUnreadable(String name, String program) {
    return '“$name” could not be read. It is damaged, or it is not a $program project.';
  }

  @override
  String importErrLocked(String name, String program) {
    return '“$name” was saved by a trial version of $program, which locks its projects so that other programs cannot read them. Open it in the full version, save it again, and try once more.';
  }

  @override
  String get aboutTrademarks =>
      'VST is a registered trademark of Steinberg Media Technologies GmbH. FL Studio, REAPER, Ableton and LMMS are names of their owners. Edner records 6 is not affiliated with or endorsed by any of them.';

  @override
  String get importSilent => 'Tracks without an instrument';

  @override
  String get importSilentText =>
      'Nothing played these notes in the original, or something outside the program did. Their channels are switched off; choose an instrument and switch them on to hear them.';

  @override
  String importSessionLeftText(String count) {
    return '$count clips of the Session view are not part of the arrangement and were left out.';
  }

  @override
  String get narrService => 'Speech service';

  @override
  String get narrServiceHint =>
      'VoiceStudio runs on your computer. The others speak over the internet, with the API key from “AI · MCP”.';

  @override
  String narrCloudReady(String service) {
    return 'Ready · $service';
  }

  @override
  String narrCloudNoKey(String service) {
    return '$service has no API key yet';
  }

  @override
  String narrCloudOffline(String service) {
    return '$service cannot be reached';
  }

  @override
  String narrCloudVoiceHint(String service) {
    return 'The voices of $service.';
  }

  @override
  String narrCloudNote(String service) {
    return 'The text you have spoken goes to $service, and its price applies. The voice is made by AI: say so where you publish it.';
  }

  @override
  String get panelAssistant => 'AI Assistant';

  @override
  String histAssistant(String what) {
    return 'AI: $what';
  }

  @override
  String get aiToolProject => 'Look at the project';

  @override
  String get aiToolNotes => 'Read notes';

  @override
  String get aiToolSong => 'Song settings';

  @override
  String get aiToolAddChannels => 'Add channels';

  @override
  String get aiToolSetChannels => 'Change channels';

  @override
  String get aiToolPattern => 'Write a pattern';

  @override
  String get aiToolArrange => 'Arrange the song';

  @override
  String get aiToolDelete => 'Delete';

  @override
  String get aiToolClear => 'Clear the music';

  @override
  String get aiToolPlay => 'Play';

  @override
  String get aiToolStop => 'Stop playing';

  @override
  String get aiToolWriteText => 'Write narration text';

  @override
  String get aiToolEditText => 'Edit narration text';

  @override
  String get aiToolVoices => 'Look at the voices';

  @override
  String get aiToolSpeak => 'Speak the narration';

  @override
  String get aiToolDuck => 'Duck the music';

  @override
  String get aiToolMakeAudio => 'Make a recording';

  @override
  String get aiIntro =>
      'Say what you want to hear. The assistant writes notes, sounds and narration into your project. Undo takes its steps back, all but the tempo and the time signature.';

  @override
  String get aiExamples => 'For example';

  @override
  String get aiExampleBeat => 'Make a calm lo-fi beat with drums, bass and electric piano, 16 bars';

  @override
  String get aiExampleNarration => 'Write a short intro for my podcast, speak it, and put soft music under it';

  @override
  String get aiExampleMore => 'Add a melody and a break to the song I have';

  @override
  String get aiNoKeyYet =>
      'The assistant needs a key. Enter the API key of ChatGPT, Claude, Gemini, Grok or DeepSeek in the settings; one is enough.';

  @override
  String get aiEnterKey => 'Enter a key…';

  @override
  String get aiOpenSettings => 'AI settings…';

  @override
  String get aiMessage => 'Message';

  @override
  String get aiPlaceholder => 'What should it make?';

  @override
  String get aiSend => 'Send';

  @override
  String get aiSendHint => 'Enter sends, Shift+Enter starts a new line.';

  @override
  String get aiStop => 'Stop';

  @override
  String get aiStopHint => 'Stops the assistant. What it has done so far stays.';

  @override
  String get aiNewChat => 'New conversation';

  @override
  String get aiNewChatHint => 'Forgets this conversation; the project stays as it is.';

  @override
  String aiThinking(String secs) {
    return 'Thinking… $secs s';
  }

  @override
  String get aiYou => 'You';

  @override
  String get aiService => 'AI service';

  @override
  String get aiModel => 'Model';

  @override
  String get aiStopped => 'Stopped.';

  @override
  String get aiRetry => 'Try again';

  @override
  String get aiCutOff => 'The answer became too long and was cut off. Write “go on” to continue.';

  @override
  String aiRefused(String service) {
    return '$service declined to answer this.';
  }

  @override
  String aiTooMany(String n) {
    return 'It stopped after $n rounds. Write “go on” to continue.';
  }

  @override
  String get aiOtherProject => 'Another project was opened, so the work stopped.';

  @override
  String aiErrOffline(String service) {
    return '$service cannot be reached. Check the internet connection.';
  }

  @override
  String aiErrKey(String service) {
    return '$service refuses the API key. Check it in the settings.';
  }

  @override
  String aiErrCredit(String service) {
    return 'The $service account has no credit left.';
  }

  @override
  String aiErrBusy(String service) {
    return '$service is busy, or the limit of your account is reached. Try again in a moment.';
  }

  @override
  String aiErrRejected(String service, String error) {
    return '$service refused the request: $error';
  }

  @override
  String aiErrTimeout(String service) {
    return '$service did not answer in time.';
  }

  @override
  String aiErrServer(String service, String error) {
    return '$service reported an error: $error';
  }

  @override
  String get settingsSectionAi => 'AI · MCP';

  @override
  String get aiKeysNote =>
      'Each service has its own key, made on its own site and paid there. A key is kept on this computer, on Windows encrypted for your account, and is sent only to its own service. What you write to the assistant and a description of the project go to the service you choose.';

  @override
  String aiKeyOf(String service) {
    return '$service API key';
  }

  @override
  String get aiKeyDoesAll => 'Music and narration voices';

  @override
  String get aiKeyDoesSound => 'Narration voices, songs and sound effects; it does not chat';

  @override
  String get aiKeyWorks => 'Works';

  @override
  String get aiKeyDoesMusic => 'Music and narration text; it has no voices';

  @override
  String get aiKeyGet => 'Get a key';

  @override
  String get aiKeySave => 'Save';

  @override
  String get aiKeyRemove => 'Remove';

  @override
  String aiKeyRemoveOf(String service) {
    return 'Remove the $service key';
  }

  @override
  String get aiKeyNone => 'No key';

  @override
  String get aiKeySaved => 'Saved';

  @override
  String get aiKeyChecking => 'Checking…';

  @override
  String aiKeyGood(String n) {
    return 'Works · $n models';
  }

  @override
  String aiModelOf(String service) {
    return 'Model of $service';
  }

  @override
  String get mcpServer => 'MCP server';

  @override
  String get mcpServerHint =>
      'Lets AI programs on this computer, such as Claude Code, Codex or Gemini CLI, make music and narration in the open project. Nothing outside this computer can connect.';

  @override
  String get mcpRunning => 'Running';

  @override
  String get mcpStarting => 'Starting…';

  @override
  String mcpClient(String name) {
    return 'Connected: $name';
  }

  @override
  String mcpFailed(String port) {
    return 'Port $port is in use. Choose another one.';
  }

  @override
  String get mcpPort => 'Port';

  @override
  String get mcpPortBad => 'Write a number from 1024 to 65535.';

  @override
  String get mcpAddress => 'Address';

  @override
  String get mcpCopyFor => 'Copy the setup for';

  @override
  String get mcpCopyForHint => 'It contains the secret that lets a program in: do not show it to others.';

  @override
  String get mcpOther => 'Others (JSON)';

  @override
  String get mcpCopiedCommand => 'Copied. Run it in a terminal.';

  @override
  String mcpCopiedConfig(String file) {
    return 'Copied. Paste it into $file.';
  }

  @override
  String get mcpCopiedOther => 'Copied. Paste it into the MCP settings of the program.';

  @override
  String get mcpNewSecret => 'New secret';

  @override
  String get mcpNewSecretHint => 'Programs that were set up before must be set up again.';

  @override
  String get mcpWebNote =>
      'The websites of ChatGPT, Claude, Gemini, Grok and DeepSeek cannot reach a program on your computer. To use them here, enter their API key above.';

  @override
  String get guideAssistant => 'Let AI help';

  @override
  String get guideAssistantText =>
      'Enter the key of one service in the settings, open the assistant and write what you want. It makes channels, patterns and narration you can change yourself afterwards.';

  @override
  String get histAddPreset => 'Add preset';

  @override
  String get histImportScore => 'Import score';

  @override
  String get presetTitle => 'FL Studio preset';

  @override
  String presetChannel(String name) {
    return '“$name” was added to the Channel Rack.';
  }

  @override
  String presetChannels(String count) {
    return '$count channels were added to the Channel Rack.';
  }

  @override
  String presetEffects(String insert, String count) {
    return 'Effects added to $insert: $count.';
  }

  @override
  String presetNoRoom(String insert, String count) {
    return 'Effects without a free slot on $insert: $count.';
  }

  @override
  String presetNothing(String name) {
    return '“$name” holds nothing this app can use.';
  }

  @override
  String get presetNear => 'The original belongs to FL Studio, so this is the nearest one here.';

  @override
  String presetErrUnreadable(String name) {
    return '“$name” could not be read. It is damaged, or it is not an FL Studio preset.';
  }

  @override
  String get scoreImportTitle => 'Import score';

  @override
  String scoreErrUnreadable(String name) {
    return '“$name” could not be read. It is damaged, or it is not an FL Studio score.';
  }

  @override
  String importErrEmptyZip(String name) {
    return '“$name” holds no project of another program and no plug-in. If there is a Edner records 6 project in it, unpack the ZIP file first.';
  }

  @override
  String get browserAddPreset => 'Add to the project';

  @override
  String get browserImportScore => 'Import score';

  @override
  String get browserOpenArchive => 'Open';

  @override
  String get browserBringOver => 'How to bring it over';

  @override
  String get browserKindPreset => 'FL Studio preset: double-click to add it to the project';

  @override
  String get browserKindScore => 'FL Studio score: double-click to import';

  @override
  String get browserKindArchive => 'ZIP file: double-click to open the project or the plug-in in it';

  @override
  String browserKindClosed(String program) {
    return '$program project: double-click to see how to bring it over';
  }

  @override
  String fileDropScore(String name) {
    return 'Drop to import the score “$name”';
  }

  @override
  String fileDropPreset(String name) {
    return 'Drop to add the preset “$name”';
  }

  @override
  String fileDropClosed(String program, String name) {
    return 'Only $program can read “$name”. Drop it to see how to bring the song over';
  }

  @override
  String closedTitle(String program) {
    return 'From $program';
  }

  @override
  String closedIntro(String program) {
    return '$program keeps its project files to itself: no other program can read them. The song still gets here, by way of a file $program writes for others:';
  }

  @override
  String get closedCubase =>
      'In Cubase, open the song and choose File › Export › DAWproject. Every Cubase 15 has it, and Cubase Pro and Artist have it from 14.0.20.';

  @override
  String get closedStudioOne =>
      'In Studio One, choose Song › Copy External Files, and then File › Convert To › DAWproject File. The Professional edition has it from 6.5.';

  @override
  String get closedDaw =>
      'Open the .dawproject file here. Tracks, notes, sounds, levels and the settings of most plug-ins come with it.';

  @override
  String get closedOlder =>
      'With an older version, export the notes as a MIDI file and every track as a WAV file. Drop the MIDI file on this window and the WAV files on the Playlist.';

  @override
  String get closedGarageAudio =>
      'GarageBand itself only writes sound: choose Share › Export Song to Disk. To get the tracks one by one, solo each of them first.';

  @override
  String get closedGarageNotes =>
      'For the notes, open the project in Logic Pro, which reads GarageBand projects, and export them there as a MIDI file.';

  @override
  String get closedLogicNotes =>
      'In Logic Pro, select everything and choose File › Export › Selection as MIDI File: those are the notes.';

  @override
  String get closedLogicAudio => 'Choose File › Export › All Tracks as Audio Files: that is the sound.';

  @override
  String get closedProTools =>
      'In Pro Tools, export the notes as a MIDI file and every track as an audio file of its own, all from the start of the session.';

  @override
  String get closedDrop =>
      'Drop the MIDI file on this window, and the audio files on the Playlist, all at the start of the song.';

  @override
  String get closedChoose => 'Open the exported file…';

  @override
  String get formatsTitle => 'Files from other programs';

  @override
  String get formatsMenu => 'Supported file formats';

  @override
  String get formatsOpen => 'Open as a project';

  @override
  String get formatsAdd => 'Are added to the open project';

  @override
  String get formatsExport => 'Need an export from their own program';

  @override
  String get formatsDaw => 'Cubase, Studio One, Bitwig Studio';

  @override
  String get formatsPreset => 'FL Studio presets';

  @override
  String get formatsScore => 'FL Studio scores';

  @override
  String get formatsMidi => 'MIDI files';

  @override
  String get formatsZip => 'All of these may also lie in a ZIP file, together with their sounds.';

  @override
  String get formatsNote =>
      'Use File › Open, or drop the file on this window. Plug-ins play if they are installed here. Instruments and effects that exist only in the other program are replaced by the nearest ones, and a list tells you what changed. The original file stays as it is.';

  @override
  String formatsHow(String program) {
    return 'Shows how to bring a song over from $program.';
  }

  @override
  String get guideProjects => 'Bring your own projects';

  @override
  String get guideProjectsText =>
      'Songs of FL Studio, FL Studio Mobile, Ableton Live, REAPER and LMMS open right here, and those of Cubase, Studio One and Bitwig through DAWproject.';

  @override
  String get tourMenu => 'Take the tour';

  @override
  String get tourTitle => 'Tour';

  @override
  String get tourSkip => 'Skip tour';

  @override
  String get tourSkipHint => 'Ends the tour. It is always there in the Help menu.';

  @override
  String get tourBack => 'Back';

  @override
  String get tourNext => 'Next';

  @override
  String get tourBegin => 'Start the tour';

  @override
  String get tourFinish => 'Start making music';

  @override
  String get tourHide => 'Don\'t show again';

  @override
  String get tourHideHint => 'The tour stays away when the app starts. It is always there in the Help menu.';

  @override
  String tourStep(String step, String count) {
    return 'Step $step of $count';
  }

  @override
  String get tourWelcome => 'Welcome to Edner records 6';

  @override
  String get tourWelcomeText =>
      'A full studio: instruments, a step sequencer, a piano roll, a playlist and a mixer. This short tour shows where everything is, and how to bring in songs you began in another program.';

  @override
  String get tourWelcomeKeys => 'The arrow keys go back and forth, Esc ends the tour.';

  @override
  String get tourTransport => 'Play, stop, record';

  @override
  String get tourTransportText =>
      'The bar on top is always there. PAT plays the pattern you are working on, SONG the whole song. Next to them are the tempo and the position: drag a number to change it.';

  @override
  String get tourRack => 'The beat starts here';

  @override
  String get tourRackText =>
      'Every row is one sound, every square one step. Click squares to turn them on and play: that is a beat. The “Channel” button adds synths, a drum machine, plug-ins and samples.';

  @override
  String get tourBrowser => 'Your sounds and files';

  @override
  String get tourBrowserText =>
      'Built-in sounds, your own folders, recordings and projects. Click a sound to hear it, then drag it into the Channel Rack or the Playlist.';

  @override
  String get tourPiano => 'Melodies and chords';

  @override
  String get tourPianoText =>
      'The notes of the channel selected in the rack. A click adds a note, its right edge sets the length, a right-click deletes it.';

  @override
  String get tourPlaylist => 'From patterns to a song';

  @override
  String get tourPlaylistText =>
      'Time runs to the right. Place patterns, audio files and automation on the tracks, move them around and repeat them until the song stands.';

  @override
  String get tourMixer => 'Level, space, effects';

  @override
  String get tourMixerText =>
      'Every channel goes to an insert of the mixer: its small number in the Channel Rack says which. There it gets its level, its pan and up to ten effects.';

  @override
  String get tourNarration => 'A voice that speaks';

  @override
  String get tourNarrationText =>
      'Write a text, choose a voice and generate. The takes go to a track of their own, and the music steps back while the voice speaks.';

  @override
  String get tourAssistant => 'Ask for help';

  @override
  String get tourAssistantText =>
      'Enter the key of an AI service in the settings and write what you want: a beat, a bass line, a mix. Everything it makes can be changed and undone.';

  @override
  String get tourProjects => 'Bring your own projects';

  @override
  String get tourEnd => 'You are ready';

  @override
  String get tourEndText =>
      'This bar explains whatever the pointer is on. The quick guide and this tour are in the Help menu.';

  @override
  String get tourOpenProject => 'Open a project…';

  @override
  String get tourOpenProjectHint => 'Yours, from this app or from another one';

  @override
  String get tourKeyPanel => 'Show or hide this panel';

  @override
  String get syncTitle => 'Devices & sync';

  @override
  String get syncMenu => 'Devices & sync…';

  @override
  String get syncIntro =>
      'Songs and files stay the same on your devices while the app is open on both. They go straight from one to the other over your own network, encrypted: no account, no cloud.';

  @override
  String get syncThisDevice => 'This device';

  @override
  String get syncPower => 'Sync';

  @override
  String get syncOff => 'Off';

  @override
  String get syncOn => 'On';

  @override
  String get syncName => 'Name';

  @override
  String get syncNameHint => 'What your other devices call this one';

  @override
  String get syncStarting => 'Starting…';

  @override
  String get syncFailed => 'Sync could not start: the network does not allow it. The error log has the reason.';

  @override
  String get syncNoNetwork => 'This device is not on a network.';

  @override
  String syncReady(String address) {
    return 'Ready at $address';
  }

  @override
  String get syncDevices => 'My devices';

  @override
  String get syncNoDevices => 'None yet. Add one below.';

  @override
  String get syncNow => 'Sync now';

  @override
  String get syncStop => 'Stop';

  @override
  String get syncForget => 'Forget';

  @override
  String get syncForgetTitle => 'Forget this device?';

  @override
  String syncForgetText(String name) {
    return '“$name” and this device stop keeping each other the same. The files stay on both.';
  }

  @override
  String get syncStConnecting => 'Connecting…';

  @override
  String get syncStComparing => 'Comparing files…';

  @override
  String syncStReceiving(String file) {
    return 'Receiving $file';
  }

  @override
  String syncStSending(String file) {
    return 'Sending $file';
  }

  @override
  String syncStSame(String when) {
    return 'Everything is the same · $when';
  }

  @override
  String get syncStNear => 'Connected';

  @override
  String get syncStAway => 'Not found on this network';

  @override
  String syncStAwaySince(String when) {
    return 'Not found on this network · last the same $when';
  }

  @override
  String get syncErrUnreachable =>
      'No answer. Is the app open there, with sync on, and on the same Wi‑Fi? A firewall can be in the way too.';

  @override
  String get syncErrStranger => 'Another device answered at that address, so nothing was sent.';

  @override
  String get syncErrSelf => 'That is the code of this very device. Scan the one on the other screen.';

  @override
  String get syncErrUnpaired => 'It has forgotten this device. Forget it here too and add it again.';

  @override
  String get syncErrBusy => 'It is busy right now. It goes on by itself in a moment.';

  @override
  String get syncErrVersion => 'It has another version of the app. Update both.';

  @override
  String get syncErrRefused =>
      'It said no, or the code is old. Every code is good for one device: use the one on the screen now.';

  @override
  String get syncErrClosed => 'Open “Devices & sync” on the other device first; only then can it be asked.';

  @override
  String get syncErrFailed => 'It broke off. What has arrived stays, and the next time goes on from there.';

  @override
  String syncProblems(String count) {
    return 'Not copied: $count';
  }

  @override
  String get syncPrHeld => 'open on the other device';

  @override
  String get syncPrChanged => 'changed in the meantime; next time';

  @override
  String get syncPrDamaged => 'arrived damaged; next time';

  @override
  String syncPrFailed(String detail) {
    return 'could not be written ($detail)';
  }

  @override
  String get syncPrPath => 'its folder is switched off there';

  @override
  String syncMore(String count) {
    return 'and $count more';
  }

  @override
  String syncSkipped(String folder) {
    return 'Left alone: the folder “$folder” is missing on one of the two. Is a drive not connected?';
  }

  @override
  String syncKeptBoth(String files) {
    return 'Changed on both, so both versions were kept: $files';
  }

  @override
  String syncNewer(String name) {
    return 'There is a newer version of the open song “$name” on another device.';
  }

  @override
  String get syncNewerLoad => 'Load it';

  @override
  String get syncNewerUnsaved =>
      'This song has changes that are not saved. Loading the newer version drops them. If you save first, both versions are kept.';

  @override
  String get syncNewerSave => 'Save and keep both';

  @override
  String get syncNewerDrop => 'Drop my changes';

  @override
  String get syncAdd => 'Add a device';

  @override
  String get syncAddText =>
      'Open “Devices & sync” on the other device and switch it on. A phone scans this code; a computer is found under “Nearby”.';

  @override
  String get syncAddTextPhone => 'Open “Devices & sync” on the computer, switch it on and scan the code on its screen.';

  @override
  String get syncAddOff => 'Switch sync on to add a device.';

  @override
  String get syncCode => 'QR code that pairs another device with this one';

  @override
  String get syncShowCode => 'Show my code';

  @override
  String get syncHideCode => 'Hide my code';

  @override
  String get syncScan => 'Scan a code';

  @override
  String get syncByAddress => 'By address…';

  @override
  String get syncAddressTitle => 'Address of the other device';

  @override
  String get syncAddressBad => 'Like 192.168.1.20, as the other device shows it.';

  @override
  String get syncNearby => 'Nearby';

  @override
  String get syncLooking => 'Looking for devices on this network…';

  @override
  String get syncConnect => 'Connect';

  @override
  String get syncAsking => 'Asking…';

  @override
  String get syncCompareTitle => 'Is it the same number?';

  @override
  String syncCompareText(String name) {
    return 'Look at the screen of “$name”. Connect only when it shows this same number.';
  }

  @override
  String get syncCompareYes => 'It is the same';

  @override
  String get syncCompareNo => 'No';

  @override
  String get syncConnectTitle => 'Connect to this device?';

  @override
  String syncConnectText(String name) {
    return 'The link belongs to “$name”. From then on, the songs and files of both are kept the same. Only do this if it is your own.';
  }

  @override
  String get syncFailedTitle => 'Not connected';

  @override
  String get syncWhat => 'What is kept the same';

  @override
  String get syncFoProjects => 'Projects';

  @override
  String get syncFoExports => 'Exported songs';

  @override
  String get syncFoRecordings => 'Recordings';

  @override
  String get syncFoShared => 'Shared files (any kind)';

  @override
  String get syncFoTemplates => 'Templates';

  @override
  String get syncFoNarration => 'Narration takes';

  @override
  String get syncFoNarrationHint => 'Projects hold copies of the takes they use, so this is rarely needed.';

  @override
  String get syncRemoves => 'Delete here what is deleted on another device';

  @override
  String get syncRemovesHint =>
      'Deleted files stay in “Older versions” for 30 days. When this is off, they simply stay.';

  @override
  String get syncAddFiles => 'Add files…';

  @override
  String get syncAddFilesHint => 'Copies any files into the shared folder; they go to all your devices.';

  @override
  String get syncAnyFile => 'Any file';

  @override
  String syncAdded(String count) {
    return 'Files added: $count';
  }

  @override
  String get syncOpenShared => 'Shared folder';

  @override
  String get syncOlder => 'Older versions…';

  @override
  String get syncOlderTitle => 'Older versions';

  @override
  String get syncOlderText => 'What another device has replaced or deleted here, kept for 30 days.';

  @override
  String get syncOlderNone => 'Nothing yet.';

  @override
  String get syncRestore => 'Bring back';

  @override
  String get syncRestoreLabel => 'restored';

  @override
  String syncRestored(String name) {
    return 'Back as “$name”.';
  }

  @override
  String syncRestoreFailed(String detail) {
    return 'It could not be brought back: $detail';
  }

  @override
  String syncElsewhere(String count) {
    return 'Songs of yours in other folders, which are not synced: $count';
  }

  @override
  String get syncBring => 'Copy them in';

  @override
  String get syncBringHint =>
      'Copies them into the projects folder. “Open recent” leads to the copies from then on; the originals stay.';

  @override
  String get syncWeb => 'A phone without the app';

  @override
  String get syncWebText =>
      'Opens a page in the browser of any phone, also an iPhone: listen to songs, save them, and send files here. Whoever has the code can do that, and what goes over this page is not encrypted: use it on your own Wi‑Fi and switch it off afterwards.';

  @override
  String get syncWebPage => 'Page';

  @override
  String get syncWebCode => 'QR code that opens the page';

  @override
  String get syncWebCopy => 'Copy address';

  @override
  String get syncWebCopied => 'Address copied.';

  @override
  String syncWebFailed(String detail) {
    return 'The page could not be opened: $detail';
  }

  @override
  String get syncFirewall => 'When Windows asks whether the app may use the network, allow it for private networks.';

  @override
  String syncNewsDone(String name, String received, String sent) {
    return '$name: $received received, $sent sent.';
  }

  @override
  String syncNewsPaired(String name) {
    return 'Connected to $name.';
  }

  @override
  String syncNewsUpload(String file) {
    return '$file has arrived from the page.';
  }

  @override
  String get syncBarOn => 'SYNC';

  @override
  String get syncBarHint => 'Devices & sync: click for the list of your devices';

  @override
  String get syncBarWeb => 'PAGE';

  @override
  String webIntro(String name) {
    return 'From $name. Listen, save, or send something there.';
  }

  @override
  String get webSongs => 'Songs';

  @override
  String get webEmpty => 'Nothing here yet.';

  @override
  String get webSave => 'Save';

  @override
  String get webSend => 'Send files';

  @override
  String get webSendHint => 'Recordings, songs, lyrics: anything.';

  @override
  String get webSending => 'Sending';

  @override
  String get webSent => 'Sent.';

  @override
  String get webFailed => 'That did not work. Is the page still open on the computer?';

  @override
  String get scanTitle => 'Scan the code';

  @override
  String get scanText => 'Point the camera at the code on the other screen.';

  @override
  String get scanOther => 'This is not a code from Edner records 6.';

  @override
  String get scanNoCamera =>
      'The camera could not be opened. Allow it in the settings of the phone, or connect under “Nearby”.';

  @override
  String get phoneSongs => 'Songs';

  @override
  String get phoneDevices => 'Devices';

  @override
  String get phoneOptions => 'Options';

  @override
  String get phoneEmpty =>
      'No songs yet. Connect your computer under “Devices”, and everything you made there comes here. Or make one in the studio.';

  @override
  String get phoneConnect => 'Connect a device';

  @override
  String get phoneProjects => 'Projects';

  @override
  String get phoneAudio => 'Audio';

  @override
  String get phoneOther => 'Other files';

  @override
  String phonePlay(String name) {
    return 'Play $name';
  }

  @override
  String get phonePause => 'Pause';

  @override
  String get phoneStudio => 'Studio';

  @override
  String get phoneNew => 'New song';

  @override
  String get phoneOpenStudio => 'Open in the studio';

  @override
  String get phoneStudioNote =>
      'The studio is made for a large screen and a mouse. On a phone it is small: good for a change, not for a whole song.';

  @override
  String get phoneShare => 'Share…';

  @override
  String get phoneShareFailed => 'No app here takes this file.';

  @override
  String get phoneDelete => 'Delete';

  @override
  String phoneDeleteText(String name) {
    return '“$name” goes to “Older versions” on this device for 30 days. On your other devices it stays, unless they delete along.';
  }

  @override
  String phonePlayFailed(String detail) {
    return 'It cannot be played: $detail';
  }

  @override
  String get phoneLibrary => 'Library';

  @override
  String get phoneSaveName => 'Name of the song';

  @override
  String phoneMoreFor(String name) {
    return 'More for $name';
  }

  @override
  String get phoneSearch => 'Search';

  @override
  String get histDuplicateSection => 'Duplicate section';

  @override
  String get histCopySection => 'Copy section';

  @override
  String get histMoveSection => 'Move section';

  @override
  String get histDeleteSection => 'Delete section';

  @override
  String get histAddChord => 'Add chord';

  @override
  String get histSetChords => 'Set chords';

  @override
  String get histEditChord => 'Edit chord';

  @override
  String get histDeleteChord => 'Delete chord';

  @override
  String get histAddLyric => 'Add lyrics';

  @override
  String get histEditLyric => 'Edit lyrics';

  @override
  String get histDeleteLyric => 'Delete lyrics';

  @override
  String get histAddComment => 'Add comment';

  @override
  String get histEditComment => 'Edit comment';

  @override
  String get histDeleteComment => 'Delete comment';

  @override
  String get plSectionDuplicate => 'Duplicate section';

  @override
  String get plSectionCopyToEnd => 'Copy section to the end';

  @override
  String get plSectionMoveBefore => 'Move section before';

  @override
  String get plSectionMoveToEnd => 'Move section to the end';

  @override
  String get plSectionCopyBefore => 'Copy section before';

  @override
  String get plSectionDelete => 'Delete section';

  @override
  String get plSectionLoop => 'Loop this section';

  @override
  String get plSectionMenuHint =>
      'A section runs from its marker to the next one. Moving or copying it takes every track, automation, chord, lyric and comment inside it.';

  @override
  String get plLanes => 'Lanes';

  @override
  String get plLanesHint => 'Show or hide the chord track, the lyrics track and comments';

  @override
  String get laneChords => 'Chords';

  @override
  String get laneLyrics => 'Lyrics';

  @override
  String get laneComments => 'Comments';

  @override
  String get laneHint => 'Double-click to add, drag to move, right-click for more';

  @override
  String get chordAddTitle => 'Chord';

  @override
  String get chordAddHelp => 'A chord symbol, for example Am7, F#, Bbmaj7, Dsus4 or C/E';

  @override
  String chordInvalid(String text) {
    return '\"$text\" is not a chord this app knows.';
  }

  @override
  String get chordEdit => 'Change chord…';

  @override
  String get chordDelete => 'Delete chord';

  @override
  String get chordClear => 'Clear the chord track';

  @override
  String get lyricAddTitle => 'Lyrics';

  @override
  String get lyricEdit => 'Edit lyrics…';

  @override
  String get lyricDelete => 'Delete lyrics';

  @override
  String get commentAddTitle => 'Comment';

  @override
  String get commentEdit => 'Edit comment…';

  @override
  String get commentReply => 'Reply…';

  @override
  String get commentResolve => 'Mark as done';

  @override
  String get commentReopen => 'Open again';

  @override
  String get commentDelete => 'Delete comment';

  @override
  String commentBy(String author, String text) {
    return '$author: $text';
  }

  @override
  String get laneAddChordHere => 'Add chord here…';

  @override
  String get laneAddLyricHere => 'Add lyrics here…';

  @override
  String get laneAddCommentHere => 'Add comment here…';

  @override
  String get histRestoreVersion => 'Restore version';

  @override
  String get versionRestored => 'The version is back. Undo takes the change back; later versions stay in the history.';

  @override
  String get versionSuffix => '(older version)';

  @override
  String get versionTitle => 'Version history';

  @override
  String get menuVersionHistory => 'Version history…';

  @override
  String get versionIntro =>
      'A version is kept at every save and every few minutes while you work. Listen to one, bring it back, or save it as a new project. Nothing later is deleted.';

  @override
  String get versionUnreadable => 'This version could not be read.';

  @override
  String versionToday(String time) {
    return 'Today $time';
  }

  @override
  String versionYesterday(String time) {
    return 'Yesterday $time';
  }

  @override
  String get versionKindSaved => 'Saved';

  @override
  String get versionKindAuto => 'Automatic';

  @override
  String get versionKindRestored => 'Restored';

  @override
  String get versionListen => 'Listen';

  @override
  String get versionStop => 'Stop listening';

  @override
  String get versionRestore => 'Restore';

  @override
  String get versionSaveAs => 'Save as new project…';

  @override
  String get versionNone => 'No versions yet.';

  @override
  String versionSummary(int bars, int tracks, int channels) {
    return '$bars bars · $tracks tracks · $channels channels';
  }

  @override
  String get menuSetlists => 'Setlists…';

  @override
  String get menuNextSong => 'Next song in the setlist';

  @override
  String get menuPreviousSong => 'Previous song in the setlist';

  @override
  String get setlistTitle => 'Setlists';

  @override
  String get setlistIntro =>
      'Songs in the order you play them, for rehearsing or a show. Open a song here; File › Next song goes on through the list.';

  @override
  String get setlistNew => 'New setlist';

  @override
  String get setlistDefaultName => 'My setlist';

  @override
  String get setlistRename => 'Rename';

  @override
  String get setlistDelete => 'Delete';

  @override
  String setlistDeleteMessage(String name) {
    return 'Delete the setlist \"$name\"? The songs themselves stay.';
  }

  @override
  String get setlistNone => 'No setlists yet.';

  @override
  String get setlistEmpty => 'Add the projects of your songs.';

  @override
  String get setlistAddSongs => 'Add songs…';

  @override
  String get setlistRemoveSong => 'Remove';

  @override
  String get setlistUp => 'Up';

  @override
  String get setlistDown => 'Down';

  @override
  String get setlistNotes => 'Notes…';

  @override
  String get setlistOpenSong => 'Open song';

  @override
  String get setlistExport => 'Export the setlist…';

  @override
  String get setlistMissing => 'The file is not there.';

  @override
  String setlistSummary(int count, String time) {
    return '$count songs · $time';
  }

  @override
  String setlistExporting(int n, int count, String title) {
    return 'Exporting $n of $count: $title';
  }

  @override
  String setlistExported(int count) {
    return '$count songs exported, one file each.';
  }

  @override
  String setlistExportedAll(int count, String combined) {
    return '$count songs exported, one file each and all of them in $combined.';
  }

  @override
  String setlistExportFailed(String names) {
    return 'These songs could not be exported: $names';
  }

  @override
  String get menuExportDawProject => 'Export for other programs (DAWproject)…';

  @override
  String get dawExporting => 'Writing the DAWproject file…';

  @override
  String get dawExportFailed => 'The DAWproject file could not be written';

  @override
  String dawExported(String name) {
    return '$name is ready';
  }

  @override
  String get dawExportedBody =>
      'Open it in Bitwig Studio, Studio One, Cubase or another program that reads DAWproject. Notes, audio clips, markers, tempo, levels and pan go over.';

  @override
  String get dawNoteInstruments =>
      'The instruments of Edner records 6 stay here: the tracks arrive with their notes, and you choose instruments in the other program. Export audio stems as well to keep the sound.';

  @override
  String get dawNoteEffects => 'Effects in the mixer are not part of the file.';

  @override
  String get dawNoteAutomation => 'Automation clips are not part of the file.';

  @override
  String get dawNotePattern => 'Nothing is on the playlist: place your patterns there to take them over.';

  @override
  String dawNoteBuiltin(String name) {
    return 'The built-in sound \"$name\" on the playlist was left out (only files go over).';
  }

  @override
  String dawNotePitch(String name) {
    return '\"$name\": the pitch shift was left out.';
  }

  @override
  String dawNoteGain(String name) {
    return '\"$name\": the clip gain was left out.';
  }

  @override
  String dawNoteMissing(String names) {
    return 'Sounds that were not found: $names';
  }

  @override
  String get histComp => 'Comp takes';

  @override
  String get plTrackTakes => 'Takes and comping…';

  @override
  String compTitle(String track) {
    return 'Takes: $track';
  }

  @override
  String get compIntro =>
      'Every recording over this track is a lane. Drag across a lane to hear that take there; click a lane to use it for the part under the mouse. The top row shows what plays.';

  @override
  String get compNone =>
      'This track has no recordings yet. Arm its insert in the mixer and record in song mode; each pass becomes a take.';

  @override
  String get compResult => 'Comp';

  @override
  String get compPlay => 'Play';

  @override
  String get compStop => 'Stop';

  @override
  String get presetCatBass => 'Bass';

  @override
  String get presetCatLead => 'Lead';

  @override
  String get presetCatPad => 'Pad';

  @override
  String get presetCatKeys => 'Keys';

  @override
  String get presetCatPluck => 'Pluck';

  @override
  String get presetCatBrass => 'Brass';

  @override
  String get presetCatStrings => 'Strings';

  @override
  String get presetCatBells => 'Bells';

  @override
  String get presetCatOrganMenu => 'Organ';

  @override
  String get presetCatArp => 'Arp';

  @override
  String get presetCatPercussion => 'Percussion';

  @override
  String get presetCatFx => 'Effects';

  @override
  String get presetInit => 'Init (blank)';

  @override
  String get genMenu => 'Generate a part or sample…';

  @override
  String get genTitle => 'Generate';

  @override
  String get genModePart => 'Part';

  @override
  String get genModeSample => 'Sample';

  @override
  String get genIntroPart =>
      'Writes a drum, bass, chord, melody or pad part in the song\'s key, tempo and chords. Made on this computer, no model needed.';

  @override
  String get genIntroSample =>
      'Makes a one-shot or a loop from a description, in the song\'s key and tempo, with our synths and drums. A MIDI file is saved beside it.';

  @override
  String get genPromptHint => 'Describe it: a busy funk bass, a calm hip-hop beat…';

  @override
  String get genPromptRead => 'Use the description';

  @override
  String get genRole => 'Instrument';

  @override
  String get genRoleDrums => 'Drums';

  @override
  String get genRoleBass => 'Bass';

  @override
  String get genRoleChords => 'Chords';

  @override
  String get genRoleMelody => 'Melody';

  @override
  String get genRolePad => 'Pad';

  @override
  String get genStyle => 'Style';

  @override
  String get genMatch => 'Match the song';

  @override
  String get genMatchHint => 'Picks the instrument the song lacks, a style for its tempo, and its key and energy.';

  @override
  String get genKey => 'Key';

  @override
  String genKeyDetected(String key) {
    return 'Found in the song: $key';
  }

  @override
  String get genKeyGuess => 'The song has no notes yet: pick a key.';

  @override
  String get genEnergy => 'Energy';

  @override
  String get genCalm => 'Calm';

  @override
  String get genMedium => 'Medium';

  @override
  String get genBusy => 'Busy';

  @override
  String get genRegister => 'Register';

  @override
  String get genLow => 'Low';

  @override
  String get genMid => 'Middle';

  @override
  String get genHigh => 'High';

  @override
  String get genRange => 'Where';

  @override
  String get genRangeLoop => 'Loop range';

  @override
  String genRangeSection(String name) {
    return 'Section: $name';
  }

  @override
  String get genRangeSong => 'Whole song';

  @override
  String genRangeBars(int n) {
    return '$n bars from the play position';
  }

  @override
  String get genTarget => 'Onto';

  @override
  String get genTargetNew => 'A new track';

  @override
  String genTargetReplace(String track) {
    return 'Replace on $track';
  }

  @override
  String get genOutput => 'As';

  @override
  String get genOutputNotes => 'Notes (MIDI)';

  @override
  String get genOutputAudio => 'Audio';

  @override
  String get genWriteChords => 'Write the chords into the chord track';

  @override
  String get genGenerate => 'Generate';

  @override
  String get genAgain => 'Another take';

  @override
  String get genWorking => 'Working…';

  @override
  String genDonePart(String name, int bars) {
    return 'Added: $name, $bars bars. Undo takes it away.';
  }

  @override
  String get genNothing => 'Nothing to play in that range.';

  @override
  String genFailed(String error) {
    return 'Could not make it: $error';
  }

  @override
  String get genKind => 'Kind';

  @override
  String get genOneShot => 'One-shot';

  @override
  String get genLoop => 'Loop';

  @override
  String get genBars => 'Bars';

  @override
  String genSound(String name) {
    return 'Sound: $name';
  }

  @override
  String get genMakeSample => 'Make the sample';

  @override
  String get genListen => 'Listen';

  @override
  String get genAddToSong => 'Add to the song';

  @override
  String get genShowFile => 'Show the file';

  @override
  String genSampleSaved(String name) {
    return 'Saved $name (WAV and MIDI).';
  }

  @override
  String genTempoNote(String bpm) {
    return 'Tempo $bpm BPM, from the song.';
  }

  @override
  String get histGenerate => 'Generate';

  @override
  String get menuTools => 'Tools';

  @override
  String get mixMenu => 'Mix and master…';

  @override
  String get mixTitle => 'Mix and master';

  @override
  String get mixIntro =>
      'Auto-mix gives every part its own insert, EQ, compression, space and a measured level. Mastering puts a finishing chain on the master and drives it to a loudness target. Both are one undo step, and the effects stay editable.';

  @override
  String get mixAuto => 'Auto-mix';

  @override
  String get mixStyle => 'Style';

  @override
  String get mixRun => 'Mix the song';

  @override
  String get mixReverbBus => 'Auto reverb';

  @override
  String get mixDelayBus => 'Auto delay';

  @override
  String mixDone(int count) {
    return 'Mixed $count inserts.';
  }

  @override
  String get mixNotMeasured =>
      'The levels could not be measured (no audio engine); routing, EQ, compression and sends were set.';

  @override
  String mixLine(String name, String role, String measured, String target) {
    return '$name ($role): $measured → $target LUFS';
  }

  @override
  String get mixRoleKick => 'kick';

  @override
  String get mixRoleSnare => 'snare';

  @override
  String get mixRoleHats => 'hats';

  @override
  String get mixRolePerc => 'percussion';

  @override
  String get mixRoleDrums => 'drums';

  @override
  String get mixRoleBass => 'bass';

  @override
  String get mixRoleKeys => 'keys';

  @override
  String get mixRolePad => 'pad';

  @override
  String get mixRoleLead => 'lead';

  @override
  String get mixRoleVocal => 'vocal';

  @override
  String get mixRoleAudio => 'audio';

  @override
  String get masterTitle => 'One-click mastering';

  @override
  String get masterStyle => 'Sound';

  @override
  String get masterTarget => 'Loudness';

  @override
  String get masterTargetStreaming => 'Streaming (−14 LUFS)';

  @override
  String get masterTargetLoud => 'Loud (−10 LUFS)';

  @override
  String get masterTargetClub => 'Club (−8 LUFS)';

  @override
  String get masterTargetPodcast => 'Podcast (−16 LUFS)';

  @override
  String get masterTargetDynamic => 'Dynamic (−18 LUFS)';

  @override
  String get masterRun => 'Master the song';

  @override
  String masterDone(String lufs, String peak) {
    return 'Mastered: $lufs LUFS, true peak $peak dBTP.';
  }

  @override
  String get masterNoRoom => 'The master needs four free effect slots in a row.';

  @override
  String get masterSilent => 'The song is silent: there is nothing to master.';

  @override
  String get mixWorking => 'Rendering and measuring…';

  @override
  String get histAutoMix => 'Auto-mix';

  @override
  String get histMaster => 'Mastering';

  @override
  String get autoMixNothing => 'There is nothing to mix yet: no channel has notes and no track has audio.';

  @override
  String get toolsMenu => 'Audio tools…';

  @override
  String get toolsTitle => 'Audio tools';

  @override
  String get toolsWorking => 'Working…';

  @override
  String get toolsAnalyzing => 'Listening for tempo, key and chords…';

  @override
  String get toolsListening => 'Writing down the notes…';

  @override
  String get toolsSeparating => 'Separating…';

  @override
  String get toolsAnalysis => 'What is in it';

  @override
  String get toolsTempo => 'Tempo';

  @override
  String get toolsNoPulse => 'No steady beat';

  @override
  String toolsOrKey(String key) {
    return 'or $key';
  }

  @override
  String get toolsChords => 'Chords';

  @override
  String get toolsLoudness => 'Loudness';

  @override
  String get toolsPeak => 'peak';

  @override
  String get toolsTruePeak => 'true peak';

  @override
  String get toolsClipping => 'Clipping';

  @override
  String get toolsNoClipping => 'None found';

  @override
  String toolsClipped(String samples, int regions) {
    return '$samples clipped samples in $regions places';
  }

  @override
  String get toolsUseTempo => 'Use this tempo for the song';

  @override
  String get toolsWriteChords => 'Write the chords into the chord track';

  @override
  String get toolsRepair => 'Repair the clipping';

  @override
  String toolsTempoSet(String bpm) {
    return 'The song is at $bpm BPM now.';
  }

  @override
  String get toolsNoChords => 'No chords were heard in the clip.';

  @override
  String toolsChordsWritten(int count) {
    return '$count chords written.';
  }

  @override
  String toolsRepaired(int regions, String peak) {
    return 'Repaired $regions places; the peak is $peak dB. The clip plays the repaired copy (undo goes back).';
  }

  @override
  String get toolsToMidi => 'Audio to MIDI';

  @override
  String get toolsMidiMelody => 'Melody (one voice)';

  @override
  String get toolsMidiChords => 'Chords (several voices)';

  @override
  String get toolsMidiDrums => 'Drums';

  @override
  String get toolsNoNotes => 'No notes were heard.';

  @override
  String toolsMidiDone(int count) {
    return '$count notes on a new channel and track.';
  }

  @override
  String get toolsStems => 'Separate into stems';

  @override
  String get toolsStemsNote =>
      'Works on this computer without a model, by sound type, register and panning: drums and bass come out well, vocals and instruments roughly. Each stem lands on its own track (solo and mute as usual); the original clip is muted.';

  @override
  String get toolsSeparate => 'Separate';

  @override
  String get toolsCancel => 'Stop';

  @override
  String toolsStemsDone(int count) {
    return '$count stems on new tracks.';
  }

  @override
  String get stemVocals => 'Vocals';

  @override
  String get stemDrums => 'Drums';

  @override
  String get stemBass => 'Bass';

  @override
  String get stemOther => 'Other';

  @override
  String get stemKick => 'Kick';

  @override
  String get stemSnare => 'Snare';

  @override
  String get stemHats => 'Hi-hat';

  @override
  String get histDetectChords => 'Chords from audio';

  @override
  String get histAudioToMidi => 'Audio to MIDI';

  @override
  String get histSeparate => 'Separate stems';

  @override
  String get clipCheckTitle => 'Clipping';

  @override
  String get clipCheckRun => 'Check the song';

  @override
  String get clipCheckRepair => 'Repair the clipped files';

  @override
  String get clipCheckNoMix => 'The mix could not be rendered (no audio engine).';

  @override
  String clipCheckMixClips(String peak) {
    return 'The mix goes over 0 dB (true peak $peak dBTP): lower the master or master the song.';
  }

  @override
  String clipCheckMixOk(String peak) {
    return 'The mix stays under 0 dB (true peak $peak dBTP).';
  }

  @override
  String get clipCheckFilesOk => 'No audio file in the song is clipped.';

  @override
  String clipCheckFiles(int count) {
    return '$count clips play clipped audio (clipped samples):';
  }

  @override
  String clipCheckRepaired(int count) {
    return '$count files repaired; their clips play the repaired copies.';
  }

  @override
  String get histRepairClipping => 'Repair clipping';

  @override
  String get toolsMenuSelected => 'Audio tools for the selected clip…';

  @override
  String get toolsSelectClip => 'Select an audio clip in the playlist first.';

  @override
  String get aiToolGeneratePart => 'Writing a part';

  @override
  String get aiToolMakeSample => 'Making a sample';

  @override
  String get aiToolAutoMix => 'Mixing the song';

  @override
  String get aiToolMaster => 'Mastering the song';

  @override
  String get aiToolAnalyze => 'Listening to an audio clip';

  @override
  String get aiToolToMidi => 'Writing notes from audio';

  @override
  String get aiToolStems => 'Separating stems';

  @override
  String get aiToolHelp => 'Looking up help';

  @override
  String get aiBuiltin => 'Built-in';

  @override
  String get aiLocal => 'Local model';

  @override
  String get aiBuiltinDoes => 'No model, no internet';

  @override
  String get aiLocalDoes => 'Runs on this computer';

  @override
  String get aiBuiltinNote =>
      'Always available. It understands plain requests in English and Persian, writes parts, makes samples, mixes, masters, analyses audio and answers how the app works, then offers the next step and waits for your yes. Nothing leaves this computer.';

  @override
  String get aiBuiltinOn => 'Always on';

  @override
  String get aiLocalNote =>
      'The address of an OpenAI-compatible server on this computer, such as Ollama, llama.cpp or LM Studio. The app never installs one or downloads a model by itself; what you write stays on this computer.';

  @override
  String aiLocalAddressOf(String name) {
    return 'Server address of $name';
  }

  @override
  String get aiLocalGet => 'Get Ollama';

  @override
  String get aiLocalNone => 'No address';

  @override
  String get aiBuiltinWelcome =>
      'The built-in assistant answers: it works without a model or the internet and understands short requests. For free conversation, add a local model or a service key.';

  @override
  String get aiBuiltinExample1 => 'Add drums and a funk bass';

  @override
  String get aiBuiltinExample2 => 'Mix it lo-fi, then master for streaming';

  @override
  String get aiBuiltinExample3 => 'How does comping work?';

  @override
  String get aiAddModel => 'Add a model';

  @override
  String get kilnBuiltin => 'Built-in amp. Load a .nam model to play a captured amp or pedal.';

  @override
  String kilnLoading(String name) {
    return 'Loading $name…';
  }

  @override
  String kilnModel(String name, String kind, String rate) {
    return '$name · $kind · $rate kHz';
  }

  @override
  String get kilnResampled => 'converted to the engine rate';

  @override
  String kilnProblem(String name, String problem) {
    return '$name could not be loaded: $problem';
  }

  @override
  String get kilnLoadModel => 'Load model…';

  @override
  String get kilnClearModel => 'Built-in amp';

  @override
  String get kilnFileKind => 'Amp models';

  @override
  String get kilnTone => 'Tone';

  @override
  String get kilnToneHint => 'clean, warm, tight metal, bright crunch…';

  @override
  String get kilnToneApply => 'Set';

  @override
  String get kilnToneUnknown => 'No tone words found. Try clean, crunch, metal, warm, bright, dark, tight or fat.';

  @override
  String kilnToneDone(String words) {
    return 'Set from: $words';
  }

  @override
  String get kilnNoRoom => 'The amp is set; the insert has no free slot after it for the EQ.';

  @override
  String get kilnMatch => 'Match a reference…';

  @override
  String get kilnMatching => 'Listening to both…';

  @override
  String get kilnMatchDone => 'The EQ after the amp now follows the reference.';

  @override
  String get kilnMatchNothing => 'Nothing to compare: the track or the reference is silent.';

  @override
  String kilnMatchFailed(String problem) {
    return 'The match did not work: $problem';
  }

  @override
  String get histAmpModel => 'Amp model';

  @override
  String get histAmpTone => 'Amp tone';
}
