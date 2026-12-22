import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

void main() {
  late ProviderContainer c;
  late ProjectNotifier pn;
  Project p() => c.read(projectProvider);
  List<int> steps(int channelId) => [for (final n in p().pattern.notesOf(channelId)) n.start ~/ stepTicks];

  setUp(() async {
    final prefs = await testPrefs();
    c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        engineApiProvider.overrideWithValue(FakeEngineApi()),
      ],
    );
    pn = c.read(projectProvider.notifier);
  });
  tearDown(() => c.dispose());

  test('new project: four empty drum channels with localized names', () {
    expect(p().channels.map((x) => x.name), ['Kick', 'Clap', 'Hat Closed', 'Snare']);
    expect(p().pattern.notes, isEmpty);
    expect(p().pattern.steps, 16);
    expect(p().pattern.name, 'Pattern 1');
  });

  test('toggling a step adds and removes a 16th note; each toggle is undoable', () {
    pn.toggleStep(1, 4);
    expect(steps(1), [4]);
    final n = p().pattern.stepNote(1, 4)!;
    expect(n.start, 960);
    expect(n.length, stepTicks);
    expect(n.velocity, defaultVelocity);
    pn.toggleStep(1, 4);
    expect(steps(1), isEmpty);
    pn.undo();
    expect(steps(1), [4]);
    pn.undo();
    expect(steps(1), isEmpty);
    pn.redo();
    expect(steps(1), [4]);
  });

  test('a paint stroke is a single undo step', () {
    for (var s = 0; s < 8; s++) {
      pn.setStep(2, s, true, mergeKey: 'stroke-1');
    }
    pn.seal();
    expect(steps(2), [0, 1, 2, 3, 4, 5, 6, 7]);
    pn.undo();
    expect(steps(2), isEmpty);
  });

  test('fill every N, shift (rotate) and clear', () {
    pn.fillEvery(1, 4);
    expect(steps(1), [0, 4, 8, 12]);
    pn.shiftSteps(1, 1);
    expect(steps(1), [1, 5, 9, 13]);
    pn.shiftSteps(1, -2);
    expect(steps(1), [3, 7, 11, 15]);
    pn.clearChannel(1);
    expect(steps(1), isEmpty);
  });

  test('step graph edits velocity, pan and pitch within range', () {
    pn.toggleStep(1, 0);
    pn.setStepValue(1, 0, StepLane.velocity, 1.7);
    pn.setStepValue(1, 0, StepLane.pan, -0.5);
    pn.setStepValue(1, 0, StepLane.pitch, 40);
    final n = p().pattern.stepNote(1, 0)!;
    expect(n.velocity, 1.0);
    expect(n.pan, -0.5);
    expect(n.key, defaultStepKey + 24);
    // Off steps are not created by the graph.
    pn.setStepValue(1, 3, StepLane.velocity, 0.5);
    expect(p().pattern.stepNote(1, 3), isNull);
  });

  test('channel params merge per drag and seal', () {
    for (final v in [0.5, 0.4, 0.3]) {
      pn.setParams(1, (x) => x.copyWith(volume: v), mergeKey: 'vol:1');
    }
    pn.seal();
    expect(p().channelById(1)!.params.volume, 0.3);
    pn.undo();
    expect(p().channelById(1)!.params.volume, 0.78);
  });

  test('solo is exclusive and toggles off', () {
    pn.toggleSolo(2);
    expect([for (final ch in p().channels) ch.params.solo], [false, true, false, false]);
    pn.toggleSolo(3);
    expect([for (final ch in p().channels) ch.params.solo], [false, false, true, false]);
    pn.toggleSolo(3);
    expect(p().anySolo, isFalse);
  });

  test('add, clone (with notes), move and delete channels', () {
    pn.toggleStep(1, 2);
    final added = pn.addChannel(sampleId: 'builtin:rim', name: 'Rim', after: 1);
    expect(p().channels[1].id, added);
    final clone = pn.cloneChannel(1);
    expect(p().channels[1].id, clone);
    expect(p().channels[1].name, 'Kick copy');
    expect(steps(clone), [2]);
    pn.moveChannel(clone, 2);
    expect(p().indexOfChannel(clone), 3);
    pn.deleteChannels([clone, added]);
    expect(p().channels.length, 4);
    expect(p().pattern.notes.containsKey(clone), isFalse);
  });

  test('patterns: add, clone, rename, length, select and delete', () {
    pn.toggleStep(1, 0);
    pn.addPattern();
    expect(p().patterns.length, 2);
    expect(p().currentPattern, 1);
    expect(p().pattern.notes, isEmpty);
    pn.selectPattern(0);
    pn.clonePattern();
    expect(p().patterns.length, 3);
    expect(p().currentPattern, 1);
    expect(steps(1), [0]);
    pn.renamePattern('Verse');
    expect(p().pattern.name, 'Verse');
    pn.setPatternSteps(32);
    expect(p().pattern.lengthTicks, 32 * stepTicks);
    pn.deletePattern();
    expect(p().patterns.length, 2);
    expect(p().currentPattern, 0);
  });

  test('JSON round trip keeps everything', () {
    pn.fillEvery(1, 2);
    pn.setStepValue(1, 2, StepLane.pan, 0.25);
    pn.setParams(3, (x) => x.copyWith(filter: FilterType.highPass, cutoff: 800, insert: 5));
    pn.setChannelGroup(3, 'Drums');
    pn.setSwing(0.4);
    final json = jsonDecode(jsonEncode(p().toJson())) as Map<String, Object?>;
    final back = Project.fromJson(json);
    expect(back.channels.length, 4);
    expect(back.channelById(3)!.params, p().channelById(3)!.params);
    expect(back.channelById(3)!.group, 'Drums');
    expect(back.pattern.notesOf(1), p().pattern.notesOf(1));
    expect(back.swing, 0.4);
    expect(back.nextId, p().nextId);
  });

  test('toSync describes channels, notes and pattern lengths for the engine', () {
    pn.toggleStep(4, 3);
    final s = p().toSync();
    expect(s.channels.map((x) => x.id), [1, 2, 3, 4]);
    expect(s.channels.first.sampleId, 'builtin:kick');
    expect(s.patterns.single.lengthTicks, BigInt.from(16 * stepTicks));
    final notes = s.patterns.single.channelNotes.single;
    expect(notes.channelId, 4);
    expect(notes.start, [3 * stepTicks]);
  });

  test('the engine gets the notes as lists of numbers, converted once', () {
    pn.setNotes(2, const [
      Note(start: 960, length: 480, key: 64, velocity: 0.5, pan: -0.25),
      Note(start: 0, length: 240, key: 60, velocity: 1, slide: true),
    ]);
    final a = p().toSync().patterns.single.channelNotes.single;
    expect(a.start, [0, 960]);
    expect(a.length, [240, 480]);
    expect(a.key, [60, 64]);
    expect(a.velocity, [1.0, 0.5]);
    expect(a.pan, [0.0, -0.25]);
    expect(a.slide, [1, 0]);
    pn.toggleStep(4, 0);
    final b = p().toSync().patterns.single.channelNotes;
    expect(b, hasLength(2));
    expect(b.firstWhere((x) => x.channelId == 2).start, same(a.start), reason: 'these notes did not change');
  });

  test('notes stay in order, and chords as they were given', () {
    const chord = [Note(start: 480, key: 67), Note(start: 480, key: 60), Note(start: 480, key: 64)];
    pn.setNotes(1, chord);
    expect(p().pattern.notesOf(1), chord, reason: 'nothing to sort');
    pn.setNotes(1, const [...chord, Note(start: 0, key: 72)]);
    expect([for (final n in p().pattern.notesOf(1)) (n.start, n.key)], [(0, 72), (480, 60), (480, 64), (480, 67)]);
    // A file with its notes out of order.
    final json = p().toJson();
    final list = (((json['patterns']! as List).first as Map)['notes'] as Map)['1'] as List;
    final turned = list.reversed.toList();
    list.setAll(0, turned);
    final back = Project.fromJson(jsonDecode(jsonEncode(json)) as Map<String, Object?>);
    expect(back.pattern.notesOf(1).map((n) => n.start), [0, 480, 480, 480]);
  });

  test('Persian project uses Persian channel and pattern names', () async {
    final prefs = await testPrefs(lang: 'fa');
    final fa = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        engineApiProvider.overrideWithValue(FakeEngineApi()),
      ],
    );
    addTearDown(fa.dispose);
    final proj = fa.read(projectProvider);
    expect(proj.channels.first.name, 'کیک');
    expect(proj.pattern.name, 'الگو ۱');
  });
}
