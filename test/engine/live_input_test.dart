import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/engine/live_input.dart';
import 'package:edner_records_6/features/channel_rack/rack_state.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late FakeEngineApi engine;
  late ProviderContainer c;

  Future<void> setUpContainer(WidgetTester tester) async {
    final prefs = await testPrefs();
    engine = FakeEngineApi();
    c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs), engineApiProvider.overrideWithValue(engine)],
    );
    addTearDown(c.dispose);
    c.read(transportProvider);
    // Kept listened like the shell does (unlistened providers are paused).
    c.listen(liveInputProvider, (_, _) {});
    c.listen(heldKeysProvider, (_, _) {});
  }

  /// Lets provider timers (history sealing etc.) run out before the test ends.
  Future<void> finish(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> frame(WidgetTester tester, double ticks, {bool playing = true}) async {
    engine.telemetryController.add(FakeEngineApi.frame(ticks, playing: playing));
    await tester.pump(const Duration(milliseconds: 16));
  }

  testWidgets('typing keys play the target channel only when enabled', (tester) async {
    await setUpContainer(tester);
    await simulateKeyDownEvent(LogicalKeyboardKey.keyZ, physicalKey: PhysicalKeyboardKey.keyZ);
    expect(engine.calls.where((x) => x.startsWith('noteOn')), isEmpty);

    c.read(keyboardPianoProvider.notifier).setEnabled(true);
    await simulateKeyUpEvent(LogicalKeyboardKey.keyZ, physicalKey: PhysicalKeyboardKey.keyZ);
    await simulateKeyDownEvent(LogicalKeyboardKey.keyZ, physicalKey: PhysicalKeyboardKey.keyZ);
    expect(engine.calls.last, 'noteOn:1:60');
    expect(c.read(heldKeysProvider), {60});
    await simulateKeyUpEvent(LogicalKeyboardKey.keyZ, physicalKey: PhysicalKeyboardKey.keyZ);
    expect(engine.calls.last, 'noteOff:1:60');
    expect(c.read(heldKeysProvider), isEmpty);

    // ']' raises the octave; the upper row starts an octave above.
    await simulateKeyDownEvent(LogicalKeyboardKey.bracketRight, physicalKey: PhysicalKeyboardKey.bracketRight);
    await simulateKeyUpEvent(LogicalKeyboardKey.bracketRight, physicalKey: PhysicalKeyboardKey.bracketRight);
    expect(c.read(keyboardPianoProvider).octave, 5);
    await simulateKeyDownEvent(LogicalKeyboardKey.keyQ, physicalKey: PhysicalKeyboardKey.keyQ);
    expect(engine.calls.last, 'noteOn:1:84');
    await simulateKeyUpEvent(LogicalKeyboardKey.keyQ, physicalKey: PhysicalKeyboardKey.keyQ);
    await finish(tester);
  });

  testWidgets('selecting a rack channel retargets the live input and MIDI', (tester) async {
    await setUpContainer(tester);
    expect(engine.midiTarget, 1);
    c.read(rackViewProvider.notifier).select(3);
    expect(c.read(liveTargetProvider), 3);
    expect(engine.midiTarget, 3);
    c.read(liveInputProvider).noteOn(62, 0.7, NoteSource.mouse);
    expect(engine.calls.last, 'noteOn:3:62');
    await finish(tester);
  });

  testWidgets('MIDI notes are shown as held but not sent twice', (tester) async {
    await setUpContainer(tester);
    engine.calls.clear();
    engine.midiController.add(const MidiEvent(kind: 1, data: 64, value: 0.5));
    await tester.pump();
    expect(c.read(heldKeysProvider), {64});
    engine.midiController.add(const MidiEvent(kind: 0, data: 64, value: 0));
    await tester.pump();
    expect(c.read(heldKeysProvider), isEmpty);
    expect(engine.calls.where((x) => x.startsWith('note')), isEmpty, reason: 'the engine routes MIDI itself');
    await finish(tester);
  });

  testWidgets('armed recording writes played notes into the pattern as one undo step', (tester) async {
    await setUpContainer(tester);
    final live = c.read(liveInputProvider);
    c.read(transportProvider.notifier).toggleRecord();
    await frame(tester, 0);
    await frame(tester, 480);
    live.noteOn(60, 0.9, NoteSource.mouse);
    live.noteOn(67, 0.5, NoteSource.mouse);
    await frame(tester, 960);
    live.noteOff(60, NoteSource.mouse);
    final first = c.read(projectProvider).pattern.notesOf(1).single;
    expect((first.start, first.length, first.key, first.velocity), (480, 480, 60, 0.9));
    await frame(tester, 1440);
    // Stopping commits notes still held at the stop position.
    await frame(tester, 1440, playing: false);
    final notes = c.read(projectProvider).pattern.notesOf(1);
    expect(notes.map((n) => (n.start, n.length, n.key)), [(480, 480, 60), (480, 960, 67)]);
    c.read(projectProvider.notifier).undo();
    expect(c.read(projectProvider).pattern.notesOf(1), isEmpty);
    await finish(tester);
  });

  testWidgets('nothing is recorded when not armed', (tester) async {
    await setUpContainer(tester);
    final live = c.read(liveInputProvider);
    await frame(tester, 0);
    live.noteOn(60, 0.9, NoteSource.mouse);
    await frame(tester, 480);
    live.noteOff(60, NoteSource.mouse);
    expect(c.read(projectProvider).pattern.notesOf(1), isEmpty);
    expect(live.recordingCount, 0);
    await finish(tester);
  });
  testWidgets('several selected channels play and record the same notes', (tester) async {
    await setUpContainer(tester);
    final live = c.read(liveInputProvider);
    c.read(rackViewProvider.notifier).select(1);
    c.read(rackViewProvider.notifier).select(3, additive: true);
    expect(c.read(liveTargetsProvider), [1, 3]);
    expect(engine.midiTarget, 1);
    c.read(transportProvider.notifier).toggleRecord();
    await frame(tester, 0);
    engine.calls.clear();
    live.noteOn(60, 0.8, NoteSource.mouse);
    expect(engine.calls, ['noteOn:1:60', 'noteOn:3:60']);
    // A MIDI note already plays on the engine target; only the others are sent.
    engine.midiController.add(const MidiEvent(kind: 1, data: 64, value: 0.5));
    await tester.pump();
    expect(engine.calls.last, 'noteOn:3:64');
    await frame(tester, 480);
    live.noteOff(60, NoteSource.mouse);
    engine.midiController.add(const MidiEvent(kind: 0, data: 64, value: 0));
    await tester.pump();
    final p = c.read(projectProvider).pattern;
    for (final ch in [1, 3]) {
      expect(p.notesOf(ch).map((n) => n.key).toSet(), {60, 64}, reason: 'channel $ch');
    }
    c.read(projectProvider.notifier).undo();
    expect(c.read(projectProvider).pattern.notesOf(3), isEmpty, reason: 'one undo step');
    await finish(tester);
  });
}
