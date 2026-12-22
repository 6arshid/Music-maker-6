import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/model/amp_tone.dart';

void main() {
  test('words in either language set the amp and the EQ', () {
    final metal = ampToneFromWords('a tight modern metal tone');
    expect(metal.kiln['drive'], greaterThan(0.85));
    expect(metal.kiln['mid'], lessThan(0));
    expect(metal.kiln['gate'], -50);
    expect(metal.kiln['output'], lessThan(0));
    expect(metal.eq[2], lessThan(0));

    final fa = ampToneFromWords('صدای کلین و گرم');
    expect(fa.kiln['drive'], lessThan(0.1));
    expect(fa.kiln['treble'], lessThan(0));
    expect(fa.heard, ['کلین', 'گرم']);

    expect(ampToneFromWords('something nice').isEmpty, isTrue);
    // A word inside another word is not that word.
    expect(ampToneFromWords('fuzzy logic').heard, isEmpty);
  });

  test('the strongest drive wins and the knobs stay in range', () {
    final t = ampToneFromWords('clean fuzz, dark dark dark, bright');
    expect(t.kiln['drive'], 1);
    for (final k in ['bass', 'mid', 'treble']) {
      expect((t.kiln[k] ?? 0).abs(), lessThanOrEqualTo(12));
    }
    expect(t.contour.keys, everyElement(startsWith('b')));
  });

  test('EQ matching follows the balance, not the level', () {
    // The reference is 12 dB louder everywhere and 6 dB brighter on top.
    final own = <double>[-30, -32, -35, -40, -45, -50];
    final ref = [for (var i = 0; i < 6; i++) own[i] + 12 + (i == 5 ? 6 : 0)];
    final t = matchEq(ref, own, amount: 1);
    expect(t.eq[7], 5);
    expect(t.eq[2], -1);
    // Silent bands are left alone; too little to compare gives nothing.
    expect(matchEq(<double>[-120, -30, -30, -30, -30, -30], own).eq.containsKey(2), isFalse);
    expect(matchEq(List.filled(6, -120.0), own).isEmpty, isTrue);
    expect(matchEq(<double>[0, 40, 0, 0, 0, 0], List.filled(6, 0.0), amount: 1).eq[3], 9);
  });
}
