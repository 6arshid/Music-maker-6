import 'dart:math' as math;

import 'arrange_tools.dart';
import 'part_maker.dart';
import 'project.dart';

/// Where a generated part went.
typedef PlacedPart = ({Project project, List<int> patternIds, Map<String, int> channels, int trackId});

/// Puts [notes] into [p] at [start] as one or more patterns (32 bars at
/// most each) on a playlist track:
/// * lanes play on [channels] (lane → channel id) when given, else on new
///   channels made by [newChannel];
/// * with [trackId] the clips there in the range are cut away first
///   (regenerating a section), else the part gets a new track [trackName];
/// * [chords] fill the chord track when it is empty.
PlacedPart placePart(
  Project p,
  PartNotes notes, {
  required int start,
  required int barTicks,
  required double tempo,
  required String patternName,
  required String trackName,
  required Channel Function(String lane, int id, int color) newChannel,
  Map<String, int> channels = const {},
  int? trackId,
  List<ChordEvent> chords = const [],
}) {
  var next = p.nextId;
  var project = p;
  final ids = <String, int>{...channels};
  final list = [...p.channels];
  for (final lane in notes.lanes.keys) {
    if (ids.containsKey(lane) && p.channelById(ids[lane]!) != null) continue;
    final id = next++;
    list.add(newChannel(lane, id, list.length % 8));
    ids[lane] = id;
  }
  project = project.copyWith(channels: List.unmodifiable(list));

  // Patterns of whole bars, at most the longest a pattern can be.
  final maxTicks = math.max(barTicks, (maxPatternSteps * stepTicks) ~/ barTicks * barTicks);
  final patterns = [...project.patterns];
  final made = <(Pattern, int)>[];
  final total = notes.lengthTicks;
  var part = 0;
  for (var off = 0; off < total; off += maxTicks) {
    final len = math.min(maxTicks, total - off);
    final pat = Pattern(
      id: next++,
      name: total > maxTicks ? '$patternName ${++part}' : patternName,
      steps: (len / stepTicks).ceil().clamp(1, maxPatternSteps),
      notes: Map.unmodifiable({
        for (final e in notes.lanes.entries)
          ids[e.key]!: List<Note>.unmodifiable([
            for (final n in e.value)
              if (n.start >= off && n.start < off + len) n.copyWith(start: n.start - off),
          ]),
      }),
    );
    patterns.add(pat);
    made.add((pat, off));
  }
  project = project.copyWith(patterns: List.unmodifiable(patterns));

  var a = project.arrangement;
  int track;
  if (trackId != null && a.trackById(trackId) != null) {
    track = trackId;
    // Cut the clips of the track at the range edges and drop what is inside.
    final end = start + total;
    final out = <Clip>[];
    for (final c in a.clips) {
      if (c.trackId != track || c.end <= start || c.start >= end) {
        out.add(c);
        continue;
      }
      final patLen = c.isPattern ? project.patternById(c.patternId)?.lengthTicks ?? 0 : 0;
      if (c.start < start) {
        final parts = splitClip(c, start, newId: next++, tempo: tempo, patternLength: patLen);
        if (parts != null) out.add(parts.$1);
      }
      if (c.end > end) {
        final parts = splitClip(c, end, newId: next++, tempo: tempo, patternLength: patLen);
        if (parts != null) out.add(parts.$2);
      }
    }
    a = a.withClips(out);
  } else {
    track = next++;
    a = a.copyWith(
      tracks: List.unmodifiable([...a.tracks, Track(id: track, name: trackName, color: a.tracks.length % 8)]),
    );
  }
  a = a.withClips([
    ...a.clips,
    for (final (pat, off) in made)
      Clip(
        id: next++,
        trackId: track,
        kind: ClipKind.pattern,
        start: start + off,
        length: math.min(maxTicks, total - off),
        patternId: pat.id,
        name: pat.name,
      ),
  ]);
  if (a.chords.isEmpty && chords.isNotEmpty) {
    a = a.withChords([for (final c in chords) c.copyWith(id: next++)]);
  }
  project = project.copyWith(arrangement: a, nextId: next);
  return (project: project, patternIds: [for (final (pat, _) in made) pat.id], channels: ids, trackId: track);
}
