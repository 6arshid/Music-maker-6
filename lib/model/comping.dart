import 'dart:math' as math;

import 'arrange_tools.dart';
import 'project.dart';

/// Take lanes and comping on one track.
///
/// Recording over a part of a track keeps the earlier audio as muted clips
/// on the same track (see `withRecordedTakes`). Every recording, or loop
/// pass, is a *take*: clips of the same file that line up with the same
/// moment of it belong to the same take, even after cuts. Comping picks,
/// for each stretch of time, the take that is heard: its clips there are
/// unmuted, the others muted. Everything stays ordinary clips, so the
/// engine, saving and undo need nothing new.

/// A take: its key, a name, and its clips on the track (by start).
typedef Take = ({String key, String name, List<Clip> clips});

/// The moment of the source file that the clip's start lines up with, in
/// seconds of the source before tick 0: equal for parts of one take.
double _alignment(Clip c, double tempo) => c.sourceOffset - c.sourceSeconds(c.start, tempo);

/// The take [c] belongs to.
String takeKey(Clip c, double tempo) => '${c.sampleId}@${(_alignment(c, tempo) * 1000).round()}';

/// The takes of [trackId], first recorded first (by the name's order and
/// then by where they begin).
List<Take> takesOf(Project p, int trackId, {required double tempo}) {
  final by = <String, List<Clip>>{};
  for (final c in p.arrangement.clips) {
    if (c.trackId != trackId || !c.isAudio || c.sampleId == null) continue;
    (by[takeKey(c, tempo)] ??= []).add(c);
  }
  final out = [
    for (final e in by.entries) (key: e.key, name: e.value.first.name, clips: List<Clip>.unmodifiable(e.value..sort((a, b) => a.start - b.start))),
  ];
  // Take names hold a running number: sort them as numbers.
  int number(String s) => int.tryParse(RegExp(r'(\d+)(?!.*\d)').firstMatch(s)?.group(1) ?? '') ?? 0;
  out.sort((a, b) {
    final n = number(a.name).compareTo(number(b.name));
    return n != 0 ? n : a.clips.first.start.compareTo(b.clips.first.start);
  });
  return out;
}

/// The take heard at [tick] on [trackId], if any.
String? heardAt(Project p, int trackId, int tick, {required double tempo}) {
  for (final c in p.arrangement.clips) {
    if (c.trackId == trackId && c.isAudio && !c.muted && c.start <= tick && tick < c.end) return takeKey(c, tempo);
  }
  return null;
}

/// Makes take [key] the one heard in [from, to) on [trackId]. Where the
/// take has no clip in that range but its file does have sound, a clip is
/// made from it ([secondsOfSample] tells how long a file is; null when not
/// known, then only existing clips are used). Returns [p] itself when
/// nothing changes.
Project compRange(
  Project p,
  int trackId,
  String key,
  int from,
  int to, {
  required double tempo,
  double? Function(String sampleId)? secondsOfSample,
}) {
  if (to - from < minClipTicks) return p;
  final a = p.arrangement;
  var next = p.nextId;
  final takes = takesOf(p, trackId, tempo: tempo);
  final take = takes.where((t) => t.key == key).firstOrNull;
  if (take == null) return p;

  // Cut every clip of the track at the range's edges.
  final cut = <Clip>[];
  for (final c in a.clips) {
    if (c.trackId != trackId || !c.isAudio) {
      cut.add(c);
      continue;
    }
    var rest = c;
    for (final edge in [from, to]) {
      if (rest.start < edge && rest.end > edge) {
        final parts = splitClip(rest, edge, newId: next, tempo: tempo);
        if (parts != null) {
          next++;
          cut.add(parts.$1);
          rest = parts.$2;
        }
      }
    }
    cut.add(rest);
  }

  // Fill the holes of the take inside the range from its file.
  final template = take.clips.first;
  final mine = [
    for (final c in cut)
      if (c.trackId == trackId && c.isAudio && takeKey(c, tempo) == key && c.end > from && c.start < to) c,
  ]..sort((x, y) => x.start - y.start);
  final made = <Clip>[];
  final total = secondsOfSample?.call(template.sampleId!);
  if (total != null) {
    final align = _alignment(template, tempo);
    // Where the file's sound lies on the timeline.
    final fileStart = template.ticksFor(-align, tempo).round();
    final fileEnd = template.ticksFor(total - align, tempo).round();
    var at = math.max(from, fileStart);
    for (final c in [...mine, null]) {
      final holeEnd = math.min(c?.start ?? to, math.min(to, fileEnd));
      if (holeEnd - at >= minClipTicks) {
        made.add(
          template.copyWith(
            id: next++,
            start: at,
            length: holeEnd - at,
            sourceOffset: math.max(0.0, template.sourceSeconds(at, tempo) + align),
            fadeIn: 0,
            fadeOut: 0,
            muted: false,
          ),
        );
      }
      if (c != null) at = math.max(at, c.end);
    }
  }

  var changed = made.isNotEmpty || next != p.nextId;
  final out = <Clip>[
    for (final c in cut)
      if (c.trackId == trackId && c.isAudio && c.start >= from && c.end <= to)
        () {
          final muted = takeKey(c, tempo) != key;
          if (muted != c.muted) changed = true;
          return muted == c.muted ? c : c.copyWith(muted: muted);
        }()
      else
        c,
    ...made,
  ];
  if (!changed) return p;
  return p.copyWith(arrangement: a.withClips(out), nextId: next);
}

/// Joins neighbouring clips of the same take that meet exactly and are
/// both heard or both muted: cleans up after many swipes.
Project tidyTakes(Project p, int trackId, {required double tempo}) {
  final a = p.arrangement;
  final mine = [
    for (final c in a.clips)
      if (c.trackId == trackId && c.isAudio) c,
  ]..sort((x, y) => x.start - y.start);
  final gone = <int>{};
  final grown = <int, Clip>{};
  for (var i = 0; i < mine.length; i++) {
    var c = grown[mine[i].id] ?? mine[i];
    if (gone.contains(c.id)) continue;
    for (var j = i + 1; j < mine.length; j++) {
      final d = mine[j];
      if (d.start > c.end) break;
      if (gone.contains(d.id)) continue;
      if (d.start == c.end &&
          d.muted == c.muted &&
          takeKey(d, tempo) == takeKey(c, tempo) &&
          d.gainDb == c.gainDb &&
          d.fadeIn == 0 &&
          c.fadeOut == 0) {
        c = c.copyWith(length: c.length + d.length, fadeOut: d.fadeOut);
        gone.add(d.id);
      }
    }
    grown[c.id] = c;
  }
  if (gone.isEmpty) return p;
  return p.copyWith(
    arrangement: a.withClips([
      for (final c in a.clips)
        if (!gone.contains(c.id)) grown[c.id] ?? c,
    ]),
  );
}
