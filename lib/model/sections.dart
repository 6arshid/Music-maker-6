import 'dart:math' as math;

import 'arrange_tools.dart';
import 'project.dart';

/// Sections of a song (verse, chorus, …) and moving or copying a whole
/// section with everything in it: clips on every track, automation,
/// markers, chords, lyrics and comments. Pure functions on [Project].
///
/// A section starts at a marker and lasts until the next marker, or the
/// end of the song for the last one.

/// A section: the marker that names it and its range in ticks.
typedef Section = ({Marker marker, int start, int end});

/// The sections of [a]. [songEnd] closes the last one; a last marker at
/// or after the song end gets one bar ([barTicks]).
List<Section> sectionsOf(Arrangement a, {required int barTicks}) {
  final songEnd = a.end;
  final ms = a.markers;
  return [
    for (var i = 0; i < ms.length; i++)
      (
        marker: ms[i],
        start: ms[i].tick,
        end: i + 1 < ms.length
            ? math.max(ms[i + 1].tick, ms[i].tick + 1)
            : math.max(_ceil(songEnd, barTicks), ms[i].tick + barTicks),
      ),
  ].where((s) => s.end > s.start).toList();
}

int _ceil(int v, int step) => step <= 0 ? v : ((v + step - 1) ~/ step) * step;

/// The section [tick] is in.
Section? sectionAt(Arrangement a, int tick, {required int barTicks}) {
  for (final s in sectionsOf(a, barTicks: barTicks)) {
    if (tick >= s.start && tick < s.end) return s;
  }
  return null;
}

/// What a range holds, with ticks relative to its start.
class _Pieces {
  final clips = <Clip>[];
  final markers = <Marker>[];
  final chords = <ChordEvent>[];
  final lyrics = <LyricLine>[];
  final comments = <TimelineComment>[];
}

class SectionEdit {
  SectionEdit(this.project, {required this.tempo}) : _next = project.nextId;

  Project project;
  final double tempo;
  int _next;

  Arrangement get _a => project.arrangement;

  int _patternLength(Clip c) => c.isPattern ? project.patternById(c.patternId)?.lengthTicks ?? 0 : 0;

  /// Cuts every clip that crosses [tick] in two.
  void _cutAt(int tick) {
    final out = <Clip>[];
    for (final c in _a.clips) {
      if (c.start < tick && c.end > tick) {
        final parts = splitClip(c, tick, newId: _next, tempo: tempo, patternLength: _patternLength(c));
        if (parts != null) {
          _next++;
          out
            ..add(parts.$1)
            ..add(parts.$2);
          continue;
        }
      }
      out.add(c);
    }
    _set(_a.withClips(out));
  }

  void _set(Arrangement a) => project = project.copyWith(arrangement: a, nextId: _next);

  _Pieces _extract(int start, int end) {
    _cutAt(start);
    _cutAt(end);
    final p = _Pieces();
    final a = _a;
    for (final c in a.clips) {
      if (c.start >= start && c.end <= end) p.clips.add(c.copyWith(start: c.start - start));
    }
    for (final m in a.markers) {
      if (m.tick >= start && m.tick < end) p.markers.add(m.copyWith(tick: m.tick - start));
    }
    for (final c in a.chords) {
      if (c.tick >= start && c.tick < end) {
        p.chords.add(c.copyWith(tick: c.tick - start, length: math.min(c.length, end - c.tick)));
      }
    }
    for (final c in a.lyrics) {
      if (c.tick >= start && c.tick < end) {
        p.lyrics.add(c.copyWith(tick: c.tick - start, length: math.min(c.length, end - c.tick)));
      }
    }
    for (final c in a.comments) {
      if (c.tick >= start && c.tick < end) p.comments.add(c.copyWith(tick: c.tick - start));
    }
    return p;
  }

  /// Shifts everything at or after [at] by [by] ticks (clips crossing
  /// [at] are cut first).
  void _shift(int at, int by) {
    _cutAt(at);
    final a = _a;
    int move(int t) => t >= at ? t + by : t;
    _set(
      a
          .withClips([for (final c in a.clips) c.start >= at ? c.copyWith(start: c.start + by) : c])
          .withMarkers([for (final m in a.markers) m.copyWith(tick: move(m.tick))])
          .withChords([for (final c in a.chords) c.copyWith(tick: move(c.tick))])
          .withLyrics([for (final c in a.lyrics) c.copyWith(tick: move(c.tick))])
          .withComments([for (final c in a.comments) c.copyWith(tick: move(c.tick))])
          .copyWith(
            loopStart: a.hasLoopRange ? move(a.loopStart) : a.loopStart,
            loopEnd: a.hasLoopRange ? move(a.loopEnd) : a.loopEnd,
          ),
    );
  }

  /// Removes [start, end) and closes the gap.
  void _remove(int start, int end) {
    _cutAt(start);
    _cutAt(end);
    final a = _a;
    final len = end - start;
    bool inside(int t) => t >= start && t < end;
    int move(int t) => t >= end ? t - len : t;
    _set(
      a
          .withClips([
            for (final c in a.clips)
              if (!(c.start >= start && c.end <= end)) c.start >= end ? c.copyWith(start: c.start - len) : c,
          ])
          .withMarkers([
            for (final m in a.markers)
              if (!inside(m.tick)) m.copyWith(tick: move(m.tick)),
          ])
          .withChords([
            for (final c in a.chords)
              if (!inside(c.tick))
                c.copyWith(tick: move(c.tick), length: c.end > start && c.tick < start ? start - c.tick : c.length),
          ])
          .withLyrics([
            for (final c in a.lyrics)
              if (!inside(c.tick)) c.copyWith(tick: move(c.tick)),
          ])
          .withComments([
            for (final c in a.comments)
              if (!inside(c.tick)) c.copyWith(tick: move(c.tick)),
          ])
          .copyWith(
            loopStart: a.hasLoopRange ? _clampOut(a.loopStart, start, end) : a.loopStart,
            loopEnd: a.hasLoopRange ? _clampOut(a.loopEnd, start, end) : a.loopEnd,
          ),
    );
    if (_a.loopEnd <= _a.loopStart) _set(_a.copyWith(loopStart: 0, loopEnd: 0));
  }

  static int _clampOut(int t, int start, int end) => t >= end ? t - (end - start) : (t > start ? start : t);

  /// Puts [p] at [at]. A move keeps the ids (open editors and the
  /// selection follow); a copy gets new ones.
  void _paste(_Pieces p, int at, {bool keepIds = false}) {
    final a = _a;
    int id(int old) => keepIds ? old : _next++;
    _set(
      a
          .withClips([...a.clips, for (final c in p.clips) c.copyWith(id: id(c.id), start: c.start + at)])
          .withMarkers([...a.markers, for (final m in p.markers) Marker(id: id(m.id), tick: m.tick + at, name: m.name)])
          .withChords([...a.chords, for (final c in p.chords) c.copyWith(id: id(c.id), tick: c.tick + at)])
          .withLyrics([...a.lyrics, for (final c in p.lyrics) c.copyWith(id: id(c.id), tick: c.tick + at)])
          .withComments([...a.comments, for (final c in p.comments) c.copyWith(id: id(c.id), tick: c.tick + at)]),
    );
  }

  /// Puts a copy of [start, end) at [at], moving what follows later.
  void copyTo(int start, int end, int at) {
    if (end <= start) return;
    final pieces = _extract(start, end);
    _shift(at, end - start);
    _paste(pieces, at);
  }

  /// Moves [start, end) to [at] (a position in the song as it is now).
  void moveTo(int start, int end, int at) {
    if (end <= start || (at >= start && at <= end)) return;
    final pieces = _extract(start, end);
    _remove(start, end);
    final dest = at > end ? at - (end - start) : at;
    _shift(dest, end - start);
    _paste(pieces, dest, keepIds: true);
  }

  /// Removes [start, end) and closes the gap.
  void delete(int start, int end) {
    if (end <= start) return;
    _remove(start, end);
  }
}

/// A copy of the section right after it.
Project duplicateSection(Project p, Section s, {required double tempo}) =>
    (SectionEdit(p, tempo: tempo)..copyTo(s.start, s.end, s.end)).project;

/// A copy of the section at [at].
Project copySection(Project p, Section s, int at, {required double tempo}) =>
    (SectionEdit(p, tempo: tempo)..copyTo(s.start, s.end, at)).project;

/// The section moved to [at].
Project moveSection(Project p, Section s, int at, {required double tempo}) =>
    (SectionEdit(p, tempo: tempo)..moveTo(s.start, s.end, at)).project;

/// The song without the section.
Project deleteSection(Project p, Section s, {required double tempo}) =>
    (SectionEdit(p, tempo: tempo)..delete(s.start, s.end)).project;
