import 'dart:math' as math;

import 'project.dart';

/// A key: tonic pitch class 0..11 and mode.
typedef MusicKey = ({int tonic, bool minor});

const List<int> majorScale = [0, 2, 4, 5, 7, 9, 11];
const List<int> minorScale = [0, 2, 3, 5, 7, 8, 10];

/// The seven pitch classes of [k].
List<int> scaleOf(MusicKey k) => [for (final i in k.minor ? minorScale : majorScale) (k.tonic + i) % 12];

/// The five pitch classes of the pentatonic scale of [k].
List<int> pentatonicOf(MusicKey k) => [
  for (final i in k.minor ? const [0, 3, 5, 7, 10] : const [0, 2, 4, 7, 9]) (k.tonic + i) % 12,
];

String musicKeyName(MusicKey k) => keyName(k.tonic, k.minor);

// Krumhansl–Kessler key profiles.
const _majorProfile = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88];
const _minorProfile = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17];

double _corr(List<double> a, List<double> b) {
  final ma = a.reduce((x, y) => x + y) / 12, mb = b.reduce((x, y) => x + y) / 12;
  var num = 0.0, da = 0.0, db = 0.0;
  for (var i = 0; i < 12; i++) {
    num += (a[i] - ma) * (b[i] - mb);
    da += (a[i] - ma) * (a[i] - ma);
    db += (b[i] - mb) * (b[i] - mb);
  }
  return da == 0 || db == 0 ? 0 : num / math.sqrt(da * db);
}

/// The key whose profile best fits the pitch-class [weights] (12 values),
/// with the correlation (−1..1); null when there is nothing to go on.
(MusicKey, double)? keyOfWeights(List<double> weights) {
  if (weights.length != 12 || weights.every((w) => w <= 0)) return null;
  MusicKey? best;
  var score = -2.0;
  for (var t = 0; t < 12; t++) {
    for (final minor in [false, true]) {
      final prof = minor ? _minorProfile : _majorProfile;
      final rotated = [for (var i = 0; i < 12; i++) prof[(i - t + 12) % 12]];
      final c = _corr(weights, rotated);
      if (c > score + 1e-9) {
        score = c;
        best = (tonic: t, minor: minor);
      }
    }
  }
  return best == null ? null : (best, score);
}

/// Whether channel [c] plays pitched notes (drum samplers and kits do not).
bool isPitched(Channel c) => switch (c.instrument.kind) {
  InstrumentKind.kit => false,
  InstrumentKind.sampler => !(c.sampleId?.startsWith('builtin:') ?? false) && !c.params.oneShot,
  _ => true,
};

/// The key of [p]: from its chord track when it has one, else from the
/// notes of its pitched channels (weighted by length and velocity).
(MusicKey, double)? keyOfProject(Project p) {
  final w = List<double>.filled(12, 0);
  final chords = p.arrangement.chords;
  if (chords.isNotEmpty) {
    for (final c in chords) {
      final len = c.length.toDouble();
      for (final (i, pc) in c.pitchClasses.indexed) {
        w[pc] += len * (i == 0 ? 1.6 : 1);
      }
    }
    // The first and last chords lean towards the tonic.
    w[chords.first.root] += chords.first.length * 0.6;
    w[chords.last.root] += chords.last.length * 0.4;
    final found = keyOfWeights(w);
    if (found == null) return null;
    // A key and its relative share their chords: the song's first chord
    // tells them apart.
    final (k, score) = found;
    final rel = k.minor ? (tonic: (k.tonic + 3) % 12, minor: false) : (tonic: (k.tonic + 9) % 12, minor: true);
    final first = chords.first;
    final firstIsTonic = first.root == k.tonic && first.isMinor == k.minor;
    if (!firstIsTonic && first.root == rel.tonic && first.isMinor == rel.minor) return (rel, score);
    return found;
  }
  final pitched = {
    for (final c in p.channels)
      if (isPitched(c)) c.id,
  };
  for (final pat in p.patterns) {
    for (final e in pat.notes.entries) {
      if (!pitched.contains(e.key)) continue;
      for (final n in e.value) {
        w[n.key % 12] += n.length * (0.3 + n.velocity);
      }
    }
  }
  return keyOfWeights(w);
}

/// The triad (or seventh with [seventh]) on scale degree [degree] (0-based)
/// of [k], as (root pitch class, quality).
(int, String) diatonicChord(MusicKey k, int degree, {bool seventh = false}) {
  final s = scaleOf(k);
  final d = degree % 7;
  final root = s[d];
  int iv(int steps) => (s[(d + steps) % 7] - root + 12) % 12;
  final third = iv(2), fifth = iv(4), sev = iv(6);
  final q = switch ((third, fifth)) {
    (4, 7) => seventh ? (sev == 11 ? 'maj7' : '7') : '',
    (3, 7) => seventh ? 'm7' : 'm',
    (3, 6) => seventh ? 'm7b5' : 'dim',
    (4, 8) => 'aug',
    _ => '',
  };
  return (root, q);
}

/// Common progressions as scale degrees (0-based), major then minor.
const List<List<int>> majorProgressions = [
  [0, 4, 5, 3], // I V vi IV
  [0, 5, 3, 4], // I vi IV V
  [5, 3, 0, 4], // vi IV I V
  [0, 3, 4, 3], // I IV V IV
  [1, 4, 0, 0], // ii V I I
  [0, 3, 5, 4], // I IV vi V
];
const List<List<int>> minorProgressions = [
  [0, 5, 2, 6], // i VI III VII
  [0, 3, 6, 2], // i iv VII III
  [0, 5, 6, 0], // i VI VII i
  [0, 6, 5, 6], // i VII VI VII
  [0, 3, 4, 0], // i iv v i
  [5, 6, 0, 0], // VI VII i i
];

/// A progression in [k] from [start] to [end], one chord every [chordTicks],
/// choosing progression [variant] (wraps).
List<ChordEvent> progression(MusicKey k, int start, int end, int chordTicks, {int variant = 0, bool sevenths = false}) {
  final list = k.minor ? minorProgressions : majorProgressions;
  final degrees = list[variant % list.length];
  final out = <ChordEvent>[];
  var i = 0;
  for (var t = start; t < end; t += chordTicks, i++) {
    final (root, q) = diatonicChord(k, degrees[i % degrees.length], seventh: sevenths);
    out.add(ChordEvent(id: 0, tick: t, length: math.min(chordTicks, end - t), root: root, quality: q));
  }
  return out;
}

/// The MIDI key of pitch class [pc] nearest to [around].
int nearestKey(int pc, int around) {
  final base = around - ((around - pc) % 12 + 12) % 12;
  final up = base + 12;
  return (around - base) <= (up - around) ? base : up;
}

/// The MIDI key of pitch class [pc] at or above [floor].
int keyAtOrAbove(int pc, int floor) => floor + ((pc - floor) % 12 + 12) % 12;
