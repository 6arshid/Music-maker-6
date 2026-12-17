import 'dart:math' as math;

import '../../model/project.dart';
import 'tool_args.dart';

/// Notes as short text, the way the assistant writes and reads them: far
/// fewer words for the model than one object per note.
///
/// - Notes: `step pitches length [velocity]`, separated by commas:
///   `0 C4+E4+G4 8 70, 8 A3 4`. Steps are 16ths counted from 0 and may have
///   decimals; pitches are names (C4 = 60) or numbers; velocity is 1–100.
/// - Grid, for drums: one sign per 16th, `x` a hit, `X` an accent, `o` a
///   soft hit, `-` nothing; repeated to fill the pattern.

/// Longest text one channel may get: far more than any real part.
const _maxNotes = 20000;

const _semitones = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11};
const _names = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];

/// 60 → "C4".
String pitchName(int key) => '${_names[key % 12]}${key ~/ 12 - 1}';

/// "C#4", "Db4" or "61" → 61.
int parsePitch(String text) {
  final t = text.trim();
  final number = int.tryParse(t);
  final int key;
  if (number != null) {
    key = number;
  } else {
    final m = RegExp(r'^([A-Ga-g])([#♯b♭]*)(-?\d+)$').firstMatch(t);
    if (m == null) throw ToolError('"$t" is not a pitch. Write it like C4, F#3 or Bb2.');
    final bend = m[2]!.split('').fold(0, (n, c) => n + (c == '#' || c == '♯' ? 1 : -1));
    key = _semitones[m[1]!.toUpperCase()]! + bend + (int.parse(m[3]!) + 1) * 12;
  }
  if (key < 0 || key > 127) throw ToolError('The pitch "$t" is out of range (C-1 to G9).');
  return key;
}

/// The notes in [text] for a pattern of [steps] steps.
List<Note> parseNotes(String text, int steps) {
  final notes = <Note>[];
  for (final raw in text.split(RegExp(r'[,;\n]'))) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    final parts = t.split(RegExp(r'\s+'));
    if (parts.length < 2 || parts.length > 4) {
      throw ToolError('"$t" is not a note. Write "step pitches length velocity", for example "0 C4+E4 4 80".');
    }
    final at = double.tryParse(parts[0]);
    final length = parts.length > 2 ? double.tryParse(parts[2]) : 1.0;
    final velocity = parts.length > 3 ? double.tryParse(parts[3]) : defaultVelocity * 100;
    if (at == null || length == null || velocity == null) throw ToolError('"$t" has something that is not a number.');
    if (at < 0 || at >= steps) {
      throw ToolError('"$t" starts outside the pattern: it has $steps steps, 0 to ${steps - 1}.');
    }
    if (length <= 0) throw ToolError('"$t" has no length.');
    if (velocity <= 0 || velocity > 127) throw ToolError('"$t": the velocity goes from 1 to 100.');
    final start = (at * stepTicks).round();
    for (final p in parts[1].split('+')) {
      notes.add(
        Note(
          start: math.min(start, steps * stepTicks - 1),
          length: math.max(1, math.min((length * stepTicks).round(), maxPatternSteps * stepTicks)),
          key: parsePitch(p),
          velocity: math.min(1, velocity / 100),
        ),
      );
    }
    if (notes.length > _maxNotes) throw const ToolError('Too many notes for one channel.');
  }
  return sortNotes(notes);
}

/// The hits of a step grid, repeated until [steps] are full.
List<Note> parseGrid(String text, int steps, {int key = defaultStepKey}) {
  final signs = text.replaceAll(RegExp(r'[\s|]'), '');
  if (signs.isEmpty) return const [];
  final bad = RegExp(r'[^xXoO.\-_]').firstMatch(signs);
  if (bad != null) throw ToolError('A grid has only x, X, o and -; "${bad[0]}" is none of them.');
  return [
    for (var s = 0; s < steps; s++)
      if (switch (signs[s % signs.length]) {
            'x' => defaultVelocity,
            'X' => 1.0,
            'o' || 'O' => 0.45,
            _ => null,
          }
          case final velocity?)
        Note(start: s * stepTicks, key: key, velocity: velocity),
  ];
}

/// [notes] in the form [parseNotes] reads.
String writeNotes(List<Note> notes) {
  final out = <String>[];
  for (var i = 0; i < notes.length;) {
    final n = notes[i];
    final keys = <String>[];
    // A chord is written as one.
    for (; i < notes.length; i++) {
      final m = notes[i];
      if (m.start != n.start || m.length != n.length || m.velocity != n.velocity) break;
      keys.add(pitchName(m.key));
    }
    out.add(
      '${shortNumber(n.start / stepTicks)} ${keys.join('+')} ${shortNumber(n.length / stepTicks)} '
      '${math.max(1, (n.velocity * 100).round())}',
    );
  }
  return out.join(', ');
}

/// 4.0 → "4", 1.33333 → "1.333".
String shortNumber(double v) {
  final r = (v * 1000).round() / 1000;
  return r == r.roundToDouble() ? '${r.round()}' : '$r';
}
