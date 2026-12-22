import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/design/meter.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/engine_sync.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  setUp(() async {
    final prefs = await testPrefs();
    engine = FakeEngineApi();
    c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs), engineApiProvider.overrideWithValue(engine)],
    );
    c.read(engineSyncProvider);
  });
  tearDown(() => c.dispose());

  test('amp models: loaded when set, cleared when taken away, loaded again in another project', () async {
    final pn = c.read(projectProvider.notifier);
    final sync = c.read(engineSyncProvider);
    final id = pn.addEffect(1, 0, FxKind.kiln);
    expect(engine.kilnCalls, isEmpty, reason: 'the built-in amp needs no file');
    pn.setEffectFile(id, 'C:/amps/Plexi.nam');
    expect(engine.kilnCalls, ['load:$id:C:/amps/Plexi.nam']);
    expect(sync.kilns.value[id]!.loading, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(sync.kilns.value[id]!.info!.name, 'Plexi');
    // A knob move does not load it again.
    pn.setEffectParam(id, KilnP.bass, 3);
    expect(engine.kilnCalls, hasLength(1));

    engine.kilnFailures.add('C:/amps/broken.nam');
    pn.setEffectFile(id, 'C:/amps/broken.nam');
    await Future<void>.delayed(Duration.zero);
    expect(sync.kilns.value[id]!.problem, 'not a model file');

    pn.setEffectFile(id, null);
    expect(engine.kilnCalls.last, 'clear:$id');
    expect(sync.kilns.value[id], isNull);

    pn.setEffectFile(id, 'C:/amps/Plexi.nam');
    final project = c.read(projectProvider);
    engine.kilnCalls.clear();
    pn.replace(project.copyWith(nextId: project.nextId + 1));
    expect(engine.kilnCalls, ['load:$id:C:/amps/Plexi.nam'], reason: 'the engine forgot the models of the last one');
  });

  test('the first read sends the full project', () {
    // The transport also sends its tempo, signature and loop state.
    expect(engine.calls.where((x) => x == 'sync'), hasLength(1));
    expect(engine.lastSync!.channels.length, 4);
  });

  test('knob moves take the fast parameter path', () {
    final pn = c.read(projectProvider.notifier);
    engine.calls.clear();
    pn.setParams(2, (x) => x.copyWith(volume: 0.5));
    pn.toggleMute(3);
    expect(engine.calls, ['params:2', 'params:3']);
    expect(engine.paramUpdates[2]!.volume, 0.5);
    expect(engine.paramUpdates[3]!.mute, isTrue);
  });

  test('swing and pattern selection have their own commands', () {
    final pn = c.read(projectProvider.notifier);
    pn.addPattern();
    engine.calls.clear();
    pn.setSwing(0.3);
    pn.selectPattern(0);
    expect(engine.calls, ['swing:0.3', 'pattern:0']);
  });

  test('structural edits (steps, channels, samples) resync the project', () async {
    final pn = c.read(projectProvider.notifier);
    for (final edit in <void Function()>[
      () => pn.toggleStep(1, 0),
      () => pn.addChannel(sampleId: 'builtin:rim', name: 'Rim'),
      () => pn.setChannelSample(1, sampleId: 'builtin:kick_punch', name: 'Kick Punch', rootKey: 60),
    ]) {
      await pumpEventQueue();
      engine.calls.clear();
      edit();
      expect(engine.calls, ['sync']);
    }
    expect(engine.lastSync!.channels.first.sampleId, 'builtin:kick_punch');
  });

  test('one project is on its way at a time, the last one arrives last', () async {
    final pn = c.read(projectProvider.notifier);
    final sync = c.read(engineSyncProvider);
    await pumpEventQueue();
    expect(sync.settled, isTrue);
    engine.calls.clear();
    final first = engine.syncGate = Completer<void>();
    for (var step = 0; step < 8; step++) {
      pn.toggleStep(1, step);
    }
    await pumpEventQueue();
    expect(engine.calls, ['sync'], reason: 'the first edit went out, the others wait for it');
    expect(engine.lastSync!.patterns.single.channelNotes.single.start, hasLength(1));
    expect(sync.settled, isFalse);
    engine.syncGate = null;
    first.complete();
    await pumpEventQueue();
    expect(engine.calls, ['sync', 'sync'], reason: 'what changed meanwhile goes together');
    expect(engine.lastSync!.patterns.single.channelNotes.single.start, hasLength(8));
    expect(sync.settled, isTrue);
  });

  test('a project on its way does not undo a knob moved meanwhile', () async {
    final pn = c.read(projectProvider.notifier);
    await pumpEventQueue();
    engine.calls.clear();
    final gate = engine.syncGate = Completer<void>();
    pn.toggleStep(1, 0);
    pn.setParams(2, (x) => x.copyWith(volume: 0.25));
    pn.setSwing(0.5);
    expect(engine.calls, ['sync', 'params:2', 'swing:0.5'], reason: 'heard at once');
    expect(engine.lastSync!.channels[1].params.volume, isNot(0.25), reason: 'taken before the knob moved');
    gate.complete();
    await pumpEventQueue();
    expect(engine.calls.last, 'sync');
    expect(engine.lastSync!.channels[1].params.volume, 0.25);
    expect(engine.lastSync!.swing, 0.5);
    // Nothing is on its way: the fast path is enough.
    engine.calls.clear();
    pn.setParams(2, (x) => x.copyWith(volume: 0.75));
    await pumpEventQueue();
    expect(engine.calls, ['params:2']);
  });

  test('undo is mirrored like any edit', () async {
    final pn = c.read(projectProvider.notifier);
    pn.toggleStep(1, 5);
    await pumpEventQueue();
    engine.calls.clear();
    pn.undo();
    expect(engine.calls, ['sync']);
    expect(engine.lastSync!.patterns.single.channelNotes, isEmpty);
  });

  test('synth knobs take the instrument fast path', () {
    final pn = c.read(projectProvider.notifier);
    final id = pn.addInstrumentChannel(Instrument.trio(), 'Trio');
    engine.calls.clear();
    pn.setInstrumentValue(id, 'cutoff', 800);
    expect(engine.calls, ['trio:$id']);
    expect((engine.synthUpdates[id]! as dynamic).cutoff, 800);
    final o = pn.addInstrumentChannel(Instrument.orbit(), 'Orbit');
    engine.calls.clear();
    pn.setInstrumentValue(o, 'fb', 0.5);
    expect(engine.calls, ['orbit:$o']);
  });

  test('kit pad knobs are fast, pad sounds resync', () async {
    final pn = c.read(projectProvider.notifier);
    final id = pn.addInstrumentChannel(Instrument.kit(), 'Kit');
    await pumpEventQueue();
    engine.calls.clear();
    final pad = c.read(projectProvider).channelById(id)!.instrument.pads[2];
    pn.setKitPad(id, 2, pad.copyWith(tune: 5));
    expect(engine.calls, ['pad:$id:2']);
    pn.setKitPad(id, 2, pad.copyWith(sampleId: 'builtin:rim'));
    expect(engine.calls.last, 'sync');
  });

  test('a SoundFont the engine has not loaded is loaded once, then resynced', () async {
    final pn = c.read(projectProvider.notifier);
    final id = pn.addInstrumentChannel(Instrument.soundFont('C:/fonts/gm.sf2'), 'Piano');
    await pumpEventQueue();
    expect(engine.calls, containsAllInOrder(['sync', 'font:C:/fonts/gm.sf2', 'sync']));
    expect(engine.calls.where((x) => x.startsWith('font:')).length, 1);
    engine.calls.clear();
    pn.setInstrument(id, c.read(projectProvider).channelById(id)!.instrument.copyWith(preset: 4));
    expect(engine.calls, ['program:$id:0:4']);
  });

  test('a SoundFont that fails to load is reported, not retried forever', () async {
    engine.failFonts = true;
    c.read(projectProvider.notifier).addInstrumentChannel(Instrument.soundFont('C:/gone.sf2'), 'Gone');
    await pumpEventQueue();
    expect(engine.calls.where((x) => x == 'font:C:/gone.sf2').length, 1);
    expect(c.read(missingSamplesProvider), ['sf2:C:/gone.sf2']);
  });

  group('playlist', () {
    Clip audio(String sampleId, {double pitch = 0, StretchMode mode = StretchMode.off, double bpm = 0}) => Clip(
      id: 0,
      trackId: 0,
      kind: ClipKind.audio,
      start: 0,
      length: ppq * 4,
      sampleId: sampleId,
      pitch: pitch,
      mode: mode,
      sourceBpm: bpm,
    );

    test('clips and tracks resync the whole project with the arrangement', () async {
      final pn = c.read(projectProvider.notifier);
      await pumpEventQueue();
      engine.calls.clear();
      final pid = c.read(projectProvider).pattern.id;
      final id = pn
          .addClips(
            [Clip(id: 0, trackId: 0, kind: ClipKind.pattern, start: ppq * 4, length: ppq * 4, patternId: pid)],
            [2],
          )
          .single;
      expect(engine.calls, ['sync']);
      final s = engine.lastSync!.arrangement;
      expect(s.tracks, hasLength(8));
      expect((s.patternClips.single.track, s.patternClips.single.start), (2, ppq * 4));
      pn.toggleTrackMute(c.read(projectProvider).arrangement.tracks[2].id);
      await pumpEventQueue();
      expect(engine.lastSync!.arrangement.tracks[2].mute, isTrue);
      pn.setLoopRange(0, ppq * 8);
      await pumpEventQueue();
      expect(engine.lastSync!.arrangement.loopEnd, ppq * 8);
      pn.deleteClips([id]);
      await pumpEventQueue();
      expect(engine.lastSync!.arrangement.patternClips, isEmpty);
    });

    test('a pitched clip in stretch mode gets its stretched copy rendered, then resyncs', () async {
      final pn = c.read(projectProvider.notifier);
      engine.variantGate = Completer<void>();
      pn.addClips([audio('builtin:crash', pitch: 12, mode: StretchMode.stretch)], [0]);
      await pumpEventQueue();
      expect(engine.calls.where((x) => x.startsWith('prepare:')), isEmpty, reason: 'waits for the settings to settle');
      await Future<void>.delayed(EngineSync.renderDelay + const Duration(milliseconds: 60));
      const variant = 'fx:2.00000:builtin:crash';
      expect(engine.calls, contains('prepare:$variant'));
      expect(c.read(renderingAudioProvider), {variant});
      expect(rendersAudio(c.read(renderingAudioProvider), 'builtin:crash'), isTrue);
      engine.calls.clear();
      engine.variantGate!.complete();
      await pumpEventQueue();
      expect(c.read(renderingAudioProvider), isEmpty);
      expect(engine.calls, ['sync'], reason: 'the new copy is picked up');
    });

    test('a failed render is not retried and the clip keeps its stand-in', () async {
      final pn = c.read(projectProvider.notifier);
      engine.failVariants = true;
      final id = pn.addClips([audio('builtin:crash', pitch: 5)], [0]).single;
      await Future<void>.delayed(EngineSync.renderDelay + const Duration(milliseconds: 60));
      expect(engine.calls.where((x) => x.startsWith('prepare:')), hasLength(1));
      expect(c.read(renderingAudioProvider), isEmpty);
      pn.setClip(id, (x) => x.copyWith(gainDb: -3));
      await Future<void>.delayed(EngineSync.renderDelay + const Duration(milliseconds: 60));
      expect(engine.calls.where((x) => x.startsWith('prepare:')), hasLength(1));
    });

    test('a dragged setting renders once, for its final value', () async {
      final pn = c.read(projectProvider.notifier);
      final id = pn.addClips([audio('builtin:crash', mode: StretchMode.stretch)], [0]).single;
      for (var st = 1; st <= 6; st++) {
        pn.setClip(id, (x) => x.copyWith(pitch: st.toDouble()), mergeKey: 'drag');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(EngineSync.renderDelay + const Duration(milliseconds: 60));
      final prepared = engine.calls.where((x) => x.startsWith('prepare:')).toList();
      expect(prepared, hasLength(1));
      expect(prepared.single, startsWith('prepare:fx:1.41421:'), reason: '6 semitones');
    });

    test('tempo changes re-render tempo-locked stretched clips after a pause', () async {
      final pn = c.read(projectProvider.notifier);
      pn.addClips([audio('builtin:crash', mode: StretchMode.stretch, bpm: 130)], [0]);
      await Future<void>.delayed(EngineSync.renderDelay + const Duration(milliseconds: 60));
      expect(engine.calls.where((x) => x.startsWith('prepare:')), isEmpty, reason: 'same tempo: no stretch');
      engine.calls.clear();
      final t = c.read(transportProvider.notifier);
      t.setTempo(120);
      t.setTempo(65);
      await Future<void>.delayed(EngineSync.tempoDelay + const Duration(milliseconds: 60));
      expect(engine.calls.where((x) => x == 'sync'), hasLength(1));
      await Future<void>.delayed(EngineSync.renderDelay + const Duration(milliseconds: 60));
      expect(engine.calls, contains('prepare:fx:2.00000:builtin:crash'));
    });

    test('unknown audio files are loaded once and reported when missing', () async {
      final pn = c.read(projectProvider.notifier);
      pn.addClips([audio('file:C:/takes/vox.wav')], [0]);
      await pumpEventQueue();
      expect(engine.calls, containsAllInOrder(['sync', 'load:C:/takes/vox.wav', 'sync']));
      expect(c.read(missingSamplesProvider), isEmpty);
    });
  });

  group('mixer', () {
    late ProjectNotifier pn;
    setUp(() {
      pn = c.read(projectProvider.notifier);
      engine.calls.clear();
    });
    List<String> mixerCalls() => [
      for (final x in engine.calls)
        if (x == 'mixer' || x.startsWith('insert:') || x.startsWith('route:') || x.startsWith('fx:')) x,
    ];

    test('the first read sends the whole mixer', () {
      final fresh = FakeEngineApi();
      final c2 = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(c.read(sharedPreferencesProvider)),
          engineApiProvider.overrideWithValue(fresh),
        ],
      );
      addTearDown(c2.dispose);
      c2.read(engineSyncProvider);
      expect(fresh.calls.where((x) => x == 'mixer'), hasLength(1));
      expect(fresh.lastMixer!.inserts, hasLength(mixerInsertCount));
      expect(fresh.lastMixer!.inserts[3].routes.single.to, masterInsert);
    });

    test('faders, pans and switches take the insert fast path', () {
      pn.setInsertVolume(2, 0.5);
      pn.setInsertPan(2, 0.25);
      pn.toggleInsertMute(4);
      pn.toggleInsertSolo(5);
      expect(mixerCalls(), ['insert:2', 'insert:2', 'insert:4', 'insert:5']);
      expect(engine.insertUpdates[2]!.volume, 0.5);
      expect(engine.insertUpdates[2]!.pan, 0.25);
      expect(engine.insertUpdates[4]!.mute, isTrue);
      expect(engine.insertUpdates[5]!.solo, isTrue);
    });

    test('an exclusive solo updates every insert whose solo changed', () {
      pn.toggleInsertSolo(2);
      engine.calls.clear();
      pn.toggleInsertSolo(3);
      expect(mixerCalls(), unorderedEquals(['insert:2', 'insert:3']));
    });

    test('send levels take the route fast path, new routes resync', () {
      pn.setRouteLevel(6, masterInsert, 1.25);
      expect(mixerCalls(), ['route:6:0']);
      expect(engine.routeUpdates[(6, 0)], 1.25);
      engine.calls.clear();
      pn.setRoute(6, 7, on: true);
      expect(mixerCalls(), ['mixer']);
      expect([for (final r in engine.lastMixer!.inserts[6].routes) r.to], [0, 7]);
      engine.calls.clear();
      pn.setRoute(6, 7, on: true, sidechain: true);
      expect(mixerCalls(), ['mixer'], reason: 'audio → sidechain changes the graph');
      expect(engine.lastMixer!.inserts[6].routes.last.sidechain, isTrue);
    });

    test('effect settings take the slot fast path, new effects resync', () {
      final id = pn.addEffect(2, 3, FxKind.press);
      expect(mixerCalls(), ['mixer']);
      expect(engine.lastMixer!.inserts[2].slots.single.id, id);
      engine.calls.clear();
      pn.setEffectParam(id, PressP.threshold, -30);
      pn.setEffectEnabled(id, false);
      pn.setEffectMix(id, 0.5);
      expect(mixerCalls(), ['fx:2:3', 'fx:2:3', 'fx:2:3']);
      final sent = engine.slotUpdates[(2, 3)]!;
      expect(sent.params[PressP.threshold], -30);
      expect((sent.enabled, sent.mix), (false, 0.5));
      engine.calls.clear();
      pn.moveEffect(2, 3, 4);
      expect(mixerCalls(), ['mixer'], reason: 'a move changes the slot layout');
      expect(engine.lastMixer!.inserts[2].slots.single.slot, 4);
      engine.calls.clear();
      pn.undo();
      pn.undo();
      expect(mixerCalls(), ['mixer', 'fx:2:3']);
    });

    test('a fast path the engine refuses falls back to a full sync', () {
      final id = pn.addEffect(1, 0, FxKind.nave);
      engine.lastMixer = null; // the engine lost its copy (e.g. restarted)
      engine.calls.clear();
      pn.setEffectParam(id, NaveP.size, 0.2);
      expect(mixerCalls(), ['mixer']);
      engine.calls.clear();
      pn.setRouteLevel(1, masterInsert, 0.5);
      expect(mixerCalls(), ['route:1:0'], reason: 'the resync restored the route');
    });

    test('mixer edits leave the channel sync alone', () {
      pn.setInsertWidth(3, 0.2);
      pn.addEffect(3, 0, FxKind.span);
      expect(engine.calls.where((x) => x == 'sync'), isEmpty);
    });
  });

  test('meter bank holds peaks and falls back slowly', () {
    final bank = MeterBank(1);
    final hit = Float32List.fromList([1.0, 0.5, 0.2, 0.1]);
    final silent = Float32List(4);
    bank.feed(hit, 1 / 60);
    expect(bank.reading(0, 0, hit).peakDb, closeTo(0, 1e-6));
    expect(bank.reading(0, 1, hit).peakDb, closeTo(-6.02, 0.01));
    // One second of silence: peak released 26 dB, hold still at 0 dB.
    for (var i = 0; i < 60; i++) {
      bank.feed(silent, 1 / 60);
    }
    final r = bank.reading(0, 0, silent);
    expect(r.peakDb, closeTo(-26, 0.5));
    expect(r.holdDb, closeTo(0, 1e-6));
    expect(r.rmsDb, MeterScale.floorDb);
    // After the hold time the marker falls.
    for (var i = 0; i < 60; i++) {
      bank.feed(silent, 1 / 60);
    }
    expect(bank.reading(0, 0, silent).holdDb, lessThan(-5));
  });
}
