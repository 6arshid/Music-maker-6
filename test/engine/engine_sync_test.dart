import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/core/settings/app_settings.dart';
import 'package:music_maker_6/design/meter.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/engine/engine_sync.dart';
import 'package:music_maker_6/model/project.dart';
import 'package:music_maker_6/model/project_notifier.dart';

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

  test('the first read sends the full project', () {
    expect(engine.calls, ['sync']);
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

  test('structural edits (steps, channels, samples) resync the project', () {
    final pn = c.read(projectProvider.notifier);
    engine.calls.clear();
    pn.toggleStep(1, 0);
    pn.addChannel(sampleId: 'builtin:rim', name: 'Rim');
    pn.setChannelSample(1, sampleId: 'builtin:kick_punch', name: 'Kick Punch', rootKey: 60);
    expect(engine.calls, ['sync', 'sync', 'sync']);
    expect(engine.lastSync!.channels.first.sampleId, 'builtin:kick_punch');
  });

  test('undo is mirrored like any edit', () {
    final pn = c.read(projectProvider.notifier);
    pn.toggleStep(1, 5);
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

  test('kit pad knobs are fast, pad sounds resync', () {
    final pn = c.read(projectProvider.notifier);
    final id = pn.addInstrumentChannel(Instrument.kit(), 'Kit');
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
