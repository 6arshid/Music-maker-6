import 'dart:math' as math;

import 'arrangement.dart';

/// Editing operations on playlist clips. Pure functions: the project
/// notifier and the playlist editor build on them.

/// Shortest clip, in ticks.
const int minClipTicks = 30;

/// Moves the clip's left edge to [newStart] while its content stays where
/// it is on the timeline (trim / un-trim). [patternLength] is the length
/// of a pattern clip's pattern; [tempo] converts audio offsets.
Clip trimStart(Clip c, int newStart, {required double tempo, int patternLength = 0}) {
  // The content cannot start before the beginning of its source.
  final earliest = c.isAudio
      ? c.start - c.ticksFor(c.sourceOffset, tempo).floor()
      : (patternLength > 0 ? -1 << 40 : c.start - c.offset);
  final start = math.min(math.max(newStart, math.max(0, earliest)), c.end - minClipTicks);
  final d = start - c.start;
  if (d == 0) return c;
  if (c.isAudio) {
    final offset = math.max(0.0, c.sourceOffset + c.sourceSeconds(d, tempo));
    return c.copyWith(
      start: start,
      length: c.length - d,
      sourceOffset: offset,
      fadeIn: math.min(c.fadeIn, c.length - d),
    );
  }
  var offset = c.offset + d;
  if (patternLength > 0) offset %= patternLength;
  return c.copyWith(start: start, length: c.length - d, offset: math.max(0, offset));
}

/// Sets the clip's right edge (its length). Lengths shorter than
/// [minClipTicks] are raised to it; fades are kept within the clip.
Clip setEnd(Clip c, int newEnd) {
  final length = math.max(minClipTicks, newEnd - c.start);
  if (length == c.length) return c;
  return c.copyWith(length: length, fadeOut: math.min(c.fadeOut, length), fadeIn: math.min(c.fadeIn, length));
}

/// Resizes an audio clip by stretching its audio: the same part of the
/// recording fills the new length (the time ratio scales with it). Clips
/// in original-speed mode switch to stretch mode.
Clip stretchTo(Clip c, int newEnd) {
  if (!c.isAudio) return setEnd(c, newEnd);
  final wanted = math.max(minClipTicks, newEnd - c.start);
  final scale = wanted / c.length;
  final ratio = (c.timeRatio * scale).clamp(minTimeRatio, maxTimeRatio);
  final length = (c.length * ratio / c.timeRatio).round();
  return c.copyWith(
    length: length,
    timeRatio: ratio,
    mode: c.mode == StretchMode.off ? StretchMode.stretch : c.mode,
    fadeIn: (c.fadeIn * ratio / c.timeRatio).round(),
    fadeOut: (c.fadeOut * ratio / c.timeRatio).round(),
  );
}

/// Splits [c] at timeline [tick] into two clips; the right part gets
/// [newId]. Null when [tick] is not inside the clip (or a part would be
/// too short).
(Clip, Clip)? splitClip(Clip c, int tick, {required int newId, required double tempo, int patternLength = 0}) {
  if (tick - c.start < minClipTicks || c.end - tick < minClipTicks) return null;
  final left = c.copyWith(length: tick - c.start, fadeOut: 0, fadeIn: math.min(c.fadeIn, tick - c.start));
  final right = trimStart(c, tick, tempo: tempo, patternLength: patternLength).copyWith(id: newId, fadeIn: 0);
  return (left, right);
}

/// Timeline length of the rest of an audio file after the clip's source
/// offset (the clip's "natural" length).
int naturalAudioLength(Clip c, double durationSecs, double tempo) =>
    math.max(minClipTicks, c.ticksFor(math.max(0, durationSecs - c.sourceOffset), tempo).round());

/// Copies of [clips] placed right after them (the span rounded up to
/// [grid]), with ids from [firstId].
List<Clip> duplicateAfter(List<Clip> clips, int grid, int firstId) {
  if (clips.isEmpty) return const [];
  final lo = clips.map((c) => c.start).reduce(math.min);
  final hi = clips.map((c) => c.end).reduce(math.max);
  final g = math.max(1, grid);
  final span = ((hi - lo + g - 1) ~/ g) * g;
  return [for (var i = 0; i < clips.length; i++) clips[i].copyWith(id: firstId + i, start: clips[i].start + span)];
}
