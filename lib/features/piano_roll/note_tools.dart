import 'dart:math' as math;

import '../../model/project.dart';

/// Grid resolutions of the piano roll.
enum SnapMode {
  none(1),
  bar(ppq * 4),
  beat(ppq),
  halfBeat(ppq ~/ 2),
  step(stepTicks),
  halfStep(stepTicks ~/ 2),
  tripletBeat(ppq ~/ 3),
  tripletStep(stepTicks * 2 ~/ 3);

  const SnapMode(this.ticks);

  /// Grid size in ticks (bar assumes 4/4).
  final int ticks;
}

int snapFloor(int t, int grid) => grid <= 1 ? t : (t ~/ grid) * grid;
int snapRound(int t, int grid) => grid <= 1 ? t : ((t + grid ~/ 2) ~/ grid) * grid;

/// [notes], which are in order, with [added] in their places among them.
List<Note> insertNotes(List<Note> notes, Iterable<Note> added) {
  final more = sortNotes(added);
  var next = 0;
  final all = <Note>[];
  for (final n in notes) {
    while (next < more.length && compareNotes(more[next], n) < 0) {
      all.add(more[next++]);
    }
    all.add(n);
  }
  return all..addAll(more.skip(next));
}

/// Moves note starts to the grid; with [ends] also snaps lengths.
/// [strength] 0..1 moves part of the way (1 = hard quantize).
List<Note> quantize(Iterable<Note> notes, int grid, {bool ends = false, double strength = 1}) => [
  for (final n in notes)
    () {
      final target = snapRound(n.start, grid);
      final start = (n.start + (target - n.start) * strength).round();
      var length = n.length;
      if (ends) length = math.max(grid, snapRound(n.length, grid));
      return n.copyWith(start: math.max(0, start), length: length);
    }(),
];

/// Random timing (± [timing] ticks) and velocity (± [velocity]) offsets.
List<Note> humanize(Iterable<Note> notes, {int timing = 20, double velocity = 0.1, int seed = 6}) {
  final r = math.Random(seed);
  return [
    for (final n in notes)
      n.copyWith(
        start: math.max(0, n.start + (timing == 0 ? 0 : r.nextInt(timing * 2 + 1) - timing)),
        velocity: (n.velocity + (r.nextDouble() * 2 - 1) * velocity).clamp(0.05, 1.0),
      ),
  ];
}

/// Groups notes that start together (chords).
Map<int, List<Note>> chords(Iterable<Note> notes) {
  final m = <int, List<Note>>{};
  for (final n in notes) {
    (m[n.start] ??= []).add(n);
  }
  for (final g in m.values) {
    g.sort((a, b) => a.key.compareTo(b.key));
  }
  return m;
}

/// Spreads chord notes in time, lowest first ([down]: highest first),
/// keeping their ends so the chord still releases together.
List<Note> strum(Iterable<Note> notes, {int spread = 40, bool down = false}) => [
  for (final g in chords(notes).values)
    for (var i = 0; i < g.length; i++)
      () {
        final n = down ? g[g.length - 1 - i] : g[i];
        final d = math.min(i * spread, n.length - 1);
        return n.copyWith(start: n.start + d, length: n.length - d);
      }(),
];

enum ArpPattern { up, down, upDown, random }

/// Replaces each chord with its notes played one after another every
/// [rate] ticks for the chord's length. [gate] is the note length as a
/// fraction of the rate.
List<Note> arpeggiate(
  Iterable<Note> notes, {
  int rate = stepTicks,
  ArpPattern pattern = ArpPattern.up,
  double gate = 0.9,
}) {
  final out = <Note>[];
  final r = math.Random(7);
  for (final g in chords(notes).values) {
    final len = g.map((n) => n.length).reduce(math.max);
    var order = [...g];
    if (pattern == ArpPattern.down) order = order.reversed.toList();
    if (pattern == ArpPattern.upDown && g.length > 2) order = [...g, ...g.reversed.skip(1).take(g.length - 2)];
    final count = math.max(1, len ~/ rate);
    for (var i = 0; i < count; i++) {
      final src = pattern == ArpPattern.random ? g[r.nextInt(g.length)] : order[i % order.length];
      out.add(src.copyWith(start: g.first.start + i * rate, length: math.max(1, (rate * gate).round())));
    }
  }
  return out;
}

/// Extends every note to the start of the next note (chords move as one).
List<Note> legato(Iterable<Note> notes) {
  final sorted = sortNotes(notes);
  final starts = {for (final n in sorted) n.start}.toList()..sort();
  return [
    for (final n in sorted)
      () {
        final next = starts.firstWhere((s) => s > n.start, orElse: () => -1);
        return next < 0 ? n : n.copyWith(length: next - n.start);
      }(),
  ];
}

List<Note> transpose(Iterable<Note> notes, int semitones) => [
  for (final n in notes) n.copyWith(key: (n.key + semitones).clamp(0, 127)),
];

enum ChordType {
  major([0, 4, 7]),
  minor([0, 3, 7]),
  diminished([0, 3, 6]),
  augmented([0, 4, 8]),
  sus2([0, 2, 7]),
  sus4([0, 5, 7]),
  major7([0, 4, 7, 11]),
  minor7([0, 3, 7, 10]),
  dominant7([0, 4, 7, 10]),
  add9([0, 4, 7, 14]),
  minor9([0, 3, 7, 10, 14]),
  power([0, 7, 12]);

  const ChordType(this.intervals);
  final List<int> intervals;

  String get symbol => switch (this) {
    major => 'maj',
    minor => 'min',
    diminished => 'dim',
    augmented => 'aug',
    sus2 => 'sus2',
    sus4 => 'sus4',
    major7 => 'maj7',
    minor7 => 'min7',
    dominant7 => '7',
    add9 => 'add9',
    minor9 => 'min9',
    power => '5',
  };
}

List<int> chordKeys(int root, ChordType type) => [
  for (final i in type.intervals)
    if (root + i <= 127) root + i,
];

enum ScaleType {
  chromatic([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]),
  major([0, 2, 4, 5, 7, 9, 11]),
  minor([0, 2, 3, 5, 7, 8, 10]),
  harmonicMinor([0, 2, 3, 5, 7, 8, 11]),
  dorian([0, 2, 3, 5, 7, 9, 10]),
  phrygian([0, 1, 3, 5, 7, 8, 10]),
  lydian([0, 2, 4, 6, 7, 9, 11]),
  mixolydian([0, 2, 4, 5, 7, 9, 10]),
  majorPentatonic([0, 2, 4, 7, 9]),
  minorPentatonic([0, 3, 5, 7, 10]),
  blues([0, 3, 5, 6, 7, 10]);

  const ScaleType(this.intervals);
  final List<int> intervals;

  bool contains(int key, int root) => intervals.contains((key - root) % 12);
}

const List<String> noteNames = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];

bool isBlackKey(int key) => const [1, 3, 6, 8, 10].contains(key % 12);
