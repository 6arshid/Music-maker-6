import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../model/song_settings.dart';
import '../automation/automation_state.dart';

enum TimeFormat { barsBeats, minutesSeconds }

/// Transport settings owned by the UI. Every change is forwarded to the
/// audio engine; the play position comes back through telemetry.
@immutable
class TransportState {
  const TransportState({
    this.playing = false,
    this.recording = false,
    this.songMode = false,
    this.tempo = 130,
    this.beatsPerBar = 4,
    this.beatUnit = 4,
    this.metronome = false,
    this.countIn = false,
    this.loop = true,
    this.timeFormat = TimeFormat.barsBeats,
    this.recordNotes = true,
    this.recordAutomation = true,
    this.recordAudio = true,
    this.punch = false,
  });

  final bool playing;
  final bool recording;
  final bool songMode;
  final double tempo;
  final int beatsPerBar;
  final int beatUnit;
  final bool metronome;
  final bool countIn;
  final bool loop;
  final TimeFormat timeFormat;

  /// Record filter: what recording captures (notes in pattern mode;
  /// automation and audio in song mode).
  final bool recordNotes;
  final bool recordAutomation;
  final bool recordAudio;

  /// Audio recording only inside the loop range (punch in / out).
  final bool punch;

  static const minTempo = 20.0;
  static const maxTempo = 400.0;
  static const defaultTempo = 130.0;
  static const ppq = 960;
  static const allowedBeatUnits = [2, 4, 8, 16];

  TransportState copyWith({
    bool? playing,
    bool? recording,
    bool? songMode,
    double? tempo,
    int? beatsPerBar,
    int? beatUnit,
    bool? metronome,
    bool? countIn,
    bool? loop,
    TimeFormat? timeFormat,
    bool? recordNotes,
    bool? recordAutomation,
    bool? recordAudio,
    bool? punch,
  }) => TransportState(
    playing: playing ?? this.playing,
    recording: recording ?? this.recording,
    songMode: songMode ?? this.songMode,
    tempo: tempo ?? this.tempo,
    beatsPerBar: beatsPerBar ?? this.beatsPerBar,
    beatUnit: beatUnit ?? this.beatUnit,
    metronome: metronome ?? this.metronome,
    countIn: countIn ?? this.countIn,
    loop: loop ?? this.loop,
    timeFormat: timeFormat ?? this.timeFormat,
    recordNotes: recordNotes ?? this.recordNotes,
    recordAutomation: recordAutomation ?? this.recordAutomation,
    recordAudio: recordAudio ?? this.recordAudio,
    punch: punch ?? this.punch,
  );

  /// Ticks per beat of the time signature (a beat is 1/beatUnit note).
  int get ticksPerBeat => ppq * 4 ~/ beatUnit;

  int get ticksPerBar => ticksPerBeat * beatsPerBar;

  /// "001:01:000" — bar:beat:tick, 1-based bar and beat.
  String formatBarsBeats(int ticks) {
    final bar = ticks ~/ ticksPerBar + 1;
    final beat = (ticks % ticksPerBar) ~/ ticksPerBeat + 1;
    final tick = ticks % ticksPerBeat;
    return '${bar.toString().padLeft(3, '0')}:${beat.toString().padLeft(2, '0')}:${tick.toString().padLeft(3, '0')}';
  }

  /// "00:00.000" — minutes:seconds.millis at a constant tempo.
  String formatMinutesSeconds(int ticks) {
    final seconds = ticks / ppq * 60 / tempo;
    final m = seconds ~/ 60;
    final s = seconds - m * 60;
    final whole = s.floor();
    final ms = ((s - whole) * 1000).floor();
    return '${m.toString().padLeft(2, '0')}:${whole.toString().padLeft(2, '0')}.${ms.toString().padLeft(3, '0')}';
  }

  String positionText(int ticks) =>
      timeFormat == TimeFormat.barsBeats ? formatBarsBeats(ticks) : formatMinutesSeconds(ticks);

  int beatsPerBarBeside(int dir) => (beatsPerBar + dir).clamp(1, 16);

  int beatUnitBeside(int dir) =>
      allowedBeatUnits[(allowedBeatUnits.indexOf(beatUnit) + dir).clamp(0, allowedBeatUnits.length - 1)];

  /// Tempo readout with three decimals, e.g. "130.000".
  String get tempoText => tempo.toStringAsFixed(3).padLeft(7, ' ');
}

final transportProvider = NotifierProvider<TransportNotifier, TransportState>(TransportNotifier.new);

class TransportNotifier extends Notifier<TransportState> {
  final tapTempo = TapTempo();

  EngineApi get _engine => ref.read(engineApiProvider);

  @override
  TransportState build() {
    final s = const TransportState();
    final e = ref.read(engineApiProvider);
    e.setTempo(s.tempo);
    e.setSignature(s.beatsPerBar, s.beatUnit);
    e.setLoop(s.loop);
    // The engine stops by itself at the end of the song (loop off).
    ref.listen<bool>(enginePlayingProvider, (prev, next) {
      if (prev == true && !next && state.playing) {
        ref.read(automationProvider).stopping();
        if (state.recording) _engine.setRecordArmed(false);
        state = state.copyWith(playing: false, recording: false);
      }
    });
    return s;
  }

  /// Play button: play / pause (keeps the position).
  void togglePlay() {
    if (state.playing) {
      ref.read(automationProvider).stopping();
      _engine.pause();
    } else {
      _engine.play();
    }
    state = state.copyWith(playing: !state.playing);
  }

  /// Space bar: play from the start / stop and rewind.
  void togglePlayStop() => state.playing ? stop() : togglePlay();

  void stop() {
    if (state.playing) ref.read(automationProvider).stopping();
    _engine.stop();
    if (state.recording) _engine.setRecordArmed(false);
    state = state.copyWith(playing: false, recording: false);
  }

  void toggleRecordNotes() => state = state.copyWith(recordNotes: !state.recordNotes);
  void toggleRecordAutomation() => state = state.copyWith(recordAutomation: !state.recordAutomation);
  void toggleRecordAudio() => state = state.copyWith(recordAudio: !state.recordAudio);
  void togglePunch() => state = state.copyWith(punch: !state.punch);

  void toggleRecord() {
    _engine.setRecordArmed(!state.recording);
    state = state.copyWith(recording: !state.recording);
  }

  void setSongMode(bool song) {
    if (song == state.songMode) return;
    // Leaving the song while it plays: its lanes stop, their values stay.
    if (!song && state.playing) ref.read(automationProvider).stopping();
    _engine.setSongMode(song);
    state = state.copyWith(songMode: song);
  }

  void setTempo(double bpm) {
    final t = (bpm * 1000).round().clamp(20000, 400000) / 1000;
    if (t == state.tempo) return;
    _engine.setTempo(t);
    state = state.copyWith(tempo: t);
  }

  void toggleMetronome() {
    _engine.setMetronome(!state.metronome);
    state = state.copyWith(metronome: !state.metronome);
  }

  void toggleCountIn() {
    _engine.setCountIn(!state.countIn);
    state = state.copyWith(countIn: !state.countIn);
  }

  /// Song mode: loop the loop range (or the whole song), or stop at the
  /// end.
  void toggleLoop() {
    _engine.setLoop(!state.loop);
    state = state.copyWith(loop: !state.loop);
  }

  /// Sets the play position and switches to song mode (clicks on the
  /// playlist ruler).
  void locateSong(int ticks) {
    setSongMode(true);
    _engine.setPosition(ticks.toDouble());
  }

  /// Tempo, signature and mode, as saved with a project.
  SongSettings get song => SongSettings(
    tempo: state.tempo,
    beatsPerBar: state.beatsPerBar,
    beatUnit: state.beatUnit,
    songMode: state.songMode,
  );

  /// Takes on the song settings of an opened project.
  void applySong(SongSettings s) {
    setTempo(s.tempo);
    if (s.beatsPerBar != state.beatsPerBar || s.beatUnit != state.beatUnit) _setSignature(s.beatsPerBar, s.beatUnit);
    setSongMode(s.songMode);
  }

  void toggleTimeFormat() => state = state.copyWith(
    timeFormat: state.timeFormat == TimeFormat.barsBeats ? TimeFormat.minutesSeconds : TimeFormat.barsBeats,
  );

  /// Cycles 1..16 beats per bar.
  void cycleBeatsPerBar() => _setSignature(state.beatsPerBar % 16 + 1, state.beatUnit);

  void cycleBeatUnit() {
    const units = TransportState.allowedBeatUnits;
    _setSignature(state.beatsPerBar, units[(units.indexOf(state.beatUnit) + 1) % units.length]);
  }

  /// One up or down, not round the end.
  void stepBeatsPerBar(int dir) => _setSignature(state.beatsPerBarBeside(dir), state.beatUnit);

  void stepBeatUnit(int dir) => _setSignature(state.beatsPerBar, state.beatUnitBeside(dir));

  void _setSignature(int beats, int unit) {
    _engine.setSignature(beats, unit);
    state = state.copyWith(beatsPerBar: beats, beatUnit: unit);
  }

  /// Registers a tap; applies the tempo once at least two taps are in.
  void tap([Duration? now]) {
    final bpm = tapTempo.tap(now ?? Duration(microseconds: DateTime.now().microsecondsSinceEpoch));
    if (bpm != null) setTempo(bpm);
  }
}

/// Tap-tempo estimator: averages the intervals of recent taps; a pause
/// longer than [resetAfter] starts a new measurement.
class TapTempo {
  TapTempo({this.resetAfter = const Duration(seconds: 2), this.window = 8});

  final Duration resetAfter;
  final int window;
  final List<Duration> _taps = [];

  /// Returns the BPM estimate (clamped to 20–400) or null if not enough taps.
  double? tap(Duration timestamp) {
    if (_taps.isNotEmpty && timestamp - _taps.last > resetAfter) _taps.clear();
    _taps.add(timestamp);
    if (_taps.length > window) _taps.removeAt(0);
    if (_taps.length < 2) return null;
    final span = (_taps.last - _taps.first).inMicroseconds / (_taps.length - 1);
    if (span <= 0) return null;
    return (60e6 / span).clamp(TransportState.minTempo, TransportState.maxTempo);
  }

  void reset() => _taps.clear();
}
