import 'dart:math' as math;

import 'part_maker.dart' show PartNotes;
import 'project.dart';

/// A chord heard in audio, seconds into the source file.
typedef HeardChord = ({double start, double end, int root, int quality});

/// A note heard in audio, seconds into the source file.
typedef HeardNote = ({double start, double length, int key, double velocity});

/// Chord quality codes of the analysis, as chord-track qualities.
String? chordQualityOf(int code) => switch (code) {
  1 => '',
  2 => 'm',
  3 => '7',
  4 => 'maj7',
  5 => 'm7',
  6 => 'dim',
  7 => 'sus4',
  _ => null,
};

/// The song tick where source second [sec] of audio clip [c] plays.
double tickOfSource(Clip c, double sec, double tempo) => c.start + c.ticksFor(sec - c.sourceOffset, tempo);

/// The chords of [heard] where clip [c] plays them, cut to the clip and
/// with repeats merged.
List<ChordEvent> chordsOnTimeline(Clip c, List<HeardChord> heard, double tempo) {
  final out = <ChordEvent>[];
  for (final h in heard) {
    final q = chordQualityOf(h.quality);
    if (q == null) continue;
    final a = math.max(c.start, tickOfSource(c, h.start, tempo).round());
    final b = math.min(c.end, tickOfSource(c, h.end, tempo).round());
    if (b - a < ppq ~/ 4) continue;
    final last = out.lastOrNull;
    if (last != null && last.root == h.root % 12 && last.quality == q && a - last.end <= ppq ~/ 2) {
      out[out.length - 1] = last.copyWith(length: b - last.tick);
      continue;
    }
    out.add(ChordEvent(id: 0, tick: a, length: b - a, root: h.root % 12, quality: q));
  }
  return out;
}

/// Engine drum sound for a General MIDI drum key.
String drumLaneOf(int key) => switch (key) {
  35 || 36 => 'kick',
  37 => 'rim',
  38 || 40 => 'snare',
  39 => 'clap',
  42 || 44 => 'hat_closed',
  46 => 'hat_open',
  41 || 43 || 45 => 'tom_low',
  47 || 48 => 'tom_mid',
  50 => 'tom_high',
  49 || 52 || 55 || 57 || 51 || 53 || 59 => 'crash',
  56 => 'cowbell',
  _ => 'shaker',
};

/// [heard] notes as a part starting at clip [c]: one lane ('') for pitched
/// notes, a lane per drum sound for [drums]. Its length is the clip's,
/// rounded up to whole bars.
PartNotes notesOnTimeline(Clip c, List<HeardNote> heard, double tempo, {required bool drums, required int barTicks}) {
  final length = (c.length + barTicks - 1) ~/ barTicks * barTicks;
  final lanes = <String, List<Note>>{};
  for (final h in heard) {
    final start = (tickOfSource(c, h.start, tempo) - c.start).round();
    if (start < 0 || start >= c.length) continue;
    final end = (tickOfSource(c, h.start + h.length, tempo) - c.start).round();
    final lane = drums ? drumLaneOf(h.key) : '';
    (lanes[lane] ??= []).add(
      Note(
        start: start,
        length: drums ? stepTicks : math.max(60, math.min(end, length) - start),
        key: drums ? defaultStepKey : h.key.clamp(0, 127),
        velocity: h.velocity.clamp(0.05, 1.0),
      ),
    );
  }
  for (final l in lanes.values) {
    l.sort((a, b) => a.start.compareTo(b.start));
  }
  return PartNotes({for (final e in lanes.entries) e.key: List.unmodifiable(e.value)}, length);
}

/// [p] with a track per stem after the track of [clipId], each holding a
/// copy of the clip that plays the stem ([stems]: name → loaded sample
/// id); the clip itself is muted. Returns the new project and track ids.
(Project, List<int>) withStems(Project p, int clipId, List<(String name, String sampleId)> stems) {
  final a = p.arrangement;
  final clip = a.clips.firstWhere((c) => c.id == clipId);
  final at = a.indexOfTrack(clip.trackId);
  final source = a.tracks[at];
  var next = p.nextId;
  final tracks = <Track>[];
  final clips = <Clip>[];
  for (final (i, (name, sample)) in stems.indexed) {
    final t = Track(id: next++, name: name, color: (source.color + i + 1) % 8, insert: source.insert);
    tracks.add(t);
    clips.add(clip.copyWith(id: next++, trackId: t.id, sampleId: sample, name: name, muted: false));
  }
  final list = [...a.tracks]..insertAll(at + 1, tracks);
  final project = p.copyWith(
    arrangement: a.copyWith(tracks: List.unmodifiable(list)).withClips([
      for (final c in a.clips) c.id == clipId ? c.copyWith(muted: true) : c,
      ...clips,
    ]),
    nextId: next,
  );
  return (project, [for (final t in tracks) t.id]);
}
