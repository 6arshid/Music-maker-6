import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/clipboard.dart';
import 'package:edner_records_6/model/project.dart';

void main() {
  const bar = ppq * 4;

  group('repeatSpan', () {
    int span(int from, int to, {bool phrase = true}) =>
        repeatSpan(from, to, phrase: phrase, grid: stepTicks, beat: ppq, bar: bar);

    test('a single note is followed straight away, on the grid', () {
      expect(span(0, stepTicks, phrase: false), stepTicks);
      expect(span(0, stepTicks + 1, phrase: false), 2 * stepTicks);
      expect(span(100, 100 + 3 * stepTicks, phrase: false), 3 * stepTicks);
      expect(span(0, 0, phrase: false), stepTicks, reason: 'never stands still');
    });

    test('a phrase repeats in step with the music', () {
      expect(span(0, 3 * stepTicks), ppq, reason: 'three steps of a beat');
      expect(span(0, ppq), ppq);
      expect(span(0, 2 * ppq), 2 * ppq);
      expect(span(0, ppq + stepTicks), 2 * ppq);
      expect(span(0, 3 * ppq), 3 * ppq, reason: 'whole beats stay as they are');
      expect(span(0, 3 * ppq + stepTicks), bar);
      expect(span(0, bar + stepTicks), 2 * bar);
    });

    test('a short bar keeps the steps within it', () {
      // 3/8: a bar is 3 eighths; two quarter beats do not fit in there.
      const eighth = ppq ~/ 2;
      expect(
        repeatSpan(0, eighth + 60, phrase: true, grid: 60, beat: eighth, bar: 3 * eighth),
        2 * eighth,
        reason: 'two beats fit',
      );
      expect(repeatSpan(0, 2 * eighth + 60, phrase: true, grid: 60, beat: eighth, bar: 3 * eighth), 3 * eighth);
    });

    test('chords count as one thing, melodies as a phrase', () {
      int of(List<Note> n) => repeatSpanOf(n, grid: stepTicks, beat: ppq, bar: bar);
      const chord = [Note(start: 0, length: 3 * stepTicks, key: 60), Note(start: 0, length: 3 * stepTicks, key: 64)];
      expect(of(chord), 3 * stepTicks);
      expect(of([chord.first, const Note(start: stepTicks, key: 64)]), ppq);
      expect(of(const [Note(start: 5 * stepTicks, key: 60), Note(start: 4 * stepTicks, key: 62)]), ppq ~/ 2);
    });
  });

  group('placeNotes', () {
    const riff = [Note(start: 0, key: 60), Note(start: stepTicks, key: 64, velocity: 0.5)];
    List<(int, int)> at(List<Note> n) => [for (final x in n) (x.start, x.key)];

    test('notes go in where they were copied', () {
      final placed = placeNotes(const [], riff, span: ppq, limit: bar);
      expect(at(placed), [(0, 60), (stepTicks, 64)]);
      expect(placed.last.velocity, 0.5);
    });

    test('pasting again makes a chain, up to the end', () {
      var have = riff.toList();
      for (var i = 1; i <= 3; i++) {
        final placed = placeNotes(have, riff, span: ppq, limit: bar);
        expect(at(placed), [(i * ppq, 60), (i * ppq + stepTicks, 64)]);
        have = [...have, ...placed];
      }
      expect(
        placeNotes(have, riff, span: ppq, limit: bar),
        isEmpty,
        reason: 'no room left',
      );
    });

    test('only what is missing goes in', () {
      expect(at(placeNotes([riff.first], riff, span: ppq, limit: bar)), [(stepTicks, 64)]);
    });

    test('notes end at the end of the pattern', () {
      const long = [Note(start: 0, length: 2 * ppq, key: 60)];
      final placed = placeNotes(const [Note(start: 0, length: 10, key: 60)], long, span: 3 * ppq, limit: bar);
      expect((placed.single.start, placed.single.length), (3 * ppq, ppq));
    });

    test('nothing copied, nothing placed', () {
      expect(placeNotes(riff, const [], span: ppq, limit: bar), isEmpty);
    });
  });

  group('placeClips', () {
    Clip clip(int start, {int pattern = 1, int length = bar, int offset = 0}) => Clip(
      id: 0,
      trackId: 0,
      kind: ClipKind.pattern,
      start: start,
      length: length,
      offset: offset,
      patternId: pattern,
    );

    test('to their own place, or on to the next free one', () {
      expect(placeClips(const [], const [], [clip(0)], const [0], span: bar), 0);
      expect(placeClips([clip(0)], const [0], [clip(0)], const [0], span: bar), bar);
      expect(placeClips([clip(0), clip(bar)], const [0, 0], [clip(0)], const [0], span: bar), 2 * bar);
    });

    test('another row, pattern or part is another thing', () {
      expect(placeClips([clip(0)], const [1], [clip(0)], const [0], span: bar), 0);
      expect(placeClips([clip(0, pattern: 2)], const [0], [clip(0)], const [0], span: bar), 0);
      expect(placeClips([clip(0, offset: ppq)], const [0], [clip(0)], const [0], span: bar), 0);
    });

    test('from a chosen place on', () {
      expect(placeClips(const [], const [], [clip(0)], const [0], by: 3 * bar, span: bar), 3 * bar);
      expect(placeClips([clip(3 * bar)], const [0], [clip(0)], const [0], by: 3 * bar, span: bar), 4 * bar);
    });
  });
}
