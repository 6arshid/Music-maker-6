import 'package:flutter_test/flutter_test.dart';
import 'package:edner_records_6/core/units.dart';

void main() {
  int threeDigits(double size) => size < 10 ? 2 : (size < 100 ? 1 : 0);

  test('decimals follow the value as it prints', () {
    expect(fixedBy(9.99999, threeDigits), '10.0');
    expect(fixedBy(99.96, threeDigits), '100');
    expect(fixedBy(9.94, threeDigits), '9.94');
    expect(fixedBy(-9.99999, threeDigits), '-10.0');
    expect(fixedBy(1234.4, threeDigits), '1234');
  });

  test('zero never carries a sign', () {
    expect(fixedBy(-0.04, (_) => 1), '0.0');
    expect(fixedBy(-0.0, (_) => 2), '0.00');
    expect(plusSigned(fixedBy(-0.04, (_) => 1)), '0.0');
    expect(plusSigned(fixedBy(0.04, (_) => 1)), '0.0');
    expect(plusSigned(fixedBy(0.06, (_) => 1)), '+0.1');
    expect(plusSigned('-3'), '-3');
  });

  test('odd values do not throw', () {
    expect(fixedBy(double.nan, threeDigits), 'NaN');
    expect(fixedBy(double.infinity, threeDigits), 'Infinity');
    expect(roundedTo(999.9999, 0), 1000);
  });
}
