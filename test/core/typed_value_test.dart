import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';
import 'package:edner_records_6/core/typed_value.dart';
import 'package:edner_records_6/features/channel_rack/channel_rack.dart';
import 'package:edner_records_6/features/channel_rack/channel_settings.dart' as sampler;
import 'package:edner_records_6/features/mixer/mixer_state.dart';

void main() {
  const en = AppSettings(languageCode: 'en');
  const fa = AppSettings(languageCode: 'fa');

  test('reads the number and the unit of a text', () {
    expect(readNumber('800 Hz'), (value: 800.0, unit: 1.0));
    expect(readNumber('2.40 kHz'), (value: 2.4, unit: 1000.0));
    expect(readNumber('1.2k'), (value: 1.2, unit: 1000.0));
    expect(readNumber('35 ms'), (value: 35.0, unit: 1.0));
    expect(readNumber('1.50 s'), (value: 1.5, unit: 1000.0));
    expect(readNumber('+7 st'), (value: 7.0, unit: null));
    expect(readNumber('−12.5 dB'), (value: -12.5, unit: null));
    expect(readNumber('- 3'), (value: -3.0, unit: null));
    expect(readNumber('4.0:1'), (value: 4.0, unit: null));
    expect(readNumber('×2'), (value: 2.0, unit: null));
    expect(readNumber('0,5'), (value: 0.5, unit: null));
    expect(readNumber('C'), (value: 0.0, unit: null));
    expect(readNumber('L20'), (value: -20.0, unit: null));
    expect(readNumber('20 r'), (value: 20.0, unit: null));
    expect(readNumber('-∞ dB')!.value, double.negativeInfinity);
    expect(readNumber('۱۲۸٫۵'), (value: 128.5, unit: null));
  });

  test('a text without a number is none', () {
    for (final t in ['', 'Saw', 'On', '1/4', '—', '-']) {
      expect(readNumber(t), isNull, reason: t);
    }
  });

  test('finds the position of a typed value', () {
    String pct(double v) => '${(v * 100).round()}%';
    expect(positionOf('50', pct, now: 0), closeTo(0.5, 1e-6));
    expect(positionOf('0', pct, now: 0.3), 0);
    expect(positionOf('100 %', pct, now: 0.3), 1);
    expect(positionOf('250', pct, now: 0.3), 1);
    expect(positionOf('-4', pct, now: 0.3), 0);
    expect(positionOf('loud', pct, now: 0.3), isNull);

    String pan(double v) => panText(en, v * 2 - 1);
    expect(pan(positionOf('L20', pan, now: 0.5)!), 'L20');
    expect(pan(positionOf('-35', pan, now: 0.5)!), 'L35');
    expect(pan(positionOf('12', pan, now: 0.5)!), 'R12');
    expect(positionOf('c', pan, now: 0.9), closeTo(0.5, 1e-6));
  });

  test('decibels, with silence at the end of the scale', () {
    for (final s in [en, fa]) {
      String fader(double v) => '${faderDbText(s, v)} dB';
      expect(fader(positionOf('-6', fader, now: 0.8)!), '${s.uiDigits('−6.0')} dB');
      expect(fader(positionOf('+3.5 dB', fader, now: 0)!), '${s.uiDigits('+3.5')} dB');
      expect(positionOf('-∞', fader, now: 0.8), 0);
      expect(positionOf('-200', fader, now: 0.8)!, lessThan(0.001));
      String knob(double v) => volumeText(s, v);
      expect(knob(positionOf('-12', knob, now: 0.8)!), '${s.uiDigits('-12.0')} dB');
    }
  });

  test('a number takes the unit that is shown, or its own', () {
    String cutoff(double v) => sampler.hzText(en, sampler.knobToHz(v));
    final low = sampler.hzToKnob(300), high = sampler.hzToKnob(5000);
    expect(cutoff(positionOf('440', cutoff, now: low)!), '440 Hz');
    expect(cutoff(positionOf('1.2 kHz', cutoff, now: low)!), '1.20 kHz');
    expect(cutoff(positionOf('1.2k', cutoff, now: low)!), '1.20 kHz');
    expect(cutoff(positionOf('2', cutoff, now: high)!), '2.00 kHz');
    expect(cutoff(positionOf('440 Hz', cutoff, now: high)!), '440 Hz');
  });

  test('a scale that falls', () {
    String gain(double v) => '${(-60 * v).toStringAsFixed(1)} dB';
    expect(gain(positionOf('-18', gain, now: 0)!), '-18.0 dB');
    expect(positionOf('0', gain, now: 0.5), 0);
  });

  test('every whole percent comes back as it was typed', () {
    String square(double v) => '${(v * v * 100).round()}%';
    for (var p = 0; p <= 100; p++) {
      expect(square(positionOf('$p', square, now: 0.5)!), '$p%');
      expect(positionOf('$p', square, now: 0.5)!, closeTo(math.sqrt(p / 100), 0.08));
    }
  });
}
