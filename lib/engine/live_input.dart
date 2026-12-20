import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../design/typing.dart';
import '../features/channel_rack/rack_state.dart';
import '../features/transport/transport_state.dart';
import '../model/project.dart';
import '../model/project_notifier.dart';
import 'engine_api.dart';
import 'engine_sync.dart';

/// Channel that live notes (MIDI, computer keyboard, on-screen keys) play
/// and record into: the selected channel in the rack, else the first one.
final liveTargetProvider = Provider<int?>((ref) {
  final all = ref.watch(liveTargetsProvider);
  return all.isEmpty ? null : all.first;
});

/// Every channel that live notes play and record into: all the channels
/// selected in the rack (several are armed together and record the same
/// performance), else the first one. The first is [liveTargetProvider].
final liveTargetsProvider = Provider<List<int>>((ref) {
  final channels = ref.watch(projectProvider.select((p) => p.channels));
  final selected = ref.watch(rackViewProvider.select((v) => v.selected));
  final out = [
    for (final c in channels)
      if (selected.contains(c.id)) c.id,
  ];
  if (out.isEmpty && channels.isNotEmpty) out.add(channels.first.id);
  return List.unmodifiable(out);
});

/// Computer-keyboard piano: two rows of keys = two octaves.
@immutable
class KeyboardPianoState {
  const KeyboardPianoState({this.enabled = false, this.octave = 4});
  final bool enabled;

  /// Octave of the lower row (4 → Z = C4 = key 60).
  final int octave;

  int get baseKey => (octave + 1) * 12;

  /// Whether this key plays (or changes the octave) right now. Such keys
  /// do nothing else: the app's one-key shortcuts wait.
  bool uses(KeyEvent e) {
    final kb = HardwareKeyboard.instance;
    if (!enabled || isTyping || kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return false;
    return pianoKeyMap.containsKey(e.physicalKey) ||
        e.physicalKey == PhysicalKeyboardKey.bracketLeft ||
        e.physicalKey == PhysicalKeyboardKey.bracketRight;
  }
}

/// Physical keys (layout-independent, so it works with a Persian layout)
/// → semitone offset from the base key.
final Map<PhysicalKeyboardKey, int> pianoKeyMap = {
  PhysicalKeyboardKey.keyZ: 0,
  PhysicalKeyboardKey.keyS: 1,
  PhysicalKeyboardKey.keyX: 2,
  PhysicalKeyboardKey.keyD: 3,
  PhysicalKeyboardKey.keyC: 4,
  PhysicalKeyboardKey.keyV: 5,
  PhysicalKeyboardKey.keyG: 6,
  PhysicalKeyboardKey.keyB: 7,
  PhysicalKeyboardKey.keyH: 8,
  PhysicalKeyboardKey.keyN: 9,
  PhysicalKeyboardKey.keyJ: 10,
  PhysicalKeyboardKey.keyM: 11,
  PhysicalKeyboardKey.comma: 12,
  PhysicalKeyboardKey.keyL: 13,
  PhysicalKeyboardKey.period: 14,
  PhysicalKeyboardKey.semicolon: 15,
  PhysicalKeyboardKey.slash: 16,
  PhysicalKeyboardKey.keyQ: 12,
  PhysicalKeyboardKey.digit2: 13,
  PhysicalKeyboardKey.keyW: 14,
  PhysicalKeyboardKey.digit3: 15,
  PhysicalKeyboardKey.keyE: 16,
  PhysicalKeyboardKey.keyR: 17,
  PhysicalKeyboardKey.digit5: 18,
  PhysicalKeyboardKey.keyT: 19,
  PhysicalKeyboardKey.digit6: 20,
  PhysicalKeyboardKey.keyY: 21,
  PhysicalKeyboardKey.digit7: 22,
  PhysicalKeyboardKey.keyU: 23,
  PhysicalKeyboardKey.keyI: 24,
  PhysicalKeyboardKey.digit9: 25,
  PhysicalKeyboardKey.keyO: 26,
  PhysicalKeyboardKey.digit0: 27,
  PhysicalKeyboardKey.keyP: 28,
};

final keyboardPianoProvider = NotifierProvider<KeyboardPianoNotifier, KeyboardPianoState>(KeyboardPianoNotifier.new);

class KeyboardPianoNotifier extends Notifier<KeyboardPianoState> {
  @override
  KeyboardPianoState build() => const KeyboardPianoState();

  void toggle() => setEnabled(!state.enabled);

  void setEnabled(bool on) {
    if (on == state.enabled) return;
    if (!on) ref.read(liveInputProvider).releaseSource(NoteSource.keyboard);
    state = KeyboardPianoState(enabled: on, octave: state.octave);
  }

  void shiftOctave(int d) {
    ref.read(liveInputProvider).releaseSource(NoteSource.keyboard);
    state = KeyboardPianoState(enabled: state.enabled, octave: (state.octave + d).clamp(0, 8));
  }
}

enum NoteSource { keyboard, midi, mouse }

/// Keys currently held from any live source (for on-screen highlights).
final heldKeysProvider = NotifierProvider<HeldKeys, Set<int>>(HeldKeys.new);

class HeldKeys extends Notifier<Set<int>> {
  @override
  Set<int> build() => const {};

  void set(Set<int> keys) => state = Set.unmodifiable(keys);
}

/// Routes live notes to the engine, tracks held keys and records notes
/// into the current pattern while recording.
final liveInputProvider = Provider<LiveInput>((ref) {
  final input = LiveInput(ref);
  ref.onDispose(input.dispose);
  return input;
});

class LiveInput {
  LiveInput(this.ref) {
    HardwareKeyboard.instance.addHandler(_onKey);
    _midiSub = ref.read(engineApiProvider).midiEvents().listen(_onMidi);
    _targetSub = ref.listen<List<int>>(liveTargetsProvider, (prev, next) {
      if (_held.isNotEmpty || _recording.isNotEmpty) _releaseAll(prev ?? const []);
      final first = next.firstOrNull;
      if (prev?.firstOrNull != first || prev == null) {
        ref.read(engineApiProvider).midiSetTarget(first);
      }
    }, fireImmediately: true);
    _playSub = ref.listen<bool>(enginePlayingProvider, (prev, playing) {
      if (playing && prev != true) {
        _take++;
      } else if (!playing && prev == true) {
        _flushRecording();
        ref.read(projectProvider.notifier).seal();
      }
    });
  }

  final Ref ref;
  StreamSubscription<MidiEvent>? _midiSub;
  ProviderSubscription<List<int>>? _targetSub;
  ProviderSubscription<bool>? _playSub;

  /// key → source that holds it.
  final Map<int, NoteSource> _held = {};
  final Map<PhysicalKeyboardKey, int> _keyboardHeld = {};

  /// key → (start tick, velocity) of notes being recorded.
  final Map<int, (double, double)> _recording = {};
  int _take = 0;

  /// Notes recorded but not yet committed (committed on note-off).
  @visibleForTesting
  int get recordingCount => _recording.length;

  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _midiSub?.cancel();
    _targetSub?.close();
    _playSub?.close();
  }

  /// Engine position, read from the telemetry this object keeps listened
  /// (a derived provider nobody watches could return a stale value).
  double get _position => ref.read(telemetryProvider).value?.positionTicks ?? 0;

  bool get _recordingActive {
    final t = ref.read(transportProvider);
    return t.recording && t.recordNotes && ref.read(enginePlayingProvider) && !t.songMode;
  }

  /// Plays [key] on the live target (MIDI notes are already playing in the
  /// engine; pass [sendToEngine] false for those).
  void noteOn(int key, double velocity, NoteSource source, {bool sendToEngine = true}) {
    final targets = ref.read(liveTargetsProvider);
    final target = targets.firstOrNull;
    if (target == null || key < 0 || key > 127) return;
    final engine = ref.read(engineApiProvider);
    // The engine plays MIDI into the first target itself; the others are
    // played from here.
    for (final t in sendToEngine ? targets : targets.skip(1)) {
      if (_held.containsKey(key)) engine.noteOff(t, key);
      engine.noteOn(t, key, velocity);
    }
    _held[key] = source;
    _publish();
    if (_recordingActive) _recording[key] = (_position, velocity);
  }

  void noteOff(int key, NoteSource source, {bool sendToEngine = true}) {
    if (_held[key] != source) return;
    _held.remove(key);
    final targets = ref.read(liveTargetsProvider);
    final engine = ref.read(engineApiProvider);
    for (final t in sendToEngine ? targets : targets.skip(1)) {
      engine.noteOff(t, key);
    }
    _publish();
    final rec = _recording.remove(key);
    if (rec != null) {
      for (final t in targets) {
        _commit(t, key, rec.$1, rec.$2, _position);
      }
    }
  }

  void releaseSource(NoteSource source) {
    for (final k in [..._held.keys]) {
      if (_held[k] == source) noteOff(k, source);
    }
    if (source == NoteSource.keyboard) _keyboardHeld.clear();
  }

  void _releaseAll(List<int> channels) {
    final engine = ref.read(engineApiProvider);
    for (final k in _held.keys) {
      for (final (i, channel) in channels.indexed) {
        // The engine releases MIDI notes on its own target (the first).
        if (i == 0 && _held[k] == NoteSource.midi) continue;
        engine.noteOff(channel, k);
      }
    }
    _held.clear();
    _keyboardHeld.clear();
    _recording.clear();
    _publish();
  }

  void _publish() => ref.read(heldKeysProvider.notifier).set(_held.keys.toSet());

  void _commit(int channelId, int key, double start, double velocity, double end) {
    final pattern = ref.read(projectProvider).pattern;
    final len = pattern.lengthTicks;
    var length = (end - start).round();
    if (length <= 0) length += len; // the pattern wrapped while held
    final note = Note(
      start: start.round().clamp(0, len - 1),
      length: length.clamp(stepTicks ~/ 8, len * 4),
      key: key,
      velocity: velocity.clamp(0.05, 1.0),
    );
    ref.read(projectProvider.notifier).addRecordedNotes(channelId, [note], mergeKey: 'record:$_take');
  }

  void _flushRecording() {
    final end = _position;
    for (final target in ref.read(liveTargetsProvider)) {
      for (final e in _recording.entries) {
        _commit(target, e.key, e.value.$1, e.value.$2, end);
      }
    }
    _recording.clear();
  }

  void _onMidi(MidiEvent e) {
    switch (e.kind) {
      case 1:
        noteOn(e.data, e.value, NoteSource.midi, sendToEngine: false);
      case 0:
        noteOff(e.data, NoteSource.midi, sendToEngine: false);
    }
  }

  bool _onKey(KeyEvent e) {
    final piano = ref.read(keyboardPianoProvider);
    // A key let go ends its note, whatever has happened in between (Ctrl
    // pressed, a text field clicked).
    if (e is KeyUpEvent) {
      final key = _keyboardHeld.remove(e.physicalKey);
      if (key == null) return false;
      noteOff(key, NoteSource.keyboard);
      return true;
    }
    if (!piano.uses(e)) return false;
    if (e is KeyDownEvent) {
      if (e.physicalKey == PhysicalKeyboardKey.bracketLeft) {
        ref.read(keyboardPianoProvider.notifier).shiftOctave(-1);
        return true;
      }
      if (e.physicalKey == PhysicalKeyboardKey.bracketRight) {
        ref.read(keyboardPianoProvider.notifier).shiftOctave(1);
        return true;
      }
    }
    final offset = pianoKeyMap[e.physicalKey];
    if (offset == null) return false;
    if (e is KeyDownEvent) {
      final key = piano.baseKey + offset;
      _keyboardHeld[e.physicalKey] = key;
      noteOn(key, 0.8, NoteSource.keyboard);
    }
    // Repeats are swallowed so held keys don't retrigger.
    return true;
  }
}

/// MIDI input device selection (persisted).
@immutable
class MidiInputState {
  const MidiInputState({this.ports = const [], this.openId, this.openName, this.error});
  final List<MidiPort> ports;
  final String? openId;
  final String? openName;
  final String? error;
}

final midiInputProvider = NotifierProvider<MidiInputNotifier, MidiInputState>(MidiInputNotifier.new);

class MidiInputNotifier extends Notifier<MidiInputState> {
  static const prefsKey = 'midi.inputId';

  @override
  MidiInputState build() => const MidiInputState();

  EngineApi get _engine => ref.read(engineApiProvider);

  Future<void> refresh() async {
    try {
      final ports = await _engine.midiInputs();
      state = MidiInputState(ports: ports, openId: state.openId, openName: state.openName);
    } catch (e) {
      state = MidiInputState(ports: const [], openId: state.openId, openName: state.openName, error: '$e');
    }
  }

  /// Opens the saved device if it is connected.
  Future<void> startSaved() async {
    await refresh();
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(prefsKey);
    if (id != null && state.ports.any((p) => p.id == id)) await select(id, persist: false);
  }

  Future<void> select(String? id, {bool persist = true}) async {
    try {
      if (id == null) {
        await _engine.midiClose();
        state = MidiInputState(ports: state.ports);
      } else {
        final name = await _engine.midiOpen(id);
        state = MidiInputState(ports: state.ports, openId: id, openName: name);
      }
      if (persist) {
        final prefs = await SharedPreferences.getInstance();
        id == null ? await prefs.remove(prefsKey) : await prefs.setString(prefsKey, id);
      }
    } catch (e) {
      state = MidiInputState(ports: state.ports, error: '$e');
    }
  }
}
