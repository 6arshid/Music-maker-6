import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/monotonic.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/transport/play_clock.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

/// 120 BPM.
const double rate = 1920;
const frame = Duration(microseconds: 16667);

void main() {
  late PlayClock clock;
  late List<double> seen;

  /// Frames a second of the screen.
  late double screen;

  setUp(() {
    screen = 60;
    clock = PlayClock(
      now: () => TestWidgetsFlutterBinding.instance.clock.now().difference(DateTime.utc(2000)),
      refreshRate: () => screen,
    );
    seen = [];
  });

  void listen() => clock.addListener(() => seen.add(clock.value));

  /// Plays for [frames] frames. The engine reports every [every] frames
  /// what it played [late] ticks ago.
  Future<void> play(
    WidgetTester tester,
    int frames, {
    double from = 0,
    int every = 1,
    double late = 0,
    double Function(double)? position,
    ({double start, double end})? loop,
  }) async {
    for (var i = 0; i < frames; i++) {
      final t = from + i * frame.inMicroseconds / 1e6 * rate;
      if (i % every == 0) {
        clock.report((position ?? (x) => x)(t - late), moving: true, ticksPerSecond: rate, loop: loop);
      }
      await tester.pump(frame);
    }
  }

  testWidgets('runs on between the reports', (tester) async {
    listen();
    // One report for every three frames, as with a large audio buffer.
    await play(tester, 60, every: 3);
    expect(seen.length, greaterThan(55), reason: 'it moves in every frame');
    final steps = [for (var i = 1; i < seen.length; i++) seen[i] - seen[i - 1]];
    for (final s in steps.skip(20)) {
      expect(s, closeTo(32, 3), reason: 'in even steps: $steps');
    }
    expect(clock.value, closeTo(59 * 32, 40));
    clock.dispose();
  });

  testWidgets('uneven reports do not make it jitter', (tester) async {
    listen();
    var n = 0;
    // Up to 20 ms late, every time different.
    await play(tester, 120, position: (t) => t - const [0.0, 38.0, 11.0, 26.0, 4.0, 33.0, 19.0][n++ % 7]);
    final steps = [for (var i = 1; i < seen.length; i++) seen[i] - seen[i - 1]];
    for (final s in steps.skip(30)) {
      expect(s, closeTo(32, 5), reason: '$steps');
    }
    clock.dispose();
  });

  testWidgets('a fast screen does not draw more often: there it moves with the reports', (tester) async {
    screen = 240;
    listen();
    var n = 0;
    // Reports 60 times a second, up to 20 ms late, every time different.
    for (var i = 0; i < 120; i++) {
      final late = const [0.0, 38.0, 11.0, 26.0, 4.0, 33.0, 19.0][n++ % 7];
      clock.report(i * 32.0 - late, moving: true, ticksPerSecond: rate);
      expect(tester.hasRunningAnimations, isFalse, reason: 'no frames are asked for');
      for (var k = 0; k < 4; k++) {
        await tester.pump(frame ~/ 4);
      }
    }
    expect(seen.length, inInclusiveRange(115, 120));
    final steps = [for (var i = 1; i < seen.length; i++) seen[i] - seen[i - 1]];
    for (final s in steps.skip(30)) {
      expect(s, closeTo(32, 5), reason: '$steps');
    }
    // The window goes to a slower screen while the song plays, and back.
    screen = 60;
    clock.report(120 * 32, moving: true, ticksPerSecond: rate);
    await tester.pump(frame);
    expect(tester.hasRunningAnimations, isTrue);
    screen = 144;
    clock.report(121 * 32, moving: true, ticksPerSecond: rate);
    await tester.pump(frame);
    expect(tester.hasRunningAnimations, isFalse);
    expect(clock.value, closeTo(121 * 32, 100));
    clock.dispose();
  });

  testWidgets('follows a jump at once and stands still when playback stops', (tester) async {
    listen();
    await play(tester, 20);
    await play(tester, 1, from: 96000);
    expect(clock.value, 96000);
    await play(tester, 10, from: 96032);
    expect(clock.value, closeTo(96000 + 10 * 32, 40));
    clock.report(5000, moving: false);
    expect(clock.value, 5000, reason: 'the report of a standing engine counts as it is');
    await tester.pump(const Duration(seconds: 1));
    expect(clock.value, 5000);
    expect(clock.moving, isFalse);
    expect(tester.hasRunningAnimations, isFalse, reason: 'no frames are asked for at rest');
    clock.dispose();
  });

  testWidgets('turns around at the end of the loop by itself', (tester) async {
    listen();
    const loop = (start: 1000.0, end: 2000.0);
    // The engine is one frame behind what is drawn.
    await play(tester, 90, from: 1040, late: 20, loop: loop, position: (t) => 1000 + (t - 1000) % 1000);
    expect(seen.where((x) => x >= 2000 || x < 980), isEmpty, reason: 'never outside: $seen');
    final turns = [
      for (var i = 1; i < seen.length; i++)
        if (seen[i] < seen[i - 1]) i,
    ];
    expect(turns, hasLength(2), reason: 'once per pass, never back and forth: $seen');
    clock.dispose();
  });

  testWidgets('behind the loop range the song goes on', (tester) async {
    listen();
    const loop = (start: 1000.0, end: 2000.0);
    await play(tester, 5, from: 1200, loop: loop);
    await play(tester, 30, from: 5000, loop: loop);
    expect(clock.value, closeTo(5000 + 30 * 32, 40));
    clock.dispose();
  });

  testWidgets('waits for an engine that is stuck', (tester) async {
    listen();
    await play(tester, 30);
    final at = clock.value;
    for (var i = 0; i < 60; i++) {
      clock.report(29 * 32, moving: true, ticksPerSecond: rate);
      await tester.pump(frame);
    }
    expect(clock.value, lessThan(at + rate * 0.3), reason: 'at most a quarter of a second ahead');
    clock.dispose();
  });

  testWidgets('without a listener it takes the reports as they come and asks for no frames', (tester) async {
    clock.report(100, moving: true, ticksPerSecond: rate);
    await tester.pump(frame);
    expect(tester.hasRunningAnimations, isFalse);
    clock.report(140, moving: true, ticksPerSecond: rate);
    expect(clock.value, 140);
    void heard() {}
    clock.addListener(heard);
    await tester.pump();
    await tester.pump(frame);
    expect(clock.value, closeTo(172, 1));
    clock.removeListener(heard);
    await tester.pump(frame);
    expect(tester.hasRunningAnimations, isFalse);
    clock.dispose();
  });

  testWidgets('the clock of the app follows the engine and the tempo of the song', (tester) async {
    final engine = FakeEngineApi();
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await testPrefs()),
        engineApiProvider.overrideWithValue(engine),
        monotonicProvider.overrideWithValue(testClock()),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(playClockProvider, (_, _) {});
    final app = sub.read();
    void heard() {}
    app.addListener(heard);
    final ts = c.read(transportProvider.notifier)
      ..setTempo(120)
      ..setSongMode(true);
    engine.telemetryController.add(FakeEngineApi.frame(0));
    await tester.pump();
    await tester.pump();
    expect(app.moving, isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.value, closeTo(192, 2));

    // A tempo lane counts, not the tempo of the project.
    final norm = tempoMap.norm(240);
    c.read(projectProvider.notifier).addAutomationClip(tempoTarget, 'Tempo', norm, 0, 64 * ppq);
    engine.telemetryController.add(FakeEngineApi.frame(192));
    await tester.pump();
    final from = app.value;
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.value - from, closeTo(384, 12));

    // A count-in plays, but the position waits.
    engine.telemetryController.add(FakeEngineApi.frame(0, countIn: true));
    await tester.pump();
    expect((app.moving, app.value), (false, 0));
    ts.stop();
    app.removeListener(heard);
    sub.close();
  });

  test('the range it goes around in', () {
    final p = Project.initial();
    const pattern = TransportState();
    expect(playLoop(p, pattern), (start: 0.0, end: p.pattern.lengthTicks.toDouble()));
    const song = TransportState(songMode: true);
    expect(playLoop(p, song), isNull, reason: 'an empty song');
    final a = p.arrangement;
    final full = p.copyWith(
      arrangement: a.copyWith(
        clips: [
          Clip(id: 900, trackId: a.tracks.first.id, kind: ClipKind.pattern, start: 0, length: 5000, patternId: 1),
        ],
      ),
    );
    expect(playLoop(full, song), (start: 0.0, end: 7680.0), reason: 'whole bars');
    expect(playLoop(full, song.copyWith(loop: false)), isNull);
    final ranged = full.copyWith(arrangement: full.arrangement.copyWith(loopStart: 960, loopEnd: 1920));
    expect(playLoop(ranged, song), (start: 960.0, end: 1920.0));
  });
}
