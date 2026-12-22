import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/comping.dart';
import 'package:edner_records_6/model/project.dart';

const bar = ppq * 4;
const tempo = 120.0;
const secsPerBar = 2.0;

/// Take 1 recorded over bars 0–4; take 2 recorded over bars 1–3 later, so
/// take 1 is cut there and muted (as recording does).
Project recorded() {
  final p = Project.initial();
  Clip take(int id, String file, String name, int start, int length, double offset, {bool muted = false}) => Clip(
    id: id,
    trackId: 1,
    kind: ClipKind.audio,
    start: start,
    length: length,
    sampleId: 'file:$file',
    name: name,
    sourceOffset: offset,
    muted: muted,
  );
  return p.copyWith(
    arrangement: p.arrangement.withClips([
      take(10, 'a.wav', 'Take 1', 0, bar, 0),
      take(11, 'a.wav', 'Take 1', bar, bar * 2, secsPerBar, muted: true),
      take(12, 'a.wav', 'Take 1', bar * 3, bar, secsPerBar * 3),
      take(20, 'b.wav', 'Take 2', bar, bar * 2, 0),
    ]),
    nextId: 100,
  );
}

List<(int, int, String, bool)> lane(Project p) => [
  for (final c in p.arrangement.clips)
    if (c.trackId == 1) (c.start, c.end, c.sampleId!.substring(5), c.muted),
]..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$3.compareTo(b.$3));

void main() {
  test('takes are told apart by file and alignment, in recording order', () {
    final takes = takesOf(recorded(), 1, tempo: tempo);
    expect([for (final t in takes) t.name], ['Take 1', 'Take 2']);
    expect(takes.first.clips.length, 3, reason: 'cut parts of one take stay one take');
    expect(heardAt(recorded(), 1, bar * 2, tempo: tempo), takes[1].key);
    expect(heardAt(recorded(), 1, 0, tempo: tempo), takes[0].key);
  });

  test('a swipe makes the take heard in its range only', () {
    final p = recorded();
    final take1 = takesOf(p, 1, tempo: tempo).first.key;
    final out = compRange(p, 1, take1, bar + bar ~/ 2, bar * 2 + bar ~/ 2, tempo: tempo);
    expect(heardAt(out, 1, bar + bar ~/ 4, tempo: tempo), isNot(take1), reason: 'before the swipe');
    expect(heardAt(out, 1, bar * 2, tempo: tempo), take1);
    expect(heardAt(out, 1, bar * 2 + bar * 3 ~/ 4, tempo: tempo), isNot(take1), reason: 'after the swipe');
    final heard = [
      for (final c in out.arrangement.clips)
        if (!c.muted && c.start < bar * 2 + bar ~/ 2 && c.end > bar + bar ~/ 2) c,
    ];
    expect(heard.length, 1, reason: 'only one take sounds there');
    // The cut part of take 1 plays the right moment of its file.
    expect(heard.single.sourceOffset, closeTo(secsPerBar * 1.5, 1e-9));
  });

  test('a take without a clip in the range is made from its file', () {
    final p = recorded();
    final take2 = takesOf(p, 1, tempo: tempo)[1].key;
    // Take 2 lasts 6 s from bar 1: its file covers bars 1–4.
    final out = compRange(p, 1, take2, bar * 3, bar * 4, tempo: tempo, secondsOfSample: (_) => 6);
    expect(heardAt(out, 1, bar * 3 + 10, tempo: tempo), take2);
    final made = out.arrangement.clips.firstWhere((c) => c.start == bar * 3 && !c.muted);
    expect(made.sampleId, 'file:b.wav');
    expect(made.sourceOffset, closeTo(4, 1e-9), reason: 'two bars into its file');
    // Without knowing the file's length, nothing is made.
    final none = compRange(p, 1, take2, bar * 3, bar * 4, tempo: tempo);
    expect(heardAt(none, 1, bar * 3 + 10, tempo: tempo), isNull);
  });

  test('swiping back and tidying joins the parts again', () {
    final p = recorded();
    final keys = takesOf(p, 1, tempo: tempo);
    var q = compRange(p, 1, keys[0].key, bar + bar ~/ 2, bar * 2, tempo: tempo);
    q = compRange(q, 1, keys[1].key, bar + bar ~/ 2, bar * 2, tempo: tempo);
    q = tidyTakes(q, 1, tempo: tempo);
    expect(lane(q), lane(p).toList(), reason: 'back where it started');
  });

  test('nothing changes when the take already plays there', () {
    final p = recorded();
    final take2 = takesOf(p, 1, tempo: tempo)[1].key;
    expect(identical(compRange(p, 1, take2, bar, bar * 3, tempo: tempo), p), isTrue);
  });
}
