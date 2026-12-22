import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/project.dart';
import 'package:edner_records_6/model/sections.dart';

const bar = ppq * 4;

Clip pat(int id, int start, {int length = bar, int track = 1}) =>
    Clip(id: id, trackId: track, kind: ClipKind.pattern, start: start, length: length, patternId: 1);

/// A song of three sections, A (bars 1–2), B (bars 3–4), C (bars 5–6),
/// with one clip per bar on track 1, a long clip over A and B on track 2,
/// a chord, a lyric and a comment in B.
Project song() {
  final p = Project.initial();
  final a = p.arrangement
      .withClips([for (var i = 0; i < 6; i++) pat(100 + i, i * bar), pat(200, bar, length: bar * 2, track: 2)])
      .withMarkers(const [
        Marker(id: 10, tick: 0, name: 'A'),
        Marker(id: 11, tick: bar * 2, name: 'B'),
        Marker(id: 12, tick: bar * 4, name: 'C'),
      ])
      .withChords(const [ChordEvent(id: 20, tick: bar * 2, length: bar, root: 9, quality: 'm')])
      .withLyrics(const [LyricLine(id: 21, tick: bar * 3, length: bar, text: 'la la')])
      .withComments(const [TimelineComment(id: 22, tick: bar * 2 + 10, text: 'louder')]);
  return p.copyWith(arrangement: a, nextId: 1000);
}

Section named(Project p, String name) =>
    sectionsOf(p.arrangement, barTicks: bar).firstWhere((s) => s.marker.name == name);

List<int> starts(Project p, {int track = 1}) => [
  for (final c in p.arrangement.clips)
    if (c.trackId == track) c.start,
];

void main() {
  test('sections run from marker to marker, the last to the song end', () {
    final s = sectionsOf(song().arrangement, barTicks: bar);
    expect(
      [for (final x in s) (x.marker.name, x.start, x.end)],
      [('A', 0, bar * 2), ('B', bar * 2, bar * 4), ('C', bar * 4, bar * 6)],
    );
    expect(sectionAt(song().arrangement, bar * 3, barTicks: bar)!.marker.name, 'B');
  });

  test('duplicate puts a copy right after and moves the rest', () {
    final p = song();
    final out = duplicateSection(p, named(p, 'B'), tempo: 120);
    final a = out.arrangement;
    expect(starts(out), [0, bar, bar * 2, bar * 3, bar * 4, bar * 5, bar * 6, bar * 7]);
    expect([for (final m in a.markers) (m.name, m.tick)], [('A', 0), ('B', bar * 2), ('B', bar * 4), ('C', bar * 6)]);
    expect([for (final c in a.chords) c.tick], [bar * 2, bar * 4]);
    expect([for (final c in a.lyrics) c.tick], [bar * 3, bar * 5]);
    expect([for (final c in a.comments) c.tick], [bar * 2 + 10, bar * 4 + 10]);
    // The long clip on track 2 was cut at the section edge, its B part
    // copied.
    expect(starts(out, track: 2), [bar, bar * 2, bar * 4]);
    final ids = [for (final c in a.clips) c.id];
    expect(ids.toSet().length, ids.length, reason: 'every clip keeps an id of its own');
    expect(out.nextId, greaterThan(1000));
  });

  test('move puts the section before another and closes its gap', () {
    final p = song();
    final out = moveSection(p, named(p, 'C'), 0, tempo: 120);
    final a = out.arrangement;
    expect([for (final m in a.markers) (m.name, m.tick)], [('C', 0), ('A', bar * 2), ('B', bar * 4)]);
    expect(starts(out).length, 6);
    expect([for (final c in a.clips.where((c) => c.trackId == 1)) c.id], [104, 105, 100, 101, 102, 103]);
    expect([for (final c in a.chords) c.tick], [bar * 4]);
  });

  test('move to the end', () {
    final p = song();
    final out = moveSection(p, named(p, 'A'), bar * 6, tempo: 120);
    expect([for (final m in out.arrangement.markers) (m.name, m.tick)], [('B', 0), ('C', bar * 2), ('A', bar * 4)]);
    expect(out.arrangement.end, bar * 6, reason: 'the song is as long as before');
  });

  test('delete removes everything in the section', () {
    final p = song();
    final out = deleteSection(p, named(p, 'B'), tempo: 120);
    final a = out.arrangement;
    expect(starts(out), [0, bar, bar * 2, bar * 3]);
    expect(a.chords, isEmpty);
    expect(a.lyrics, isEmpty);
    expect(a.comments, isEmpty);
    expect([for (final m in a.markers) m.name], ['A', 'C']);
  });

  test('copy before another section', () {
    final p = song();
    final out = copySection(p, named(p, 'A'), bar * 4, tempo: 120);
    expect([for (final m in out.arrangement.markers) m.name], ['A', 'B', 'A', 'C']);
    expect(out.arrangement.end, bar * 8);
  });

  test('a move onto itself changes nothing', () {
    final p = song();
    final b = named(p, 'B');
    expect(identical(moveSection(p, b, bar * 3, tempo: 120), p), isTrue);
    expect(identical(moveSection(p, b, bar * 2, tempo: 120), p), isTrue);
  });

  group('lanes', () {
    test('saved and read back', () {
      final a = song().arrangement;
      final back = Arrangement.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, Object?>);
      expect(back, a);
      expect(back.comments.single.text, 'louder');
    });

    test('an arrangement without lanes writes no lane keys', () {
      expect(const Arrangement().toJson().keys, isNot(contains('chords')));
    });

    test('chord symbols', () {
      expect(parseChordSymbol('Am7'), (9, 'm7', -1));
      expect(parseChordSymbol('F#'), (6, '', -1));
      expect(parseChordSymbol('Bbmaj7'), (10, 'maj7', -1));
      expect(parseChordSymbol('C/E'), (0, '', 4));
      expect(parseChordSymbol('Dsus'), (2, 'sus4', -1));
      expect(parseChordSymbol('E-7'), (4, 'm7', -1));
      expect(parseChordSymbol('Gmin'), (7, 'm', -1));
      expect(parseChordSymbol('H7'), isNull);
      expect(parseChordSymbol('Cxyz'), isNull);
      const c = ChordEvent(id: 1, tick: 0, length: 1, root: 10, quality: 'maj7', bass: 2);
      expect(c.name(flats: true), 'Bbmaj7/D');
      expect(c.name(), 'A#maj7/D');
      expect(c.pitchClasses, [10, 2, 5, 9]);
      expect(keyName(3, true), 'Ebm');
      expect(keyName(4, true), 'Em');
      expect(keyName(2, false), 'D');
      expect(keyName(5, false), 'F');
      expect(keyName(10, false), 'Bb');
    });
  });
}
