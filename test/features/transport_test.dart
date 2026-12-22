import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';

void main() {
  group('TapTempo', () {
    test('needs two taps, then averages intervals', () {
      final t = TapTempo();
      expect(t.tap(Duration.zero), isNull);
      expect(t.tap(const Duration(milliseconds: 500)), closeTo(120, 1e-9));
      expect(t.tap(const Duration(milliseconds: 1000)), closeTo(120, 1e-9));
      expect(t.tap(const Duration(milliseconds: 1400)), closeTo(60 / (1.4 / 3), 1e-9));
    });

    test('a long pause starts a new measurement', () {
      final t = TapTempo();
      t.tap(Duration.zero);
      t.tap(const Duration(milliseconds: 500));
      expect(t.tap(const Duration(seconds: 10)), isNull);
      expect(t.tap(const Duration(seconds: 10, milliseconds: 250)), closeTo(240, 1e-9));
    });

    test('clamps to the 20–400 BPM range', () {
      final t = TapTempo();
      t.tap(Duration.zero);
      expect(t.tap(const Duration(milliseconds: 50)), 400);
    });
  });

  group('TransportState formatting', () {
    test('bar:beat:tick at PPQ 960 in 4/4', () {
      const s = TransportState();
      expect(s.formatBarsBeats(0), '001:01:000');
      expect(s.formatBarsBeats(960), '001:02:000');
      expect(s.formatBarsBeats(960 * 4 + 480), '002:01:480');
    });

    test('bar:beat:tick in 6/8 uses eighth-note beats', () {
      const s = TransportState(beatsPerBar: 6, beatUnit: 8);
      expect(s.ticksPerBeat, 480);
      expect(s.formatBarsBeats(480 * 6), '002:01:000');
    });

    test('minutes:seconds follows the tempo', () {
      const s = TransportState(tempo: 120);
      expect(s.formatMinutesSeconds(960 * 2), '00:01.000');
      expect(s.formatMinutesSeconds(960 * 2 * 75), '01:15.000');
    });
  });

  test('tempo is clamped and rounded to 1/1000 BPM', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(transportProvider.notifier);
    n.setTempo(1000);
    expect(c.read(transportProvider).tempo, 400);
    n.setTempo(5);
    expect(c.read(transportProvider).tempo, 20);
    n.setTempo(128.12345);
    expect(c.read(transportProvider).tempo, 128.123);
  });

  test('time signature cycles through valid values', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final n = c.read(transportProvider.notifier);
    n.cycleBeatUnit();
    expect(c.read(transportProvider).beatUnit, 8);
    for (var i = 0; i < 12; i++) {
      n.cycleBeatsPerBar();
    }
    expect(c.read(transportProvider).beatsPerBar, 16);
    n.cycleBeatsPerBar();
    expect(c.read(transportProvider).beatsPerBar, 1);
  });

  group('engine forwarding', () {
    late FakeEngineApi engine;
    late ProviderContainer c;
    setUp(() {
      engine = FakeEngineApi();
      c = ProviderContainer(overrides: [engineApiProvider.overrideWithValue(engine)]);
    });
    tearDown(() => c.dispose());

    test('initial tempo and signature reach the engine', () {
      c.read(transportProvider);
      expect(engine.calls, containsAll(['tempo:130.0', 'signature:4/4']));
    });

    test('play / pause / stop and Space semantics', () {
      final n = c.read(transportProvider.notifier);
      n.togglePlay();
      expect(c.read(transportProvider).playing, isTrue);
      n.togglePlay();
      expect(engine.calls.where((x) => x == 'play' || x == 'pause'), ['play', 'pause']);
      n.togglePlayStop();
      n.togglePlayStop();
      expect(engine.calls.last, 'stop');
      expect(c.read(transportProvider).playing, isFalse);
    });

    test('toggles and tempo are forwarded once per change', () {
      final n = c.read(transportProvider.notifier);
      engine.calls.clear();
      n.toggleMetronome();
      n.toggleCountIn();
      n.toggleRecord();
      n.setSongMode(true);
      n.setSongMode(true);
      n.setTempo(140);
      n.setTempo(140);
      n.cycleBeatUnit();
      expect(engine.calls, [
        'metronome:true',
        'countIn:true',
        'recordArmed:true',
        'songMode:true',
        'tempo:140.0',
        'signature:4/8',
      ]);
      n.stop();
      expect(engine.calls.sublist(engine.calls.length - 2), ['stop', 'recordArmed:false']);
    });
  });
}
