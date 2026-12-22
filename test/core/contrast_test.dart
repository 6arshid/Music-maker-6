import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/theme/contrast.dart';
import 'package:edner_records_6/core/theme/mm6_colors.dart';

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

  for (final (name, c) in [('dark', Mm6Colors.darkContrast), ('light', Mm6Colors.lightContrast)]) {
    group('$name theme in high contrast', () {
      final surfaces = {'bg': c.bg, 'surface1': c.surface1, 'surface2': c.surface2, 'surface3': c.surface3};
      void atLeast(double least, Map<String, Color> inks, Map<String, Color> grounds) {
        final low = [
          for (final i in inks.entries)
            for (final g in grounds.entries)
              if (Contrast.ratio(i.value, g.value) case final r when r < least)
                '${i.key} on ${g.key} = ${r.toStringAsFixed(2)}:1',
        ];
        expect(low, isEmpty, reason: 'at least $least:1');
      }

      test('texts reach 7:1 on every surface', () {
        atLeast(Contrast.aaa, {
          'text1': c.text1,
          'text2': c.text2,
          'text3': c.text3,
          'accentText': c.accentText,
          'recordText': c.recordText,
        }, surfaces);
        atLeast(Contrast.aaa, {'onAccent': c.onAccent}, {'accent': c.accent});
        atLeast(Contrast.aaa, {'segmentOn': c.segmentOn, 'caption': Mm6Colors.dark.text2}, {'displayBg': c.displayBg});
      });
      test('lines and lights reach 3:1 on every surface', () {
        atLeast(Contrast.marks, {'hairline': c.hairline, 'accent': c.accent, 'record': c.record}, surfaces);
        atLeast(
          Contrast.marks,
          {'meterLow': c.meterLow, 'meterMid': c.meterMid, 'meterHigh': c.meterHigh},
          {'bg': c.bg, 'surface1': c.surface1},
        );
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
