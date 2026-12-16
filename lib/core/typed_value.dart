/// Values that are typed instead of dragged. A control only knows how to
/// write the value at each of its positions ("1.20 kHz", "L20", "−∞ dB"),
/// so the position for a typed value is found by reading those texts.
library;

import 'digits.dart';

/// A number out of a text: [value] as it is written, [unit] what one of it
/// counts (1000 for kHz and for seconds next to milliseconds; null = the
/// text names no such unit).
typedef ReadNumber = ({double value, double? unit});

final _number = RegExp(r'(-?)\s*(\d*[.,]?\d+)\s*([a-z]*)');
final _side = RegExp(r'^([lr])\s*(\d+)|^(\d+)\s*([lr])$');

/// The number in [text]; null when there is none ("Saw", "1/4").
ReadNumber? readNumber(String text) {
  final t = Digits.toLatin(text).trim().toLowerCase().replaceAll('−', '-').replaceAll('٫', '.');
  if (t == 'c') return (value: 0, unit: null);
  if (t.contains('∞')) return (value: t.startsWith('-') ? double.negativeInfinity : double.infinity, unit: null);
  if (t.contains('/')) return null;
  if (_side.firstMatch(t) case final m?) {
    final n = double.parse(m[2] ?? m[3]!);
    return (value: (m[1] ?? m[4]) == 'l' ? -n : n, unit: null);
  }
  final m = _number.firstMatch(t);
  if (m == null) return null;
  final n = double.parse(m[2]!.replaceAll(',', '.'));
  final unit = switch (m[3]) {
    'k' || 'khz' || 's' || 'sec' => 1000.0,
    'hz' || 'ms' => 1.0,
    _ => null,
  };
  return (value: m[1]!.isEmpty ? n : -n, unit: unit);
}

/// The position (0..1) of a control where its [textOf] reads what was
/// [typed], or as close to it as it goes; null when that is no number. A
/// number without a unit has the unit of the text at [now].
double? positionOf(String typed, String Function(double position) textOf, {required double now}) {
  final wanted = readNumber(typed);
  if (wanted == null) return null;
  final goal = wanted.value * (wanted.unit ?? readNumber(textOf(now))?.unit ?? 1);

  // "−∞" is the end of a scale: far below everything, but comparable.
  double at(double position) {
    final r = readNumber(textOf(position));
    return r == null ? double.nan : (r.value * (r.unit ?? 1)).clamp(-1e9, 1e9);
  }

  final (low, high) = (at(0), at(1));
  if (low.isNaN || high.isNaN || low == high) return null;
  final rising = high > low;
  final target = goal.clamp(-1e9, 1e9);

  /// The lowest position whose value is past the target.
  double edge(bool Function(double value) past) {
    if (past(at(0))) return 0;
    if (!past(at(1))) return 1;
    var (a, b) = (0.0, 1.0);
    for (var i = 0; i < 40; i++) {
      final mid = (a + b) / 2;
      past(at(mid)) ? b = mid : a = mid;
    }
    return b;
  }

  // Texts are rounded, so a stretch of positions reads the same: the middle
  // of it is what was meant ("50 %" = 0.5 and not 0.495).
  final from = edge((v) => rising ? v >= target : v <= target);
  final to = edge((v) => rising ? v > target : v < target);
  if (from == 0 && to > 0 && at(0) == target) return 0;
  if (to == 1 && at(1) == target) return 1;
  return (from + to) / 2;
}
