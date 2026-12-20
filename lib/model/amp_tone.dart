import 'dart:math' as math;

/// The amp modeler's knobs and the EQ moves after it, for a tone described
/// in words or heard in another recording.
class AmpTone {
  const AmpTone({this.kiln = const {}, this.eq = const {}, this.heard = const []});

  /// Values of Kiln's parameters by key (drive, bass, mid, treble, gate, output).
  final Map<String, double> kiln;

  /// Gains of Contour's bands in dB, by band number (2 to 7).
  final Map<int, double> eq;

  /// The words that were understood (as written).
  final List<String> heard;

  bool get isEmpty => kiln.isEmpty && eq.isEmpty;

  /// Contour's values for [eq] (other bands stay as they are).
  Map<String, double> get contour => {for (final e in eq.entries) 'b${e.key}Gain': e.value};
}

/// One word of tone and what it does: absolute drive, knob changes in dB,
/// gate threshold, EQ band changes.
class _Word {
  const _Word(this.words, {this.drive, this.bass = 0, this.mid = 0, this.treble = 0, this.gate, this.eq = const {}});
  final List<String> words;
  final double? drive;
  final double bass, mid, treble;
  final double? gate;
  final Map<int, double> eq;
}

const _words = [
  _Word(['clean', 'کلین', 'تمیز', 'بی دیستورشن'], drive: 0.08, gate: -90),
  _Word(['jazz', 'جاز'], drive: 0.04, bass: 2, treble: -4, gate: -90),
  _Word(['crunch', 'کرانچ', 'edge of breakup'], drive: 0.4),
  _Word(['blues', 'بلوز'], drive: 0.38, mid: 2),
  _Word(['overdrive', 'اوردرایو', 'driven'], drive: 0.6, mid: 1),
  _Word(['rock', 'راک'], drive: 0.62, mid: 2),
  _Word(['distortion', 'distorted', 'dist', 'دیستورشن', 'high gain', 'هایگین', 'پرگین'], drive: 0.82, gate: -60),
  _Word(['metal', 'heavy', 'djent', 'متال', 'سنگین'], drive: 0.9, bass: 2, mid: -4, treble: 2, gate: -55),
  _Word(['fuzz', 'فاز'], drive: 1, mid: -2),
  _Word(['warm', 'گرم'], bass: 2, treble: -3),
  _Word(['bright', 'روشن', 'براق', 'تیز'], treble: 4, eq: {6: 1.5}),
  _Word(['dark', 'تاریک', 'تیره'], treble: -5, eq: {7: -3}),
  _Word(['scoop', 'scooped', 'خالی'], mid: -6),
  _Word(['honk', 'midrange', 'mid heavy', 'میانه', 'تودماغی'], mid: 4),
  _Word(['tight', 'سفت', 'جمع'], bass: -3, gate: -50, eq: {2: -2}),
  _Word(['fat', 'thick', 'big', 'چاق', 'پر', 'ضخیم'], bass: 4, mid: 2),
  _Word(['thin', 'نازک'], bass: -4, eq: {2: -3}),
  _Word(['air', 'presence', 'sparkle', 'هوا', 'درخشش'], eq: {7: 3}),
  _Word(['less mud', 'no mud', 'muddy', 'گل', 'کدر'], eq: {3: -3}),
  _Word(['smooth', 'نرم', 'ملایم'], treble: -2, eq: {6: -2}),
  _Word(['harsh', 'aggressive', 'خشن', 'تهاجمی'], mid: 2, treble: 3, eq: {5: 2}),
  _Word(['vintage', 'old', 'قدیمی', 'کلاسیک'], treble: -2, mid: 1, eq: {7: -2}),
  _Word(['modern', 'مدرن'], bass: 1, treble: 2, eq: {3: -2}),
];

String _norm(String s) => s.toLowerCase().replaceAll('‌', ' ').replaceAll('ي', 'ی').replaceAll('ك', 'ک');

/// The tone [text] describes, in English or Persian. Empty when no word
/// of tone is in it.
AmpTone ampToneFromWords(String text) {
  final t = ' ${_norm(text).replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')} ';
  double? drive, gate;
  var bass = 0.0, mid = 0.0, treble = 0.0;
  final eq = <int, double>{};
  final heard = <String>[];
  for (final w in _words) {
    final hit = w.words.where((x) => t.contains(' ${_norm(x)} ')).firstOrNull;
    if (hit == null) continue;
    heard.add(hit);
    if (w.drive != null) drive = math.max(drive ?? 0, w.drive!);
    if (w.gate != null) gate = math.max(gate ?? -100, w.gate!);
    bass += w.bass;
    mid += w.mid;
    treble += w.treble;
    for (final e in w.eq.entries) {
      eq[e.key] = (eq[e.key] ?? 0) + e.value;
    }
  }
  if (heard.isEmpty) return const AmpTone();
  double knob(double v) => v.clamp(-12, 12).toDouble();
  return AmpTone(
    kiln: {
      'drive': ?drive,
      'gate': ?gate,
      if (bass != 0) 'bass': knob(bass),
      if (mid != 0) 'mid': knob(mid),
      if (treble != 0) 'treble': knob(treble),
      // More drive is louder; the output keeps the level about the same.
      if (drive != null) 'output': -(drive * 9).roundToDouble(),
    },
    eq: {for (final e in eq.entries) e.key: e.value.clamp(-9, 9).toDouble()},
    heard: heard,
  );
}

/// Edges of the bands [matchEq] compares, in Hz: one band for each of
/// Contour's bands 2 to 7 (low shelf 100 Hz, bells 250 Hz, 1, 2.5 and 6 kHz,
/// high shelf 10 kHz).
const eqMatchEdges = <double>[40, 160, 500, 1600, 4000, 8000, 16000];

/// Contour's bands 2 to 7, matched to [eqMatchEdges].
const eqMatchBands = [2, 3, 4, 5, 6, 7];

/// EQ moves that bring [own] (levels in the [eqMatchEdges] bands, dB) toward
/// [reference]. The overall level does not count, only the balance; [amount]
/// of the difference is taken, at most 9 dB a band, and silent bands are left
/// alone.
AmpTone matchEq(List<double> reference, List<double> own, {double amount = 0.7}) {
  assert(reference.length == eqMatchBands.length && own.length == eqMatchBands.length);
  final usable = [
    for (var i = 0; i < eqMatchBands.length; i++)
      if (reference[i] > -100 && own[i] > -100) i,
  ];
  if (usable.length < 2) return const AmpTone();
  final diff = {for (final i in usable) i: reference[i] - own[i]};
  final mean = diff.values.reduce((a, b) => a + b) / diff.length;
  return AmpTone(
    eq: {
      for (final e in diff.entries)
        eqMatchBands[e.key]: (((e.value - mean) * amount).clamp(-9, 9) * 2).roundToDouble() / 2,
    },
  );
}
