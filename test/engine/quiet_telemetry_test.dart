import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/engine/quiet_telemetry.dart';

TelemetryFrame frame({
  double ticks = 0,
  bool playing = false,
  bool countIn = false,
  bool recording = false,
  int voices = 0,
  double level = 0,
  double input = 0,
  int takesReady = 0,
  double preview = -1,
  String? deviceError,
  double cpu = 0.01,
}) => TelemetryFrame(
  positionTicks: ticks,
  playing: playing,
  countIn: countIn,
  cpuLoad: cpu,
  voices: voices,
  meters: Float32List.fromList([0, 0, 0, 0, level, 0, 0, 0]),
  deviceError: deviceError,
  recording: recording,
  inputLatency: -1,
  outputLatency: -1,
  inputPeaks: Float32List.fromList([input]),
  takesReady: takesReady,
  previewPosition: preview,
);

void main() {
  late QuietTelemetry quiet;
  int passed(int count, TelemetryFrame Function(int i) make) =>
      [for (var i = 0; i < count; i++) quiet.passes(make(i))].where((x) => x).length;

  setUp(() => quiet = QuietTelemetry());

  test('while the song plays every frame counts', () {
    expect(passed(2000, (i) => frame(ticks: i * 10, playing: true)), 2000);
  });

  test('at rest the meters fall first, then two frames a second are enough', () {
    expect(passed(100, (_) => frame(playing: true)), 100);
    // As long as a full peak mark takes: 1.5 s held, 66 dB at 20 dB/s.
    expect(QuietTelemetry.settle / 60, greaterThan(1.5 + 66 / 20));
    expect(passed(QuietTelemetry.settle, (_) => frame()), QuietTelemetry.settle);
    expect(passed(600, (i) => frame(cpu: i / 1000)), 20);
  });

  test('whatever happens is seen at once, and for a while after', () {
    for (final (what, f) in [
      ('playing', frame(playing: true)),
      ('counting in', frame(countIn: true)),
      ('recording', frame(recording: true)),
      ('a note still sounds', frame(voices: 1)),
      ('a level', frame(level: 0.002)),
      ('an input level', frame(input: 0.002)),
      ('a preview', frame(preview: 0.1)),
      ('the playhead was moved', frame(ticks: 960)),
      ('a take is ready', frame(takesReady: 1)),
      ('the device failed', frame(deviceError: 'gone')),
    ]) {
      quiet = QuietTelemetry();
      passed(QuietTelemetry.settle + QuietTelemetry.every + 1, (_) => frame());
      expect(quiet.passes(frame()), isFalse, reason: 'at rest');
      expect(quiet.passes(f), isTrue, reason: what);
      expect(passed(100, (_) => frame()), 100, reason: 'after: $what');
    }
  });

  test('noise below the meters is silence', () {
    passed(QuietTelemetry.settle + 1, (_) => frame(level: 0.0009, input: 0.0009));
    expect(quiet.passes(frame(level: 0.0008, input: 0.0007)), isFalse);
  });

  test('the interface gets the quiet stream', () async {
    final engine = FakeEngineApi();
    final c = ProviderContainer(overrides: [engineApiProvider.overrideWithValue(engine)]);
    addTearDown(c.dispose);
    var updates = 0;
    c.listen(telemetryProvider, (_, next) {
      if (next.hasValue) updates++;
    });
    await Future<void>.delayed(Duration.zero);
    for (var i = 0; i < 960; i++) {
      engine.telemetryController.add(frame());
    }
    await Future<void>.delayed(Duration.zero);
    expect(updates, lessThan(400));
    engine.telemetryController.add(frame(ticks: 480, playing: true));
    await Future<void>.delayed(Duration.zero);
    expect(c.read(playheadProvider), 480);
    expect(c.read(enginePlayingProvider), isTrue);
  });
}
