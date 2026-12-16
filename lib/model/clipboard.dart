import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'project.dart';

/// What Cut and Copy keep until the next time. It is not part of the
/// project, and no system clipboard is involved.
@immutable
sealed class Copied {
  const Copied();
}

/// Notes of one pattern, a list per channel they were copied from (the
/// piano roll copies from one channel, the Channel Rack from those that
/// are selected).
class CopiedNotes extends Copied {
  const CopiedNotes(this.parts);

  final List<List<Note>> parts;

  int get count => parts.fold(0, (n, p) => n + p.length);
}

/// Playlist clips and the rows they were on. They refer to patterns and
/// sounds of their project, so they only go back into the same one.
class CopiedClips extends Copied {
  const CopiedClips(this.clips, this.rows, {required this.generation});

  final List<Clip> clips;
  final List<int> rows;

  /// [ProjectNotifier.generation] of the project they come from.
  final int generation;
}

/// How far a repeat of what lies in [from, to) moves on.
///
/// A single note or chord is followed straight away, on the next [grid]
/// line. A [phrase] (notes that start at different times) repeats in step
/// with the music: after a quarter, a half, a whole or two beats if it fits
/// in there, else after whole bars, so that its rest at the end is kept.
int repeatSpan(int from, int to, {required bool phrase, required int grid, required int beat, required int bar}) {
  final g = math.max(1, grid);
  final exact = ((math.max(1, to - from) + g - 1) ~/ g) * g;
  if (!phrase || exact % beat == 0) return exact;
  for (final unit in [beat ~/ 4, beat ~/ 2, beat, beat * 2]) {
    if (exact <= unit && unit <= bar) return unit;
  }
  return ((exact + bar - 1) ~/ bar) * bar;
}

/// [repeatSpan] of [notes].
int repeatSpanOf(Iterable<Note> notes, {required int grid, required int beat, required int bar}) {
  var from = notes.first.start;
  var to = notes.first.end;
  var phrase = false;
  for (final n in notes) {
    phrase = phrase || n.start != notes.first.start;
    from = math.min(from, n.start);
    to = math.max(to, n.end);
  }
  return repeatSpan(from, to, phrase: phrase, grid: grid, beat: beat, bar: bar);
}

/// [copied] as they go in next to the notes [have]: at their own place, or,
/// where all of them are already there, as many [span]s further on as it
/// takes. Pasting again and again makes a chain. Notes that are there
/// already, and notes past [limit], are left out: empty = no room.
List<Note> placeNotes(List<Note> have, List<Note> copied, {required int span, required int limit}) {
  if (copied.isEmpty) return const [];
  final there = {for (final n in have) (n.start, n.key)};
  var by = 0;
  while (copied.every((n) => there.contains((n.start + by, n.key)))) {
    by += math.max(1, span);
  }
  return [
    for (final n in copied)
      if (n.start + by < limit && !there.contains((n.start + by, n.key)))
        n.copyWith(start: n.start + by, length: math.min(n.length, limit - n.start - by)),
  ];
}

/// What makes two clips the same thing at another time.
(int, ClipKind, int, String?, String?, int, double) _content(Clip c) =>
    (c.length, c.kind, c.isPattern ? c.patternId : 0, c.sampleId, c.target, c.offset, c.sourceOffset);

/// The ticks by which [copied] clips (on [rows]) move to go in among
/// [have] (with the rows [haveRows]): [by], or, where all of them are
/// already there, as many [span]s more as it takes.
int placeClips(
  List<Clip> have,
  List<int> haveRows,
  List<Clip> copied,
  List<int> rows, {
  int by = 0,
  required int span,
}) {
  final there = {for (var i = 0; i < have.length; i++) (have[i].start, haveRows[i], _content(have[i]))};
  var d = by;
  while ([for (var i = 0; i < copied.length; i++) (copied[i].start + d, rows[i], _content(copied[i]))]
      .every(there.contains)) {
    d += math.max(1, span);
  }
  return d;
}
