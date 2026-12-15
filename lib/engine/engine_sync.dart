import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design/meter.dart';
import '../features/transport/transport_state.dart';
import '../model/project.dart';
import '../model/project_notifier.dart';
import 'engine_api.dart';
import 'quiet_telemetry.dart';

/// Mirrors the project into the engine. Parameter-only changes (knobs,
/// mute, solo) take the fast path; structural changes send the whole
/// project, which the engine swaps in atomically.
///
/// Audio clips whose stretch / pitch settings need a time-stretched copy
/// play a stand-in until the engine has rendered it: the sync reports the
/// copy (`fx:…`), this class asks the engine to render it, then resyncs.
class EngineSync {
  EngineSync(this.engine, {this.onMissing, this.onRendering});

  final EngineApi engine;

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

  Set<String> get rendering => Set.unmodifiable(_rendering);

  void dispose() {
    _renderTimer?.cancel();
    _tempoTimer?.cancel();
  }

  void update(Project? prev, Project next) {
    _latest = next;
    if (prev == null || !identical(prev.mixer, next.mixer)) _mixer(prev?.mixer, next.mixer);
    if (prev == null || !_sameStructure(prev, next)) {
      _full(next);
      return;
    }
    for (var i = 0; i < next.channels.length; i++) {
      final a = prev.channels[i];
      final b = next.channels[i];
      if (a.params != b.params && !engine.setChannelParams(b.id, b.params.toDto())) {
        _full(next);
        return;
      }
      if (a.instrument != b.instrument && !_instrumentFast(a.instrument, b)) {
        _full(next);
        return;
      }
    }
    if (prev.currentPattern != next.currentPattern) engine.setCurrentPattern(next.currentPattern);
    if (prev.swing != next.swing) engine.setSwing(next.swing);
  }

  /// Mirrors the mixer: knob moves take the fast paths; new routes or
  /// effects (or a fast path the engine refuses) send the whole mixer,
  /// which the engine diffs itself.
  void _mixer(Mixer? prev, Mixer next) {
    if (prev == null || !_sameMixerStructure(prev, next) || !_mixerFast(prev, next)) {
      mixerSyncs++;
      engine.syncMixer(next.toSync());
    }
    // Inputs, record arm and monitoring.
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
      case InstrumentKind.sampler:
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

  void _full(Project p) {
    fullSyncs++;
    unawaited(engine.syncProject(p.toSync()).then(_handleMissing, onError: (Object _) {}));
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
      if (p != null) _full(p);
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
                  onRendering?.call(rendering);
                  _queueResync();
                },
                onError: (Object _) {
                  // The clip keeps playing its stand-in.
                  _rendering.remove(id);
                  _failedVariants.add(id);
                  onRendering?.call(rendering);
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

/// Engine play position in ticks (0 when idle or before the first frame).
final playheadProvider = Provider<double>((ref) => ref.watch(telemetryProvider).value?.positionTicks ?? 0);

/// Whether the engine is actually playing (count-in included).
final enginePlayingProvider = Provider<bool>((ref) => ref.watch(telemetryProvider).value?.playing ?? false);

/// DSP load 0..1+ (null while the device is not running).
final engineLoadProvider = Provider<double?>((ref) {
  final t = ref.watch(telemetryProvider).value;
  if (t == null) return null;
  return t.cpuLoad;
});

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

/// Meter readings of every mixer insert, fed by telemetry. Meters listen
/// to it and repaint without rebuilding their strips.
class MixerMeters extends ChangeNotifier {
  final _bank = MeterBank(mixerInsertCount);
  Float32List _frame = Float32List(0);
  Duration? _last;
  final _clock = Stopwatch()..start();

  void feed(Float32List meters) {
    final now = _clock.elapsed;
    final dt = _last == null ? 1 / 60 : (now - _last!).inMicroseconds / 1e6;
    _last = now;
    _bank.feed(meters, dt.clamp(0.0, 0.25));
    _frame = meters;
    notifyListeners();
  }

  MeterReading reading(int bus, int ch) => _bank.reading(bus, ch, _frame);
}

final mixerMetersProvider = Provider<MixerMeters>((ref) {
  final m = MixerMeters();
  ref.listen(telemetryProvider, (_, next) {
    final f = next.value;
    if (f != null) m.feed(f.meters);
  });
  ref.onDispose(m.dispose);
  return m;
});

/// Master bus meter readings (left, right), updated with telemetry.
final masterMeterProvider = NotifierProvider<MasterMeterNotifier, List<MeterReading>>(MasterMeterNotifier.new);

class MasterMeterNotifier extends Notifier<List<MeterReading>> {
  final _bank = MeterBank(1);
  Duration? _last;
  final _clock = Stopwatch()..start();

  @override
  List<MeterReading> build() {
    ref.listen(telemetryProvider, (_, next) {
      final f = next.value;
      if (f == null) return;
      final now = _clock.elapsed;
      final dt = _last == null ? 1 / 60 : (now - _last!).inMicroseconds / 1e6;
      _last = now;
      _bank.feed(f.meters, dt.clamp(0.0, 0.25));
      state = [_bank.reading(0, 0, f.meters), _bank.reading(0, 1, f.meters)];
    });
    return const [MeterReading.silent, MeterReading.silent];
  }
}
