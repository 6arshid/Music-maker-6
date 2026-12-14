import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:music_maker_6/core/theme/contrast.dart';
import 'package:music_maker_6/core/theme/mm6_colors.dart';

void main() {
  for (final (name, c) in [('dark', Mm6Colors.dark), ('light', Mm6Colors.light)]) {
    group('$name theme meets WCAG AA (4.5:1)', () {
      final all = {'bg': c.bg, 'surface1': c.surface1, 'surface2': c.surface2, 'surface3': c.surface3};
      final lower = {'bg': c.bg, 'surface1': c.surface1, 'surface2': c.surface2};

      void expectAA(String fgName, Color fg, Map<String, Color> backgrounds) {
        for (final b in backgrounds.entries) {
          final r = Contrast.ratio(fg, b.value);
          expect(r, greaterThanOrEqualTo(Contrast.aa), reason: '$fgName on ${b.key} = ${r.toStringAsFixed(2)}:1');
        }
      }

      test('primary and secondary text on every surface', () {
        expectAA('text1', c.text1, all);
        expectAA('text2', c.text2, all);
      });
      test('tertiary text on bg / surface1 / surface2', () => expectAA('text3', c.text3, lower));
      test('accent and record text on every surface', () {
        expectAA('accentText', c.accentText, all);
        expectAA('recordText', c.recordText, all);
      });
      test('labels on accent fills', () => expectAA('onAccent', c.onAccent, {'accent': c.accent}));
      test('readouts on display windows', () {
        expectAA('segmentOn', c.segmentOn, {'displayBg': c.displayBg});
        expectAA('display caption', Mm6Colors.dark.text2, {'displayBg': c.displayBg});
      });
    });
  }

  test('ratio matches known reference values', () {
    expect(Contrast.ratio(const Color(0xFF000000), const Color(0xFFFFFFFF)), closeTo(21, 0.01));
    expect(Contrast.ratio(const Color(0xFF777777), const Color(0xFFFFFFFF)), closeTo(4.48, 0.01));
  });

  test('palette keeps the spec values', () {
    expect(Mm6Colors.dark.bg, const Color(0xFF131211));
    expect(Mm6Colors.dark.accent, const Color(0xFFFF6A2B));
    expect(Mm6Colors.light.bg, const Color(0xFFEEEAE2));
    expect(Mm6Colors.light.accent, const Color(0xFFE2531A));
    expect(Mm6Colors.channelPalette, hasLength(8));
  });
}
