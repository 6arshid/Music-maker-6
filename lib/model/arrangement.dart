import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../engine/engine_api.dart';
import 'project.dart' show Pattern, ppq;
import 'song_lanes.dart';

export 'song_lanes.dart';

/// How an audio clip's length and pitch settings change its sound. The
/// index is the engine's mode code.
enum StretchMode {
  /// Original speed: a pitch shift keeps the timing.
  off,

  /// Tape: speed and pitch change together.
  resample,

  /// The time ratio changes the length, not the pitch.
  stretch,
}

enum ClipKind { pattern, audio, automation }

/// Shape of an automation curve from a point to the next one. The index is
/// the engine's code.
enum AutoCurve {
  linear,

  /// Holds the point's value until the next point.
  step,

  /// Eases in and out (cosine).
  smooth,
}

/// One point of an automation curve.
@immutable
class AutoPoint {
  const AutoPoint(this.tick, this.value, [this.curve = AutoCurve.linear]);

  /// Ticks from the start of the curve (the clip start minus its offset).
  final int tick;

  /// Knob position 0..1.
  final double value;

  /// Shape of the segment to the next point.
  final AutoCurve curve;

  AutoPoint copyWith({int? tick, double? value, AutoCurve? curve}) =>
      AutoPoint(tick ?? this.tick, value ?? this.value, curve ?? this.curve);

  List<Object> toJson() => [tick, value, if (curve != AutoCurve.linear) curve.index];

  static AutoPoint? fromJson(Object? j) {
    if (j is! List || j.length < 2 || j[0] is! num || j[1] is! num) return null;
    final v = (j[1] as num).toDouble();
    if (!v.isFinite) return null;
    final c = j.length > 2 && j[2] is num ? (j[2] as num).toInt() : 0;
    return AutoPoint(
      (j[0] as num).toInt(),
      v.clamp(0.0, 1.0),
      AutoCurve.values[c.clamp(0, AutoCurve.values.length - 1)],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AutoPoint && tick == other.tick && value == other.value && curve == other.curve;

  @override
  int get hashCode => Object.hash(tick, value, curve);

  @override
  String toString() => 'AutoPoint($tick, $value, ${curve.name})';
}

/// Points sorted by tick (equal ticks keep their order: a vertical jump).
List<AutoPoint> sortPoints(Iterable<AutoPoint> points) {
  final list = [...points];
  // List.sort is not stable; sort indices to keep equal ticks in order.
  final idx = List.generate(list.length, (i) => i)
    ..sort((a, b) {
      final c = list[a].tick.compareTo(list[b].tick);
      return c != 0 ? c : a.compareTo(b);
    });
  return List.unmodifiable([for (final i in idx) list[i]]);
}

/// Limits shared with the engine.
const double minTimeRatio = 0.25;
const double maxTimeRatio = 4.0;
const double minClipGainDb = -60;
const double maxClipGainDb = 24;
const double maxClipPitch = 24;

/// A playlist track. Pattern clips play through their channels; audio
/// clips play into the track's mixer insert.
@immutable
class Track {
  const Track({
    required this.id,
    required this.name,
    this.color = 0,
    this.mute = false,
    this.solo = false,
    this.insert = 0,
    this.narrator = false,
  });

  final int id;
  final String name;

  /// Palette index.
  final int color;
  final bool mute;
  final bool solo;

  /// Mixer insert 0..32 (0 = master) for audio clips.
  final int insert;

  /// The narrator track: inserted narration lands here.
  final bool narrator;

  Track copyWith({int? id, String? name, int? color, bool? mute, bool? solo, int? insert, bool? narrator}) => Track(
    id: id ?? this.id,
    name: name ?? this.name,
    color: color ?? this.color,
    mute: mute ?? this.mute,
    solo: solo ?? this.solo,
    insert: insert ?? this.insert,
    narrator: narrator ?? this.narrator,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    if (mute) 'mute': true,
    if (solo) 'solo': true,
    if (insert != 0) 'insert': insert,
    if (narrator) 'narrator': true,
  };

  static Track fromJson(Map<String, Object?> j) => Track(
    id: (j['id']! as num).toInt(),
    name: j['name'] as String? ?? '',
    color: (j['color'] as num?)?.toInt() ?? 0,
    mute: j['mute'] as bool? ?? false,
    solo: j['solo'] as bool? ?? false,
    insert: ((j['insert'] as num?)?.toInt() ?? 0).clamp(0, 32),
    narrator: j['narrator'] as bool? ?? false,
  );

  @override
  bool operator ==(Object other) =>
      other is Track &&
      id == other.id &&
      name == other.name &&
      color == other.color &&
      mute == other.mute &&
      solo == other.solo &&
      insert == other.insert &&
      narrator == other.narrator;

  @override
  int get hashCode => Object.hash(id, name, color, mute, solo, insert, narrator);
}

/// A pattern or an audio file placed on the playlist. Positions are in
/// ticks (PPQ 960).
@immutable
class Clip {
  const Clip({
    required this.id,
    required this.trackId,
    required this.kind,
    required this.start,
    required this.length,
    this.patternId = 0,
    this.offset = 0,
    this.sampleId,
    this.name = '',
    this.sourceOffset = 0,
    this.gainDb = 0,
    this.fadeIn = 0,
    this.fadeOut = 0,
    this.pitch = 0,
    this.mode = StretchMode.off,
    this.timeRatio = 1,
    this.sourceBpm = 0,
    this.muted = false,
    this.color = -1,
    this.target,
    this.points = const [],
  });

  final int id;
  final int trackId;
  final ClipKind kind;
  final int start;
  final int length;

  /// Pattern clips: the pattern and the pattern ticks skipped at the start.
  final int patternId;
  final int offset;

  /// Audio clips: engine sample id (`file:…`) and display name.
  final String? sampleId;
  final String name;

  /// Source seconds skipped at the clip start.
  final double sourceOffset;
  final double gainDb;

  /// Fade lengths in ticks.
  final int fadeIn;
  final int fadeOut;

  /// Semitones.
  final double pitch;
  final StretchMode mode;

  /// Timeline duration ÷ source duration (> 1 plays slower / longer).
  final double timeRatio;

  /// Tempo of the recording; > 0 makes the clip follow the project tempo.
  final double sourceBpm;
  final bool muted;

  /// Palette index; −1 = the track's color.
  final int color;

  /// Automation clips: the parameter they control (a key such as
  /// `ch:3:vol`, see automation.dart) and the curve, sorted by tick. The
  /// pattern-clip [offset] is reused: curve ticks skipped at the start.
  final String? target;
  final List<AutoPoint> points;

  int get end => start + length;
  bool get isAudio => kind == ClipKind.audio;
  bool get isPattern => kind == ClipKind.pattern;
  bool get isAutomation => kind == ClipKind.automation;
  bool get tempoLocked => sourceBpm > 0;

  /// The time ratio after the tempo lock (mirrors the engine).
  double effectiveRatio(double tempo) {
    final lock = sourceBpm > 0 ? sourceBpm / math.max(1, tempo) : 1.0;
    return (timeRatio * lock).clamp(minTimeRatio, maxTimeRatio);
  }

  /// Source seconds played per timeline second.
  double sourceRate(double tempo) {
    final r = math.pow(2, pitch / 12).toDouble();
    return switch (mode) {
      StretchMode.off => 1,
      StretchMode.resample => r / effectiveRatio(tempo),
      StretchMode.stretch => 1 / effectiveRatio(tempo),
    };
  }

  /// Source seconds that [ticks] of timeline play.
  double sourceSeconds(num ticks, double tempo) => ticks / ppq * 60 / tempo * sourceRate(tempo);

  /// Timeline ticks that [seconds] of source audio take.
  double ticksFor(double seconds, double tempo) => seconds / sourceRate(tempo) * tempo / 60 * ppq;

  Clip copyWith({
    int? id,
    int? trackId,
    int? start,
    int? length,
    int? patternId,
    int? offset,
    String? sampleId,
    String? name,
    double? sourceOffset,
    double? gainDb,
    int? fadeIn,
    int? fadeOut,
    double? pitch,
    StretchMode? mode,
    double? timeRatio,
    double? sourceBpm,
    bool? muted,
    int? color,
    String? target,
    List<AutoPoint>? points,
  }) => Clip(
    id: id ?? this.id,
    trackId: trackId ?? this.trackId,
    kind: kind,
    start: start ?? this.start,
    length: length ?? this.length,
    patternId: patternId ?? this.patternId,
    offset: offset ?? this.offset,
    sampleId: sampleId ?? this.sampleId,
    name: name ?? this.name,
    sourceOffset: sourceOffset ?? this.sourceOffset,
    gainDb: gainDb ?? this.gainDb,
    fadeIn: fadeIn ?? this.fadeIn,
    fadeOut: fadeOut ?? this.fadeOut,
    pitch: pitch ?? this.pitch,
    mode: mode ?? this.mode,
    timeRatio: timeRatio ?? this.timeRatio,
    sourceBpm: sourceBpm ?? this.sourceBpm,
    muted: muted ?? this.muted,
    color: color ?? this.color,
    target: target ?? this.target,
    points: points ?? this.points,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'track': trackId,
    'kind': kind.name,
    'start': start,
    'length': length,
    if (isPattern) 'pattern': patternId,
    if (offset != 0) 'offset': offset,
    if (isAudio) ...{
      'sample': sampleId,
      'name': name,
      'srcOffset': sourceOffset,
      'gain': gainDb,
      'fadeIn': fadeIn,
      'fadeOut': fadeOut,
      'pitch': pitch,
      'mode': mode.name,
      'ratio': timeRatio,
      'bpm': sourceBpm,
    },
    if (isAutomation) ...{
      'target': target,
      'name': name,
      'points': [for (final p in points) p.toJson()],
    },
    if (muted) 'muted': true,
    if (color >= 0) 'color': color,
  };

  static Clip fromJson(Map<String, Object?> j) {
    double d(String k, double def) => (j[k] as num?)?.toDouble() ?? def;
    int i(String k, int def) => (j[k] as num?)?.toInt() ?? def;
    return Clip(
      id: i('id', 0),
      trackId: i('track', 0),
      kind: ClipKind.values.asNameMap()[j['kind']] ?? ClipKind.pattern,
      start: math.max(0, i('start', 0)),
      length: math.max(1, i('length', ppq * 4)),
      patternId: i('pattern', 0),
      offset: math.max(0, i('offset', 0)),
      sampleId: j['sample'] as String?,
      name: j['name'] as String? ?? '',
      sourceOffset: math.max(0, d('srcOffset', 0)),
      gainDb: d('gain', 0).clamp(minClipGainDb, maxClipGainDb),
      fadeIn: math.max(0, i('fadeIn', 0)),
      fadeOut: math.max(0, i('fadeOut', 0)),
      pitch: d('pitch', 0).clamp(-maxClipPitch, maxClipPitch),
      mode: StretchMode.values.asNameMap()[j['mode']] ?? StretchMode.off,
      timeRatio: d('ratio', 1).clamp(minTimeRatio, maxTimeRatio),
      sourceBpm: d('bpm', 0).clamp(0, 999),
      muted: j['muted'] as bool? ?? false,
      color: i('color', -1),
      target: j['target'] as String?,
      points: sortPoints([for (final p in (j['points'] as List? ?? const [])) ?AutoPoint.fromJson(p)]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Clip &&
      id == other.id &&
      trackId == other.trackId &&
      kind == other.kind &&
      start == other.start &&
      length == other.length &&
      patternId == other.patternId &&
      offset == other.offset &&
      sampleId == other.sampleId &&
      name == other.name &&
      sourceOffset == other.sourceOffset &&
      gainDb == other.gainDb &&
      fadeIn == other.fadeIn &&
      fadeOut == other.fadeOut &&
      pitch == other.pitch &&
      mode == other.mode &&
      timeRatio == other.timeRatio &&
      sourceBpm == other.sourceBpm &&
      muted == other.muted &&
      color == other.color &&
      target == other.target &&
      listEquals(points, other.points);

  @override
  int get hashCode => Object.hashAll([
    id,
    trackId,
    kind,
    start,
    length,
    patternId,
    offset,
    sampleId,
    name,
    sourceOffset,
    gainDb,
    fadeIn,
    fadeOut,
    pitch,
    mode,
    timeRatio,
    sourceBpm,
    muted,
    color,
    target,
    Object.hashAll(points),
  ]);
}

/// A named position on the timeline.
@immutable
class Marker {
  const Marker({required this.id, required this.tick, required this.name});

  final int id;
  final int tick;
  final String name;

  Marker copyWith({int? tick, String? name}) => Marker(id: id, tick: tick ?? this.tick, name: name ?? this.name);

  Map<String, Object?> toJson() => {'id': id, 'tick': tick, 'name': name};

  static Marker fromJson(Map<String, Object?> j) => Marker(
    id: (j['id']! as num).toInt(),
    tick: math.max(0, (j['tick'] as num?)?.toInt() ?? 0),
    name: j['name'] as String? ?? '',
  );

  @override
  bool operator ==(Object other) => other is Marker && id == other.id && tick == other.tick && name == other.name;

  @override
  int get hashCode => Object.hash(id, tick, name);
}

/// The playlist: tracks, clips (sorted by start), markers (sorted by
/// tick) and the loop range.
@immutable
class Arrangement {
  const Arrangement({
    this.tracks = const [],
    this.clips = const [],
    this.markers = const [],
    this.loopStart = 0,
    this.loopEnd = 0,
    this.chords = const [],
    this.lyrics = const [],
    this.comments = const [],
  });

  final List<Track> tracks;
  final List<Clip> clips;
  final List<Marker> markers;

  /// The chord track, sorted by tick.
  final List<ChordEvent> chords;

  /// The lyrics track, sorted by tick.
  final List<LyricLine> lyrics;

  /// Comments on the timeline, sorted by tick.
  final List<TimelineComment> comments;

  /// Whether the chord, lyrics or comment lanes hold anything.
  bool get hasLaneContent => chords.isNotEmpty || lyrics.isNotEmpty || comments.isNotEmpty;

  /// Loop range in ticks; empty (end ≤ start) loops the whole song.
  final int loopStart;
  final int loopEnd;

  bool get hasLoopRange => loopEnd > loopStart;

  /// End of the last clip in ticks (0 = empty).
  int get end => clips.fold(0, (m, c) => math.max(m, c.end));

  bool get anySolo => tracks.any((t) => t.solo);

  Track? trackById(int id) {
    for (final t in tracks) {
      if (t.id == id) return t;
    }
    return null;
  }

  int indexOfTrack(int id) => tracks.indexWhere((t) => t.id == id);

  Clip? clipById(int id) {
    for (final c in clips) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Whether a track is heard (mute / solo).
  bool trackAudible(Track t) => !t.mute && (!anySolo || t.solo);

  Arrangement copyWith({
    List<Track>? tracks,
    List<Clip>? clips,
    List<Marker>? markers,
    int? loopStart,
    int? loopEnd,
    List<ChordEvent>? chords,
    List<LyricLine>? lyrics,
    List<TimelineComment>? comments,
  }) => Arrangement(
    tracks: tracks ?? this.tracks,
    clips: clips ?? this.clips,
    markers: markers ?? this.markers,
    loopStart: loopStart ?? this.loopStart,
    loopEnd: loopEnd ?? this.loopEnd,
    chords: chords ?? this.chords,
    lyrics: lyrics ?? this.lyrics,
    comments: comments ?? this.comments,
  );

  /// A copy with [clips] sorted by start (then track, then id).
  Arrangement withClips(Iterable<Clip> clips) => copyWith(clips: List.unmodifiable(sortClips(clips)));

  Arrangement withMarkers(Iterable<Marker> markers) => copyWith(markers: List.unmodifiable(sortMarkers(markers)));

  Arrangement withChords(Iterable<ChordEvent> chords) => copyWith(chords: List.unmodifiable(sortChords(chords)));

  Arrangement withLyrics(Iterable<LyricLine> lyrics) => copyWith(lyrics: List.unmodifiable(sortLyrics(lyrics)));

  Arrangement withComments(Iterable<TimelineComment> comments) =>
      copyWith(comments: List.unmodifiable(sortComments(comments)));

  Arrangement updateTrack(int id, Track Function(Track) f) =>
      copyWith(tracks: List.unmodifiable([for (final t in tracks) t.id == id ? f(t) : t]));

  /// What the engine plays. Pattern clips refer to patterns by index;
  /// clips on unknown tracks or patterns are left out.
  ArrangementSync toSync(List<Pattern> patterns, {List<AutoLaneSync> automation = const []}) {
    final patternIndex = {for (var i = 0; i < patterns.length; i++) patterns[i].id: i};
    final trackIndex = {for (var i = 0; i < tracks.length; i++) tracks[i].id: i};
    final pattern = <PatternClipSync>[];
    final audio = <AudioClipSync>[];
    for (final c in clips) {
      final t = trackIndex[c.trackId];
      if (t == null) continue;
      if (c.isPattern) {
        final p = patternIndex[c.patternId];
        if (p == null) continue;
        pattern.add(
          PatternClipSync(track: t, start: c.start, length: c.length, pattern: p, offset: c.offset, muted: c.muted),
        );
      } else if (c.isAudio && c.sampleId != null) {
        audio.add(
          AudioClipSync(
            id: c.id,
            track: t,
            start: c.start,
            length: c.length,
            sampleId: c.sampleId!,
            offsetSecs: c.sourceOffset,
            gainDb: c.gainDb,
            fadeIn: c.fadeIn,
            fadeOut: c.fadeOut,
            pitch: c.pitch,
            mode: c.mode.index,
            ratio: c.timeRatio,
            sourceBpm: c.sourceBpm,
            muted: c.muted,
          ),
        );
      }
    }
    return ArrangementSync(
      tracks: [for (final t in tracks) TrackSync(mute: t.mute, solo: t.solo, insert: t.insert)],
      patternClips: pattern,
      audioClips: audio,
      loopStart: loopStart,
      loopEnd: loopEnd,
      automation: automation,
    );
  }

  Map<String, Object?> toJson() => {
    'tracks': [for (final t in tracks) t.toJson()],
    'clips': [for (final c in clips) c.toJson()],
    'markers': [for (final m in markers) m.toJson()],
    if (hasLoopRange) 'loop': [loopStart, loopEnd],
    if (chords.isNotEmpty) 'chords': [for (final c in chords) c.toJson()],
    if (lyrics.isNotEmpty) 'lyrics': [for (final c in lyrics) c.toJson()],
    if (comments.isNotEmpty) 'comments': [for (final c in comments) c.toJson()],
  };

  static Arrangement fromJson(Map<String, Object?>? j) {
    if (j == null) return const Arrangement();
    List<Map<String, Object?>> list(String k) => [
      for (final e in (j[k] as List? ?? const [])) (e as Map).cast<String, Object?>(),
    ];
    final loop = (j['loop'] as List?)?.cast<num>();
    return Arrangement(
      tracks: List.unmodifiable([for (final t in list('tracks')) Track.fromJson(t)]),
      clips: List.unmodifiable(sortClips([for (final c in list('clips')) Clip.fromJson(c)])),
      markers: List.unmodifiable(sortMarkers([for (final m in list('markers')) Marker.fromJson(m)])),
      loopStart: loop == null || loop.length < 2 ? 0 : math.max(0, loop[0].toInt()),
      loopEnd: loop == null || loop.length < 2 ? 0 : math.max(0, loop[1].toInt()),
      chords: List.unmodifiable(sortChords([for (final c in list('chords')) ?ChordEvent.fromJson(c)])),
      lyrics: List.unmodifiable(sortLyrics([for (final c in list('lyrics')) ?LyricLine.fromJson(c)])),
      comments: List.unmodifiable(sortComments([for (final c in list('comments')) ?TimelineComment.fromJson(c)])),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Arrangement &&
      listEquals(tracks, other.tracks) &&
      listEquals(clips, other.clips) &&
      listEquals(markers, other.markers) &&
      loopStart == other.loopStart &&
      loopEnd == other.loopEnd &&
      listEquals(chords, other.chords) &&
      listEquals(lyrics, other.lyrics) &&
      listEquals(comments, other.comments);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(tracks),
    Object.hashAll(clips),
    Object.hashAll(markers),
    loopStart,
    loopEnd,
    Object.hashAll(chords),
    Object.hashAll(lyrics),
    Object.hashAll(comments),
  );
}

List<Clip> sortClips(Iterable<Clip> clips) => [...clips]
  ..sort((a, b) {
    var c = a.start.compareTo(b.start);
    if (c == 0) c = a.trackId.compareTo(b.trackId);
    return c != 0 ? c : a.id.compareTo(b.id);
  });

List<Marker> sortMarkers(Iterable<Marker> markers) => [...markers]..sort((a, b) => a.tick.compareTo(b.tick));
