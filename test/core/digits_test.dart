import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/digits.dart';
import 'package:edner_records_6/core/settings/app_settings.dart';

void main() {
  test('converts Latin digits to Persian and back', () {
    expect(Digits.toPersian('001:01:000'), '۰۰۱:۰۱:۰۰۰');
    expect(Digits.toPersian('130.5 BPM'), '۱۳۰.۵ BPM');
    expect(Digits.toLatin('۱۲۳٤٥'), '12345');
  });

  test('localize only affects Persian', () {
    expect(Digits.localize('42', 'en'), '42');
    expect(Digits.localize('42', 'fa'), '۴۲');
  });

  test('display digits honour the Latin-digits option', () {
    const fa = AppSettings(languageCode: 'fa');
    expect(fa.displayDigits('12'), '۱۲');
    expect(fa.copyWith(latinDigitsInDisplays: true).displayDigits('12'), '12');
    expect(const AppSettings().displayDigits('12'), '12');
  });
}
