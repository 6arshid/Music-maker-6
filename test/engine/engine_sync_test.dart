import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/core/settings/app_settings.dart';
import 'package:music_maker_6/design/meter.dart';
import 'package:music_maker_6/engine/engine_api.dart';
import 'package:music_maker_6/engine/engine_sync.dart';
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
