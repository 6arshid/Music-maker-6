import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/monotonic.dart';
import '../design/meter.dart';
import '../features/transport/transport_state.dart';
import '../model/project.dart';
import '../model/project_notifier.dart';
import '../src/rust/api/fx_models.dart' show KilnModelInfo;
import 'engine_api.dart';
import 'quiet_telemetry.dart';

/// Mirrors the project into the engine. Parameter-only changes (knobs,
/// mute, solo) take the fast path; structural changes send the whole
/// project, which the engine swaps in atomically. One project is on its way
/// at a time: changes made meanwhile go together in the next.
///
/// Audio clips whose stretch / pitch settings need a time-stretched copy
/// play a stand-in until the engine has rendered it: the sync reports the
/// copy (`fx:…`), this class asks the engine to render it, then resyncs.
class EngineSync {
  EngineSync(this.engine, {this.onMissing, this.onRendering, this.generation});

  final EngineApi engine;

  /// Changes when another project is opened (see [ProjectNotifier.generation]).
  final int Function()? generation;
  int? _generation;

  /// The mixer the engine has, while another project waits to be opened.
  Mixer? _opening;

  /// Cloned channels whose plugin has been copied.
  final Set<String> _copied = {};

  /// Whole-mixer syncs sent (routing or effect slots changed).
  int mixerSyncs = 0;

  /// Receives the sample ids the engine could not find at each full sync.
  final void Function(List<String>)? onMissing;

  /// Receives the stretched copies being rendered whenever that changes.
  final void Function(Set<String>)? onRendering;
  int fullSyncs = 0;

  /// Settle time before rendering stretched copies (a dragged setting
  /// renders once, for its final value).
  static const renderDelay = Duration(milliseconds: 250);

  /// Settle time before a tempo change re-renders tempo-locked clips.
  static const tempoDelay = Duration(milliseconds: 350);

  /// Files the engine reported missing that were already loaded once (so
  /// a file that fails to load is not retried on every sync).
  final Set<String> _attempted = {};
  final Set<String> _rendering = {};
  final Set<String> _failedVariants = {};
  List<String> _wantedVariants = const [];
  Timer? _renderTimer;
  Timer? _tempoTimer;
  bool _resyncQueued = false;
  Project? _latest;

  /// A project is on its way to the engine.
  bool _sending = false;

  /// The project has changed since that one was sent.
  bool _changed = false;

  /// Files are being loaded for the project.
  int _loading = 0;
  bool _disposed = false;

  /// The model file the engine was given for each amp modeler.
  final Map<int, String> _kilnSent = {};

  /// How loading each amp modeler's model went.
  final kilns = ValueNotifier<Map<int, KilnLoad>>(const {});

  Set<String> get rendering => Set.unmodifiable(_rendering);

  /// Whether the engine has the latest project and the audio it needs (as
  /// far as it can be had).
  bool get settled =>
      !_sending &&
      !_resyncQueued &&
      _loading == 0 &&
      _rendering.isEmpty &&
      !(_renderTimer?.isActive ?? false) &&
      !(_tempoTimer?.isActive ?? false);

  void dispose() {
    _disposed = true;
    kilns.dispose();
    _renderTimer?.cancel();
    _tempoTimer?.cancel();
  }

  void update(Project? prev, Project next) {
    _latest = next;
    final g = generation?.call();
    final another = prev != null && g != _generation;
    _generation = g;
    if (_opening != null) return;
    if (another) {
      _copied.clear();
      if (prev.plugins.isNotEmpty || next.plugins.isNotEmpty) {
        _opening = prev.mixer;
        // A project still on its way would start plugins of the old one.
        if (!_sending) _open();
        return;
      }
      engine.forgetPluginStates();
      _kilnSent.clear();
    }
    _copyPlugins(next);
    if (prev == null || !identical(prev.mixer, next.mixer) || another) {
      if (prev == null || !identical(prev.mixer, next.mixer)) _mixer(prev?.mixer, next.mixer);
      _kilns(next.mixer);
    }
    if (prev == null || !_sameStructure(prev, next)) {
      _full(next);
      return;
    }
    var moved = false;
    for (var i = 0; i < next.channels.length; i++) {
      final a = prev.channels[i];
      final b = next.channels[i];
      if (a.params != b.params) {
        moved = true;
        if (!engine.setChannelParams(b.id, b.params.toDto())) return _full(next);
      }
      if (a.instrument != b.instrument) {
        moved = true;
        if (!_instrumentFast(a.instrument, b)) return _full(next);
      }
    }
    if (prev.currentPattern != next.currentPattern) {
      moved = true;
      engine.setCurrentPattern(next.currentPattern);
    }
    if (prev.swing != next.swing) {
      moved = true;
      engine.setSwing(next.swing);
    }
    // A project on its way does not have these yet and would undo them.
    if (moved && _sending) _changed = true;
  }

  /// Opens the latest project: its plugins start anew, with the settings
  /// from its file, even where the last one had the same ids.
  void _open() {
    final p = _latest!;
    final before = _opening;
    _opening = null;
    engine.forgetPluginStates();
    _kilnSent.clear();
    _kilns(p.mixer);
    for (final e in p.plugins.entries) {
      if (e.value.state case final state?) engine.offerPluginState(e.key, e.value.ref.toDto(), state);
    }
    mixerSyncs++;
    engine.syncMixer(p.mixer.toSync());
    _inputs(before, p.mixer);
    _full(p);
  }

  /// The plugin of a cloned channel starts as a copy of the first one's.
  /// Once: a clone that is undone and redone has settings of its own.
  void _copyPlugins(Project p) {
    for (final c in p.channels) {
      final from = c.instrument.plugin?.copyOf;
      if (from != null && _copied.add(channelPluginKey(c.id))) engine.copyPluginState(from, channelPluginKey(c.id));
    }
  }

  /// Mirrors the mixer: knob moves take the fast paths; new routes or
  /// effects (or a fast path the engine refuses) send the whole mixer,
  /// which the engine diffs itself.
  void _mixer(Mixer? prev, Mixer next) {
    if (prev == null || !_sameMixerStructure(prev, next) || !_mixerFast(prev, next)) {
      mixerSyncs++;
      engine.syncMixer(next.toSync());
    }
    _inputs(prev, next);
  }

  /// Gives the engine the model file of every amp modeler whose file
  /// changed; one without a file plays its built-in amp.
  void _kilns(Mixer m) {
    final seen = <int>{};
    for (final x in m.inserts) {
      for (final fx in x.slots) {
        if (fx == null || fx.kind != FxKind.kiln) continue;
        seen.add(fx.id);
        final want = fx.file;
        if (want == _kilnSent[fx.id]) continue;
        if (want == null) {
          _kilnSent.remove(fx.id);
          unawaited(engine.kilnClear(fx.id));
          _setKiln(fx.id, null);
        } else {
          _kilnSent[fx.id] = want;
          unawaited(_loadKiln(fx.id, want));
        }
      }
    }
    // A removed one keeps its model in the engine (an undo brings it back),
    // but there is nothing to show for it.
    if (kilns.value.keys.any((id) => !seen.contains(id))) {
      kilns.value = Map.unmodifiable({
        for (final e in kilns.value.entries)
          if (seen.contains(e.key)) e.key: e.value,
      });
    }
  }

  Future<void> _loadKiln(int id, String path) async {
    _setKiln(id, KilnLoad(path));
    _loading++;
    try {
      final info = await engine.kilnLoad(id, path);
      if (!_disposed && _kilnSent[id] == path) _setKiln(id, KilnLoad(path, info: info));
    } on EngineException catch (e) {
      if (!_disposed && _kilnSent[id] == path) _setKiln(id, KilnLoad(path, problem: e.message));
    } finally {
      _loading--;
    }
  }

  void _setKiln(int id, KilnLoad? state) {
    if (_disposed) return;
    final next = {...kilns.value};
    state == null ? next.remove(id) : next[id] = state;
    kilns.value = Map.unmodifiable(next);
  }

  /// Inputs, record arm and monitoring.
  void _inputs(Mixer? prev, Mixer next) {
    for (var i = masterInsert + 1; i < next.inserts.length; i++) {
      final b = next[i];
      if (prev != null ? prev[i].sameInput(b) : b.sameInput(const MixerInsert())) continue;
      engine.setInsertInput(i, b.inputLeft, b.inputRight, monitor: b.monitor, arm: b.arm);
    }
  }

  static bool _sameMixerStructure(Mixer a, Mixer b) {
    if (a.inserts.length != b.inserts.length) return false;
    for (var i = 0; i < a.inserts.length; i++) {
      if (!identical(a[i], b[i]) && !a[i].sameStructure(b[i])) return false;
    }
    return true;
  }

  bool _mixerFast(Mixer prev, Mixer next) {
    for (var i = 0; i < next.inserts.length; i++) {
      final a = prev[i], b = next[i];
      if (identical(a, b)) continue;
      if (!a.sameParams(b)) engine.setInsertParams(i, b.toParamsDto());
      for (var k = 0; k < b.routes.length; k++) {
        if (a.routes[k].level != b.routes[k].level && !engine.setRouteLevel(i, b.routes[k].to, b.routes[k].level)) {
          return false;
        }
      }
      for (var k = 0; k < fxSlotCount; k++) {
        final fx = b.slot(k);
        if (fx != null && fx != a.slot(k) && !engine.setFxSlot(i, fx.toDto(k))) return false;
      }
    }
    return true;
  }

  /// Sends an instrument knob change; false when it needs a full sync.
  bool _instrumentFast(Instrument a, Channel ch) {
    final b = ch.instrument;
    switch (b.kind) {
      case InstrumentKind.trio:
        return engine.setTrioParams(ch.id, b.trioDto());
      case InstrumentKind.orbit:
        return engine.setOrbitParams(ch.id, b.orbitDto());
      case InstrumentKind.kit:
        for (var k = 0; k < b.pads.length; k++) {
          if (!b.pads[k].sameKnobs(a.pads[k]) && !engine.setKitPad(ch.id, k, b.pads[k].toDto())) return false;
        }
        return true;
      case InstrumentKind.soundFont:
        return (a.bank == b.bank && a.preset == b.preset) || engine.setSf2Program(ch.id, b.bank, b.preset);
      case InstrumentKind.sampler || InstrumentKind.plugin:
        return true;
    }
  }

  /// True when only parameters, the current pattern or swing differ.
  static bool _sameStructure(Project a, Project b) {
    if (!identical(a.patterns, b.patterns) && !listEquals(a.patterns, b.patterns)) return false;
    if (!identical(a.arrangement, b.arrangement) && a.arrangement != b.arrangement) return false;
    if (a.channels.length != b.channels.length) return false;
    for (var i = 0; i < a.channels.length; i++) {
      final x = a.channels[i];
      final y = b.channels[i];
      if (x.id != y.id || x.sampleId != y.sampleId || !x.instrument.sameStructure(y.instrument)) return false;
    }
    return true;
  }

  /// Sends the whole project, or marks it to be sent when the one on its
  /// way has arrived: the engine takes projects in on other threads, where
  /// a second one could overtake the first. A drag so sends as many as the
  /// engine can take, and the last always arrives last.
  void _full(Project p) {
    if (_sending) {
      _changed = true;
      return;
    }
    unawaited(_send(p));
  }

  Future<void> _send(Project p) async {
    _sending = true;
    _changed = false;
    fullSyncs++;
    List<String>? missing;
    try {
      missing = await engine.syncProject(p.toSync());
    } catch (_) {
      // The next change sends the project again.
    }
    _sending = false;
    if (_disposed) return;
    if (_opening != null) return _open();
    if (_changed) return _full(_latest!);
    if (missing != null) await _handleMissing(missing);
  }

  /// The tempo changed: clips locked to it in stretch mode need new
  /// stretched copies (the engine keeps their timing right meanwhile).
  void tempoChanged() {
    _tempoTimer?.cancel();
    _tempoTimer = Timer(tempoDelay, () {
      final p = _latest;
      if (p != null && p.arrangement.clips.any((c) => c.isAudio && c.mode == StretchMode.stretch && c.tempoLocked)) {
        _full(p);
      }
    });
  }

  void _queueResync() {
    if (_resyncQueued) return;
    _resyncQueued = true;
    scheduleMicrotask(() {
      _resyncQueued = false;
      final p = _latest;
      if (p != null && !_disposed) _full(p);
    });
  }

  /// Renders the stretched copies the latest sync asked for, once the
  /// settings have settled.
  void _requestVariants(List<String> ids) {
    _wantedVariants = ids;
    _renderTimer?.cancel();
    if (ids.isEmpty) return;
    _renderTimer = Timer(renderDelay, () {
      for (final id in _wantedVariants) {
        if (_rendering.contains(id) || _failedVariants.contains(id)) continue;
        _rendering.add(id);
        onRendering?.call(rendering);
        unawaited(
          engine
              .prepareAudioVariant(id)
              .then(
                (_) {
                  _rendering.remove(id);
                  if (_disposed) return;
                  onRendering?.call(rendering);
                  _queueResync();
                },
                onError: (Object _) {
                  // The clip keeps playing its stand-in.
                  _rendering.remove(id);
                  _failedVariants.add(id);
                  if (!_disposed) onRendering?.call(rendering);
                },
              ),
        );
      }
    });
  }

  /// Loads files the engine does not know yet (SoundFonts, user samples
  /// of an opened project) once, then resyncs; reports what stays missing.
  Future<void> _handleMissing(List<String> reported) async {
    _requestVariants([
      for (final id in reported)
        if (id.startsWith('fx:')) id,
    ]);
    final missing = [
      for (final id in reported)
        if (!id.startsWith('fx:')) id,
    ];
    final todo = [
      for (final id in missing)
        if (!_attempted.contains(id) && (id.startsWith('sf2:') || id.startsWith('file:'))) id,
    ];
    if (todo.isEmpty) {
      onMissing?.call(missing);
      return;
    }
    _attempted.addAll(todo);
    var loadedAny = false;
    _loading++;
    for (final id in todo) {
      try {
        if (id.startsWith('sf2:')) {
          await engine.loadSoundFont(id.substring(4));
        } else {
          await engine.loadSample(id.substring(5));
        }
        loadedAny = true;
      } catch (_) {
        // Reported as missing below.
      }
    }
    _loading--;
    if (_disposed) return;
    final latest = _latest;
    if (loadedAny && latest != null) {
      _full(latest);
    } else {
      onMissing?.call(missing);
    }
  }
}

final engineSyncProvider = Provider<EngineSync>((ref) {
  final sync = EngineSync(
    ref.watch(engineApiProvider),
    onMissing: (m) => ref.read(missingSamplesProvider.notifier).set(m),
    onRendering: (ids) => ref.read(renderingAudioProvider.notifier).set(ids),
    generation: () => ref.read(projectProvider.notifier).generation,
  );
  ref.onDispose(sync.dispose);
  ref.listen<Project>(projectProvider, sync.update, fireImmediately: true);
  ref.listen<double>(transportProvider.select((t) => t.tempo), (_, _) => sync.tempoChanged());
  return sync;
});

/// Stretched copies of audio (`fx:<factor>:<sample id>`) being rendered.
final renderingAudioProvider = NotifierProvider<RenderingAudio, Set<String>>(RenderingAudio.new);

class RenderingAudio extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  void set(Set<String> ids) {
    if (!setEquals(ids, state)) state = Set.unmodifiable(ids);
  }
}

/// Whether a stretched copy of [sampleId] is among the [rendering] ids.
bool rendersAudio(Set<String> rendering, String? sampleId) =>
    sampleId != null && rendering.any((id) => id.endsWith(':$sampleId'));

/// Sample ids of channels whose audio could not be found.
final missingSamplesProvider = NotifierProvider<MissingSamples, List<String>>(MissingSamples.new);

class MissingSamples extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void set(List<String> ids) {
    if (!listEquals(ids, state)) state = List.unmodifiable(ids);
  }
}

/// Engine telemetry at ~60 Hz; a couple of frames a second while nothing
/// happens (see [QuietTelemetry]).
final telemetryProvider = StreamProvider<TelemetryFrame>(
  (ref) => ref.watch(engineApiProvider).telemetry().where(QuietTelemetry().passes),
);

/// Engine play position in ticks (0 when idle or before the first frame), as
/// reported. What is drawn follows the `PlayClock`.
final playheadProvider = Provider<double>((ref) => ref.watch(telemetryProvider).value?.positionTicks ?? 0);

/// Whether the engine is actually playing (count-in included).
final enginePlayingProvider = Provider<bool>((ref) => ref.watch(telemetryProvider).value?.playing ?? false);

/// DSP load 0..1+ (null before the first report): the highest of the last
/// half second, so that the figure can be read.
final engineLoadProvider = NotifierProvider<EngineLoad, double?>(EngineLoad.new);

class EngineLoad extends Notifier<double?> {
  static const window = Duration(milliseconds: 500);

  double _highest = 0;
  Duration? _since;

  @override
  double? build() {
    final now = ref.watch(monotonicProvider);
    ref.listen(telemetryProvider, (_, next) {
      final f = next.value;
      if (f == null) return;
      _highest = math.max(_highest, f.cpuLoad);
      final at = now();
      if (_since case final since? when state != null && at - since < window) return;
      _since = at;
      state = _highest;
      _highest = 0;
    });
    return ref.read(telemetryProvider).value?.cpuLoad;
  }
}

/// Converts raw peak/RMS telemetry into meter readings with peak hold
/// (1.5 s hold, then 20 dB/s fall) and a smooth peak release.
class MeterBank {
  MeterBank(this.buses);

  final int buses;
  late final List<double> _peak = List.filled(buses * 2, MeterScale.floorDb);
  late final List<double> _hold = List.filled(buses * 2, MeterScale.floorDb);
  late final List<double> _holdAge = List.filled(buses * 2, 0);

  static const holdSeconds = 1.5;
  static const fallDbPerSecond = 20.0;
  static const releaseDbPerSecond = 26.0;

  /// Feeds one frame; [dt] is seconds since the previous frame.
  void feed(Float32List meters, double dt) {
    for (var b = 0; b < buses; b++) {
      for (var ch = 0; ch < 2; ch++) {
        final i = b * 2 + ch;
        final raw = b * 4 + ch < meters.length ? meters[b * 4 + ch] : 0.0;
        final db = MeterScale.dbFromLinear(raw.toDouble());
        _peak[i] = db >= _peak[i] ? db : math.max(db, _peak[i] - releaseDbPerSecond * dt);
        if (db >= _hold[i]) {
          _hold[i] = db;
          _holdAge[i] = 0;
        } else {
          _holdAge[i] += dt;
          if (_holdAge[i] > holdSeconds) _hold[i] = math.max(MeterScale.floorDb, _hold[i] - fallDbPerSecond * dt);
        }
      }
    }
  }

  MeterReading reading(int bus, int ch, Float32List meters) {
    final i = bus * 2 + ch;
    final rmsIndex = bus * 4 + 2 + ch;
    final rms = rmsIndex < meters.length ? MeterScale.dbFromLinear(meters[rmsIndex].toDouble()) : MeterScale.floorDb;
    return MeterReading(peakDb: _peak[i], rmsDb: rms, holdDb: _hold[i]);
  }
}

/// Meter readings of every mixer insert (the first is the master), fed by
/// telemetry. A meter listens to its [bus] and repaints without rebuilding
/// its strip, and only when its reading has changed.
class MixerMeters {
  MixerMeters(this.now);

  final Duration Function() now;
  final _bank = MeterBank(mixerInsertCount);
  late final _buses = List.generate(mixerInsertCount, (_) => _MeterBus(), growable: false);
  Duration? _last;

  void feed(Float32List meters) {
    final at = now();
    final dt = _last == null ? 1 / 60 : (at - _last!).inMicroseconds / 1e6;
    _last = at;
    _bank.feed(meters, dt.clamp(0.0, 0.25));
    for (var i = 0; i < _buses.length; i++) {
      _buses[i].show(_bank.reading(i, 0, meters), _bank.reading(i, 1, meters));
    }
  }

  /// Tells when the readings of insert [bus] change.
  Listenable bus(int bus) => _buses[bus];

  /// The readings of insert [bus]: left and right.
  List<MeterReading> readings(int bus) => _buses[bus].readings;

  void dispose() {
    for (final b in _buses) {
      b.dispose();
    }
  }
}

class _MeterBus extends ChangeNotifier {
  List<MeterReading> readings = const [MeterReading.silent, MeterReading.silent];

  void show(MeterReading left, MeterReading right) {
    if (readings[0] == left && readings[1] == right) return;
    readings = [left, right];
    notifyListeners();
  }
}

final mixerMetersProvider = Provider<MixerMeters>((ref) {
  final m = MixerMeters(ref.watch(monotonicProvider));
  ref.listen(telemetryProvider, (_, next) {
    final f = next.value;
    if (f != null) m.feed(f.meters);
  });
  ref.onDispose(m.dispose);
  return m;
});

/// An amp modeler's model: loading, loaded ([info]) or refused ([problem]).
@immutable
class KilnLoad {
  const KilnLoad(this.path, {this.info, this.problem});
  final String path;
  final KilnModelInfo? info;
  final String? problem;

  bool get loading => info == null && problem == null;
}
