import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// The song's own lanes above the tracks: the chord track, the lyrics
/// track and comments. They play no sound; they belong to the
/// arrangement, so they move with sections and are part of undo.

// ---- chords ---------------------------------------------------------

/// Chord qualities, by symbol, with the intervals above the root.
const Map<String, List<int>> chordQualities = {
  '': [0, 4, 7],
  'm': [0, 3, 7],
  '7': [0, 4, 7, 10],
  'maj7': [0, 4, 7, 11],
  'm7': [0, 3, 7, 10],
  'dim': [0, 3, 6],
  'dim7': [0, 3, 6, 9],
  'm7b5': [0, 3, 6, 10],
  'aug': [0, 4, 8],
  'sus2': [0, 2, 7],
  'sus4': [0, 5, 7],
  '6': [0, 4, 7, 9],
  'm6': [0, 3, 7, 9],
  '9': [0, 4, 7, 10, 14],
  'add9': [0, 4, 7, 14],
  'm9': [0, 3, 7, 10, 14],
  '5': [0, 7],
};

const _sharpNames = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
const _flatNames = ['C', 'Db', 'D', 'Eb', 'E', 'F', 'Gb', 'G', 'Ab', 'A', 'Bb', 'B'];

/// Keys (major root, or relative major of a minor key) that are written
/// with flats.
const _flatMajors = {5, 10, 3, 8, 1, 6};

/// Whether pitch names in [keyRoot] (minor when [minor]) use flats.
bool keyUsesFlats(int keyRoot, bool minor) => _flatMajors.contains(minor ? (keyRoot + 3) % 12 : keyRoot % 12);

/// Name of a pitch class, with sharps or flats.
String pitchClassName(int pc, {bool flats = false}) => (flats ? _flatNames : _sharpNames)[pc % 12];

/// Name of a key, e.g. "A minor" → `('A', true)` gives "Am".
String keyName(int root, bool minor) => '${pitchClassName(root, flats: keyUsesFlats(root, minor))}${minor ? 'm' : ''}';

/// A chord on the chord track.
@immutable
class ChordEvent {
  const ChordEvent({
    required this.id,
    required this.tick,
    required this.length,
    required this.root,
    this.quality = '',
    this.bass = -1,
  });

  final int id;
  final int tick;
  final int length;

  /// Pitch class of the root, 0 = C.
  final int root;

  /// A key of [chordQualities].
  final String quality;

  /// Pitch class of a different bass note (slash chord), or -1.
  final int bass;

  int get end => tick + length;

  /// Pitch classes, root first.
  List<int> get pitchClasses => [
    for (final i in chordQualities[quality] ?? const [0, 4, 7]) (root + i) % 12,
  ];

  /// Intervals above the root.
  List<int> get intervals => chordQualities[quality] ?? const [0, 4, 7];

  bool get isMinor => quality.startsWith('m') && !quality.startsWith('maj');

  String name({bool flats = false}) =>
      '${pitchClassName(root, flats: flats)}$quality${bass >= 0 && bass != root ? '/${pitchClassName(bass, flats: flats)}' : ''}';

  ChordEvent copyWith({int? id, int? tick, int? length, int? root, String? quality, int? bass}) => ChordEvent(
    id: id ?? this.id,
    tick: tick ?? this.tick,
    length: length ?? this.length,
    root: root ?? this.root,
    quality: quality ?? this.quality,
    bass: bass ?? this.bass,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'tick': tick,
    'length': length,
    'root': root,
    if (quality.isNotEmpty) 'quality': quality,
    if (bass >= 0) 'bass': bass,
  };

  static ChordEvent? fromJson(Map<String, Object?> j) {
    final id = (j['id'] as num?)?.toInt();
    if (id == null) return null;
    final q = j['quality'] as String? ?? '';
    return ChordEvent(
      id: id,
      tick: math.max(0, (j['tick'] as num?)?.toInt() ?? 0),
      length: math.max(1, (j['length'] as num?)?.toInt() ?? 1),
      root: ((j['root'] as num?)?.toInt() ?? 0) % 12,
      quality: chordQualities.containsKey(q) ? q : '',
      bass: ((j['bass'] as num?)?.toInt() ?? -1).clamp(-1, 11),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChordEvent &&
      other.id == id &&
      other.tick == tick &&
      other.length == length &&
      other.root == root &&
      other.quality == quality &&
      other.bass == bass;

  @override
  int get hashCode => Object.hash(id, tick, length, root, quality, bass);
}

/// Reads a chord symbol such as "Am7", "F#", "Bbmaj7", "C/E", "Dsus4",
/// "Gmin", "E-7". Returns (root, quality, bass) or null.
(int, String, int)? parseChordSymbol(String text) {
  final s = text.trim().replaceAll('♯', '#').replaceAll('♭', 'b');
  if (s.isEmpty) return null;
  final m = RegExp(r'^([A-Ga-g])([#b]?)(.*?)(?:/([A-Ga-g])([#b]?))?$').firstMatch(s);
  if (m == null) return null;
  int pc(String letter, String acc) {
    const base = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
    var v = base[letter.toUpperCase()]!;
    if (acc == '#') v++;
    if (acc == 'b') v--;
    return (v + 12) % 12;
  }

  final root = pc(m.group(1)!, m.group(2)!);
  var q = m.group(3)!.trim();
  const aliases = {
    'maj': '',
    'M': '',
    'major': '',
    'min': 'm',
    'mi': 'm',
    '-': 'm',
    'minor': 'm',
    'M7': 'maj7',
    'Maj7': 'maj7',
    'Δ': 'maj7',
    'Δ7': 'maj7',
    'min7': 'm7',
    '-7': 'm7',
    'mi7': 'm7',
    'ø': 'm7b5',
    'ø7': 'm7b5',
    'o': 'dim',
    '°': 'dim',
    'o7': 'dim7',
    '°7': 'dim7',
    '+': 'aug',
    'sus': 'sus4',
    'dom7': '7',
    'min6': 'm6',
    'min9': 'm9',
  };
  q = aliases[q] ?? q;
  if (!chordQualities.containsKey(q)) return null;
  final b = m.group(4);
  final bass = b == null ? -1 : pc(b, m.group(5) ?? '');
  return (root, q, bass == root ? -1 : bass);
}

// ---- lyrics ---------------------------------------------------------

/// A line of lyrics on the lyrics track.
@immutable
class LyricLine {
  const LyricLine({required this.id, required this.tick, required this.length, required this.text});

  final int id;
  final int tick;
  final int length;
  final String text;

  int get end => tick + length;

  LyricLine copyWith({int? id, int? tick, int? length, String? text}) =>
      LyricLine(id: id ?? this.id, tick: tick ?? this.tick, length: length ?? this.length, text: text ?? this.text);

  Map<String, Object?> toJson() => {'id': id, 'tick': tick, 'length': length, 'text': text};

  static LyricLine? fromJson(Map<String, Object?> j) {
    final id = (j['id'] as num?)?.toInt();
    if (id == null) return null;
    return LyricLine(
      id: id,
      tick: math.max(0, (j['tick'] as num?)?.toInt() ?? 0),
      length: math.max(1, (j['length'] as num?)?.toInt() ?? 1),
      text: j['text'] as String? ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LyricLine && other.id == id && other.tick == tick && other.length == length && other.text == text;

  @override
  int get hashCode => Object.hash(id, tick, length, text);
}

// ---- comments -------------------------------------------------------

/// A note left on the timeline for whoever works on the song next.
@immutable
class TimelineComment {
  const TimelineComment({
    required this.id,
    required this.tick,
    required this.text,
    this.author = '',
    this.at = '',
    this.resolved = false,
    this.replies = const [],
  });

  final int id;
  final int tick;
  final String text;

  /// Who wrote it ('' = not given).
  final String author;

  /// When it was written, ISO 8601 ('' = not known).
  final String at;
  final bool resolved;

  /// Answers, oldest first.
  final List<CommentReply> replies;

  TimelineComment copyWith({
    int? id,
    int? tick,
    String? text,
    String? author,
    String? at,
    bool? resolved,
    List<CommentReply>? replies,
  }) => TimelineComment(
    id: id ?? this.id,
    tick: tick ?? this.tick,
    text: text ?? this.text,
    author: author ?? this.author,
    at: at ?? this.at,
    resolved: resolved ?? this.resolved,
    replies: replies ?? this.replies,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'tick': tick,
    'text': text,
    if (author.isNotEmpty) 'author': author,
    if (at.isNotEmpty) 'at': at,
    if (resolved) 'resolved': true,
    if (replies.isNotEmpty) 'replies': [for (final r in replies) r.toJson()],
  };

  static TimelineComment? fromJson(Map<String, Object?> j) {
    final id = (j['id'] as num?)?.toInt();
    if (id == null) return null;
    return TimelineComment(
      id: id,
      tick: math.max(0, (j['tick'] as num?)?.toInt() ?? 0),
      text: j['text'] as String? ?? '',
      author: j['author'] as String? ?? '',
      at: j['at'] as String? ?? '',
      resolved: j['resolved'] == true,
      replies: List.unmodifiable([
        for (final r in (j['replies'] as List? ?? const []))
          if (r is Map) CommentReply.fromJson(r.cast<String, Object?>()),
      ]),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TimelineComment &&
      other.id == id &&
      other.tick == tick &&
      other.text == text &&
      other.author == author &&
      other.at == at &&
      other.resolved == resolved &&
      listEquals(other.replies, replies);

  @override
  int get hashCode => Object.hash(id, tick, text, author, at, resolved, Object.hashAll(replies));
}

@immutable
class CommentReply {
  const CommentReply({required this.text, this.author = '', this.at = ''});

  final String text;
  final String author;
  final String at;

  Map<String, Object?> toJson() => {'text': text, if (author.isNotEmpty) 'author': author, if (at.isNotEmpty) 'at': at};

  static CommentReply fromJson(Map<String, Object?> j) => CommentReply(
    text: j['text'] as String? ?? '',
    author: j['author'] as String? ?? '',
    at: j['at'] as String? ?? '',
  );

  @override
  bool operator ==(Object other) =>
      other is CommentReply && other.text == text && other.author == author && other.at == at;

  @override
  int get hashCode => Object.hash(text, author, at);
}

List<ChordEvent> sortChords(Iterable<ChordEvent> c) => [...c]..sort((a, b) => a.tick.compareTo(b.tick));
List<LyricLine> sortLyrics(Iterable<LyricLine> c) => [...c]..sort((a, b) => a.tick.compareTo(b.tick));
List<TimelineComment> sortComments(Iterable<TimelineComment> c) => [...c]..sort((a, b) => a.tick.compareTo(b.tick));

/// The chord sounding at [tick], if any.
ChordEvent? chordAt(List<ChordEvent> chords, int tick) {
  for (final c in chords) {
    if (c.tick <= tick && tick < c.end) return c;
  }
  return null;
}
