import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/design/buttons.dart';
import 'package:edner_records_6/engine/engine_api.dart';
import 'package:edner_records_6/features/analysis/audio_tools_dialog.dart';
import 'package:edner_records_6/features/transport/transport_state.dart';
import 'package:edner_records_6/features/workspace/hint_bar.dart';
import 'package:edner_records_6/l10n/app_localizations.dart';
import 'package:edner_records_6/model/audio_results.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/project_notifier.dart';

import '../helpers/test_app.dart';

const bar = ppq * 4;

Clip audioClip({int start = bar, double offset = 0}) => Clip(
  id: 500,
  trackId: 0,
  kind: ClipKind.audio,
  start: start,
  length: 4 * bar,
  sampleId: 'file:song.wav',
  name: 'Song',
  sourceOffset: offset,
);

void main() {
  test('heard chords land where the clip plays them, merged and cut', () {
    // 120 BPM: one second is two beats.
    final c = audioClip(offset: 1);
    final chords = chordsOnTimeline(c, [
      (start: 0, end: 2, root: 9, quality: 2), // half before the clip starts
      (start: 2, end: 3, root: 9, quality: 2), // the same chord again: merged
      (start: 3, end: 5, root: 5, quality: 1),
      (start: 5, end: 6, root: 0, quality: 0), // no chord
    ], 120);
    expect(chords.map((x) => (x.tick, x.length, x.name())), [(bar, 2 * ppq * 2, 'Am'), (bar + 4 * ppq, 4 * ppq, 'F')]);
  });

  test('heard notes become a part; drums map to the engine drum sounds', () {
    final c = audioClip();
    final melody = notesOnTimeline(
      c,
      [(start: 0.5, length: 0.5, key: 69, velocity: 0.8)],
      120,
      drums: false,
      barTicks: bar,
    );
    expect(melody.lanes['']!.single.start, ppq);
    expect(melody.lanes['']!.single.length, ppq);
    expect(melody.lengthTicks, 4 * bar);
    final drums = notesOnTimeline(
      c,
      [(start: 0, length: 0.1, key: 36, velocity: 1), (start: 0.5, length: 0.1, key: 42, velocity: 0.5)],
      120,
      drums: true,
      barTicks: bar,
    );
    expect(drums.lanes.keys, containsAll(['kick', 'hat_closed']));
  });

  test('stems go on new tracks under the clip, which is muted', () {
    var p = Project.initial();
    final t = p.arrangement.tracks[2].id;
    p = p.copyWith(arrangement: p.arrangement.withClips([audioClip().copyWith(trackId: t)]));
    final (q, ids) = withStems(p, 500, [('Drums', 'file:d.wav'), ('Bass', 'file:b.wav')]);
    final a = q.arrangement;
    expect(a.tracks[3].id, ids[0]);
    expect(a.tracks[4].name, 'Bass');
    expect(a.clips.firstWhere((c) => c.id == 500).muted, isTrue);
    final stem = a.clips.firstWhere((c) => c.trackId == ids[0]);
    expect((stem.start, stem.length, stem.sampleId, stem.muted), (bar, 4 * bar, 'file:d.wav', false));
  });

  testWidgets('the dialog analyses a clip and writes its chords, notes and stems', (tester) async {
    await prepareAssets(tester);
    await tester.binding.setSurfaceSize(const Size(1600, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final engine = FakeEngineApi();
    await tester.pumpWidget(testApp(await testPrefs(), engine: engine));
    await settleAll(tester);
    final ctx = tester.element(find.byType(HintBar));
    final l = L10n.of(ctx);
    final c = ProviderScope.containerOf(ctx);
    c.read(transportProvider.notifier).setTempo(120);
    final track = c.read(projectProvider).arrangement.tracks.first.id;
    c
        .read(projectProvider.notifier)
        .replace(
          c
              .read(projectProvider)
              .copyWith(
                arrangement: c.read(projectProvider).arrangement.withClips([
                  audioClip(start: 0).copyWith(trackId: track),
                ]),
              ),
        );
    unawaited(showAudioToolsDialog(ctx, 500));
    await settleAll(tester);
    expect(engine.analysisCalls, ['analyze:file:song.wav']);
    expect(find.textContaining('120.0 BPM'), findsOneWidget);

    await tester.tap(find.widgetWithText(Mm6Button, l.toolsWriteChords));
    await tester.pumpAndSettle();
    expect(c.read(projectProvider).arrangement.chords.map((x) => x.name()), ['Am', 'F', 'C', 'G']);

    final channels = c.read(projectProvider).channels.length;
    await tester.tap(find.widgetWithText(Mm6Button, l.toolsMidiMelody));
    await settleAll(tester);
    final p = c.read(projectProvider);
    expect(p.channels.length, channels + 1);
    expect(p.patterns.last.notesOf(p.channels.last.id).map((n) => n.key), [57, 60]);

    await tester.tap(find.widgetWithText(Mm6Button, l.toolsSeparate));
    await settleAll(tester);
    expect(engine.analysisCalls.last, 'separate:file:song.wav:0,1,2,3');
    final names = c.read(projectProvider).arrangement.tracks.map((t) => t.name);
    expect(names, containsAll([l.stemVocals, l.stemDrums, l.stemBass, l.stemOther]));
    Navigator.of(tester.element(find.byType(AudioToolsDialog))).pop();
    await tester.pumpAndSettle();
  });
}
