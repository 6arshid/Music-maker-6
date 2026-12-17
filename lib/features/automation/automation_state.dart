import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/monotonic.dart';
import '../../engine/engine_api.dart';
import '../../engine/engine_sync.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../plugins/plugin_state.dart';
import '../transport/transport_state.dart';

/// Lanes of the automated parameters, from the playlist.
final automationLanesProvider = Provider<Map<String, AutoLane>>(
  (ref) => buildLanes(ref.watch(projectProvider.select((p) => p.arrangement))),
);

/// Knob position the automation of [target] sets right now: null when the
/// target has no lane or the song is not playing (the project's value
/// counts then).
final liveAutomationProvider = Provider.autoDispose.family<double?, String>((ref, target) {
  final lane = ref.watch(automationLanesProvider.select((m) => m[target]));
  if (lane == null) return null;
  if (!ref.watch(transportProvider.select((t) => t.playing && t.songMode))) return null;
  return lane.valueAt(ref.watch(playheadProvider));
});

/// The tempo at [tick] of what plays: that of the tempo lane in song mode,
/// else the one of the transport.
double tempoAt(Ref ref, double tick) {
  final t = ref.read(transportProvider);
  final lane = t.songMode ? ref.read(automationLanesProvider)[tempoTarget] : null;
  return lane == null ? t.tempo : tempoMap.value(lane.valueAt(tick));
}

/// Targets whose control the user holds (their lanes wait).
final touchedTargetsProvider = NotifierProvider<TouchedTargets, Set<String>>(TouchedTargets.new);

class TouchedTargets extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void set(Set<String> targets) {
    if (!setEquals(targets, state)) state = Set.unmodifiable(targets);
  }
}

/// A parameter waiting for a MIDI controller (MIDI learn).
typedef MidiLearnTarget = ({String target, String name});

final midiLearnProvider = NotifierProvider<MidiLearnNotifier, MidiLearnTarget?>(MidiLearnNotifier.new);

class MidiLearnNotifier extends Notifier<MidiLearnTarget?> {
  @override
  MidiLearnTarget? build() => null;

  void start(String target, String name) => state = (target: target, name: name);

  void cancel() => state = null;
}

/// One recorded control: a pass per run through the timeline (a loop
/// wrap starts a new one; later passes replace earlier ones).
class _Take {
  _Take(this.name);
  final String name;
  final List<List<(double, double)>> passes = [[]];
  Duration? _last;

  void add(double tick, double value, {required double heldUntil, required Duration now}) {
    var pass = passes.last;
    if (pass.isNotEmpty && tick + 1 < pass.last.$1) passes.add(pass = []);
    if (pass.isNotEmpty) {
      final (lastTick, lastValue) = pass.last;
      // The control was held still: keep its value until just before
      // this move instead of ramping across the pause.
      if (_last != null &&
          now - _last! > const Duration(milliseconds: 60) &&
          heldUntil > lastTick &&
          heldUntil < tick) {
        pass.add((heldUntil, lastValue));
      }
      if (pass.last.$1 == tick) pass.removeLast();
    }
    pass.add((tick, value));
    _last = now;
  }
}

/// Runs automation on the UI side: touch (a hand on an automated control
/// wins over its lane), automation recording, MIDI-controller links and
/// MIDI learn, and keeping the project in step with what the lanes set
/// when playback stops.
class AutomationController {
  AutomationController(this.ref) {
    _telemetry = ref.listen<AsyncValue<TelemetryFrame>>(telemetryProvider, (_, next) => _onFrame(next.value));
    _midi = _engine.midiEvents().listen(_onMidi);
  }

  final Ref ref;
  ProviderSubscription<AsyncValue<TelemetryFrame>>? _telemetry;
  StreamSubscription<MidiEvent>? _midi;

  /// Wheel, keys and MIDI have no "release": the lane takes over again
  /// after this pause.
  static const releaseDelay = Duration(milliseconds: 400);

  /// Engine position of the last frame while playing (the engine rewinds
  /// when it stops, so stopping uses this) and of the frame before it.
  double _tick = 0;
  double _prevTick = 0;
  bool _countIn = false;

  /// A playing frame arrived since the last stop ([_tick] is current).
  bool _played = false;
  late final Duration Function() _clock = ref.read(monotonicProvider);
  Duration _frameAt = Duration.zero;

  /// Touched target → release timer (null while a pointer holds it).
  final Map<String, Timer?> _touched = {};
  final Map<String, _Take> _takes = {};

  EngineApi get _engine => ref.read(engineApiProvider);

  void dispose() {
    _telemetry?.close();
    _midi?.cancel();
    for (final t in _touched.values) {
      t?.cancel();
    }
  }

  void _onFrame(TelemetryFrame? f) {
    if (f == null || !f.playing) return;
    _played = true;
    _prevTick = _tick;
    _tick = f.positionTicks;
    _countIn = f.countIn;
    _frameAt = _clock();
  }

  /// Where the playhead is now: the last frame's position moved on by the
  /// time since it (frames come at ~60 Hz).
  double get _now {
    final dt = math.min(0.05, (_clock() - _frameAt).inMicroseconds / 1e6);
    return _tick + dt * tempoAt(ref, _tick) / 60 * ppq;
  }

  // ---- touch -----------------------------------------------------------

  bool isTouched(String target) => _touched.containsKey(target);

  /// The user moves [target]'s control: its lane stops writing it. With
  /// [held] (a pointer is down) it waits for [release]; otherwise it
  /// releases itself after [releaseDelay].
  void touch(String target, {bool held = false}) {
    final known = _touched.containsKey(target);
    _touched[target]?.cancel();
    _touched[target] = held ? null : Timer(releaseDelay, () => release(target));
    if (!known) {
      _engine.touchAutomation(target, true);
      _publishTouched();
    }
  }

  void release(String target) {
    if (!_touched.containsKey(target)) return;
    _touched.remove(target)?.cancel();
    _engine.touchAutomation(target, false);
    _publishTouched();
  }

  void releaseAll() {
    for (final t in [..._touched.keys]) {
      release(t);
    }
  }

  void _publishTouched() => ref.read(touchedTargetsProvider.notifier).set(_touched.keys.toSet());

  // ---- recording -------------------------------------------------------

  bool get recordingAutomation {
    final t = ref.read(transportProvider);
    return t.recording && t.playing && t.songMode && t.recordAutomation && !_countIn;
  }

  /// A control of [target] moved to knob position [norm]: touches its
  /// lane and records the move while automation recording is on.
  void moved(String target, String name, double norm, {bool held = false}) {
    if (ref.read(automationLanesProvider).containsKey(target)) touch(target, held: held);
    if (!recordingAutomation) return;
    _takes.putIfAbsent(target, () => _Take(name)).add(_now, norm.clamp(0.0, 1.0), heldUntil: _prevTick, now: _clock());
  }

  /// Number of controls recorded in the current take.
  @visibleForTesting
  int get takeCount => _takes.length;

  // ---- stopping --------------------------------------------------------

  /// Playback is about to stop (or leave song mode): recorded passes
  /// become clips, and automated parameters keep the values their lanes
  /// set, in the project too — so the knobs, the next edit and the engine
  /// agree. Call before telling the engine to stop.
  void stopping() {
    final t = ref.read(transportProvider);
    final pn = ref.read(projectProvider.notifier);
    // A control moved since the last report has recorded behind it.
    final tick = _now;
    final played = _played;
    _played = false;
    final takes = [
      for (final e in _takes.entries)
        (
          target: e.key,
          name: e.value.name,
          passes: [
            for (final p in e.value.passes) [...p],
          ],
        ),
    ];
    _takes.clear();
    releaseAll();
    if (!t.songMode || !played) return;
    final base = ref.read(projectProvider);
    final recorded = takes.isEmpty ? base : pn.withAutomationTakes(base, takes);
    // The values first (no undo step: the engine already plays them), from
    // the lanes as they are after the recording; then the recording, so
    // the engine's full sync carries both.
    final lanes = buildLanes(recorded.arrangement);
    pn.applyAutomation((p) => applyLanes(p, lanes, tick));
    if (lanes[tempoTarget] case final lane?) {
      ref.read(transportProvider.notifier).setTempo(tempoMap.value(lane.valueAt(tick)));
    }
    if (takes.isNotEmpty) pn.addAutomationTakes(takes);
  }

  // ---- MIDI ------------------------------------------------------------

  void _onMidi(MidiEvent e) {
    if (e.kind != 2 && e.kind != 3) return;
    final source = e.kind == 3 ? MidiLink.pitchBend : e.data;
    if (e.kind == 2 && MidiLink.reserved(source)) return;
    final norm = e.kind == 3 ? (e.value + 1) / 2 : e.value;
    final learning = ref.read(midiLearnProvider);
    if (learning != null) {
      ref.read(projectProvider.notifier).setMidiLink(source, learning.target, learning.name);
      ref.read(midiLearnProvider.notifier).cancel();
      return;
    }
    for (final link in ref.read(projectProvider).midiLinks) {
      if (link.source == source) setTarget(link.target, link.name, norm);
    }
  }

  /// Sets [target] to knob position [norm] from outside its control (a MIDI
  /// controller): touches and records like a hand on the control.
  void setTarget(String target, String name, double norm) {
    moved(target, name, norm);
    if (target == tempoTarget) {
      ref.read(transportProvider.notifier).setTempo(tempoMap.value(norm));
      return;
    }
    if (pluginOfTarget(target) case (:final key, :final param)?) {
      // The plugin keeps its value itself.
      final range =
          ref.read(projectProvider).pluginUse(key)?.params[param] ??
          ref.read(pluginParamsProvider)[key]?.where((x) => x.id == param).firstOrNull?.range;
      if (range == null) return;
      _engine.setPluginParam(key, param, range.map.value(norm));
      ref.read(pluginEditsProvider.notifier).add();
      return;
    }
    ref.read(projectProvider.notifier).setAutomatedValue(target, norm);
  }
}

final automationProvider = Provider<AutomationController>((ref) {
  final c = AutomationController(ref);
  ref.onDispose(c.dispose);
  return c;
});
