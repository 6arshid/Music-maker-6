import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/features/piano_roll/note_tools.dart';
import 'package:edner_records_6/model/project.dart';

void main() {
  test('quantize snaps starts (and optionally lengths), with strength', () {
    final notes = [const Note(start: 250, length: 100), const Note(start: 470, length: 300)];
    expect(quantize(notes, 240).map((n) => n.start), [240, 480]);
    expect(quantize(notes, 240, ends: true).map((n) => n.length), [240, 240]);
    expect(quantize(notes, 240, strength: 0.5).map((n) => n.start), [245, 475]);
  });

  test('humanize stays within its bounds and is repeatable', () {
    final notes = List.generate(50, (i) => Note(start: 1000 + i * 240));
    final a = humanize(notes, timing: 10, velocity: 0.1);
    expect(a, humanize(notes, timing: 10, velocity: 0.1));
    for (var i = 0; i < notes.length; i++) {
      expect((a[i].start - notes[i].start).abs(), lessThanOrEqualTo(10));
      expect((a[i].velocity - notes[i].velocity).abs(), lessThanOrEqualTo(0.1 + 1e-9));
    }
  });

  test('strum spreads a chord but keeps it ending together', () {
    final chord = [for (final k in chordKeys(60, ChordType.major)) Note(start: 0, length: 960, key: k)];
    final up = strum(chord, spread: 30);
    expect({for (final n in up) n.key: n.start}, {60: 0, 64: 30, 67: 60});
    expect(up.every((n) => n.end == 960), isTrue);
    final down = strum(chord, spread: 30, down: true);
    expect({for (final n in down) n.key: n.start}, {67: 0, 64: 30, 60: 60});
  });

  test('arpeggiate turns a held chord into a sequence', () {
    final chord = [
      for (final k in [60, 64, 67]) Note(start: 960, length: 960, key: k),
    ];
    final up = arpeggiate(chord, rate: 240);
    expect(up.map((n) => n.key), [60, 64, 67, 60]);
    expect(up.map((n) => n.start), [960, 1200, 1440, 1680]);
    expect(arpeggiate(chord, rate: 240, pattern: ArpPattern.down).map((n) => n.key), [67, 64, 60, 67]);
    expect(arpeggiate(chord, rate: 240, pattern: ArpPattern.upDown).map((n) => n.key), [60, 64, 67, 64]);
  });

  test('legato extends notes to the next start', () {
    final notes = [
      const Note(start: 0, length: 60),
      const Note(start: 480, length: 60),
      const Note(start: 960, length: 60),
    ];
    expect(legato(notes).map((n) => n.length), [480, 480, 60]);
  });

  test('chords and scales', () {
    expect(chordKeys(57, ChordType.minor7), [57, 60, 64, 67]);
    expect(chordKeys(126, ChordType.major), [126], reason: 'keys above 127 are dropped');
    expect(ScaleType.major.contains(64, 0), isTrue);
    expect(ScaleType.major.contains(63, 0), isFalse);
    expect(ScaleType.minor.contains(63, 0), isTrue);
    expect(ScaleType.minorPentatonic.contains(69 + 3, 9), isTrue);
    expect(transpose([const Note(start: 0, key: 120)], 12).single.key, 127);
    expect(snapFloor(479, 240), 240);
    expect(snapRound(361, 240), 480);
  });
}
