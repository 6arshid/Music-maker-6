import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design/meter.dart';
import '../model/project.dart';
import '../model/project_notifier.dart';
import 'engine_api.dart';

/// Mirrors the project into the engine. Parameter-only changes (knobs,
/// mute, solo) take the fast path; structural changes send the whole
/// project, which the engine swaps in atomically.
class EngineSync {
  EngineSync(this.engine, {this.onMissing});

  final EngineApi engine;

  /// Receives the sample ids the engine could not find at each full sync.
  final void Function(List<String>)? onMissing;
  int fullSyncs = 0;

  /// Files the engine reported missing that were already loaded once (so
  /// a file that fails to load is not retried on every sync).
  final Set<String> _attempted = {};
  Project? _latest;

  void update(Project? prev, Project next) {
    _latest = next;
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

  /// Loads files the engine does not know yet (SoundFonts, user samples
  /// of an opened project) once, then resyncs; reports what stays missing.
  Future<void> _handleMissing(List<String> missing) async {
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
  );
  ref.listen<Project>(projectProvider, sync.update, fireImmediately: true);
  return sync;
});

/// Sample ids of channels whose audio could not be found.
final missingSamplesProvider = NotifierProvider<MissingSamples, List<String>>(MissingSamples.new);

class MissingSamples extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void set(List<String> ids) {
    if (!listEquals(ids, state)) state = List.unmodifiable(ids);
  }
}

/// Raw ~60 Hz engine telemetry.
final telemetryProvider = StreamProvider<TelemetryFrame>((ref) => ref.watch(engineApiProvider).telemetry());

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
